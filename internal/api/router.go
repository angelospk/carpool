// Package api wires the HTTP surface: chi routes, handlers and middleware.
package api

import (
	"context"
	"net/http"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/go-chi/chi/v5/middleware"
	"github.com/jackc/pgx/v5/pgxpool"

	"carpool/internal/account"
	"carpool/internal/asks"
	"carpool/internal/auth"
	"carpool/internal/bookings"
	"carpool/internal/clock"
	"carpool/internal/drivers"
	"carpool/internal/drives"
	"carpool/internal/geo"
	"carpool/internal/groups"
	"carpool/internal/guest"
	"carpool/internal/invites"
	"carpool/internal/jobs"
	"carpool/internal/live"
	"carpool/internal/moderation"
	"carpool/internal/plates"
	"carpool/internal/ws"
)

// readyTimeout bounds the readiness probe so a hung database cannot hold the
// probe open until the orchestrator's own timeout fires.
const readyTimeout = 2 * time.Second

// Deps are the collaborators the HTTP layer needs.
type Deps struct {
	// Ready reports whether downstream dependencies (currently Postgres) are
	// usable. A nil error means ready.
	Ready func(context.Context) error

	Pool     *pgxpool.Pool
	Clock    clock.Clock
	Issuer   *auth.TokenIssuer
	OTP      *auth.OTPService
	Sessions *auth.SessionService
	// Signup holds the tickets that stand between proving a phone number and
	// having an account, so that verifying a code does not have to demand a
	// profile from somebody who already has one.
	Signup *auth.SignupService
	Asks   *asks.Service
	// Bookings cancels a seat, whichever way it was booked.
	Bookings *bookings.Service
	// Invites admits new accounts, and decides whether a code is needed at all.
	Invites *invites.Service
	// Groups keeps the circles people already belong to — a school, an
	// employer — and what membership lets them do.
	Groups *groups.Service
	// Live shares where the driver and their passengers are, around the time
	// of a trip they are on together, and only then.
	Live *live.Service
	// Drives lets a driver pin the minute they leave.
	Drives *drives.Service
	// Account answers the two requests a person can make about their own data.
	Account *account.Service
	// Drivers records a driver's car, and works out what it drinks so that the
	// driver does not get to say.
	Drivers *drivers.Service
	// Moderation files complaints, works the queue and carries out what is
	// decided — including the cascade that a suspension is.
	Moderation *moderation.Service
	// Guest handles anonymous requests from stop QR pages.
	Guest *guest.Service

	// Plates asks the vehicle registry. Nil means plates cannot be looked up.
	Plates plates.Lookup

	// PhoneChange moves an account to another number, which is a change of
	// credential rather than of profile: see internal/auth/phone_change.go.
	PhoneChange *auth.PhoneChangeService
	// DeleteCode issues and spends the SMS code that DELETE /me requires.
	DeleteCode       *auth.DeleteCodeService
	Identity         *auth.IdentityService
	IdentityVerifier auth.IdentityTokenVerifier
	// OTPSignupClosed stops a phone code from creating a new account. Existing
	// accounts still sign in with one.
	OTPSignupClosed bool

	// Router snaps published routes to the road network.
	Router *geo.OSRM
	// Materializer runs immediately after a route is published so it is
	// matchable at once rather than at the next scheduled tick.
	Materializer *jobs.Materializer
	// OSRMDataVersion is stamped on stored routes so a map-data swap can
	// trigger re-snapping.
	OSRMDataVersion string
	// Hub fans chat messages out to foregrounded apps. Optional.
	Hub *ws.Hub

	// Location is the civil timezone this service reasons about days in,
	// Europe/Athens in production. A birthday, like a departure date, is a
	// calendar day rather than an instant, and half past eleven at night here is
	// already tomorrow in UTC.
	Location *time.Location

	// PublicBaseURL is where route links point, e.g. https://carpool.example.
	// Empty means links are made without an address, which the app treats as
	// "share the sentence only".
	PublicBaseURL string
	// InstallURL is where a route link's page sends somebody without the app.
	// Only an https address is ever shown.
	InstallURL string

	// Support is what running the app costs, from the deployment's settings.
	Support Support

	// WebDir holds the Expo web build, served under /app. Empty means there is
	// none, and neither the landing page nor a route link offers it.
	WebDir string

	// DevMode relaxes things that must stay strict in a deployment: OTP codes
	// go to the log instead of an SMS, and the browser is allowed to call this
	// API cross-origin so the Expo web build can be used for testing.
	DevMode bool

	// DevOTPLogOnly keeps a DEV_MODE server's codes in its log instead of the
	// response. For a DEV_MODE server reachable from the internet, where an
	// echoed code would let anybody who knows a number sign in as its owner.
	DevOTPLogOnly bool

	// OTPPerIPPerHour caps how many sign-in codes one address may ask for in an
	// hour, across every number. The per-number limit stops somebody flooding
	// one phone; it does nothing about one client asking for codes to thousands
	// of numbers, which is how SMS pumping bills the sender. Zero leaves it off,
	// which only tests want; the API binary always sets it.
	OTPPerIPPerHour int
}

// NewRouter builds the versioned HTTP handler.
func NewRouter(deps Deps) http.Handler {
	r := chi.NewRouter()
	r.Use(logServerErrors)
	r.Use(middleware.Recoverer)
	if deps.DevMode {
		r.Use(devCORS)
	}

	r.NotFound(func(w http.ResponseWriter, _ *http.Request) {
		writeError(w, http.StatusNotFound, "not_found", "the requested resource does not exist")
	})
	r.MethodNotAllowed(func(w http.ResponseWriter, _ *http.Request) {
		writeError(w, http.StatusMethodNotAllowed, "method_not_allowed", "that method is not allowed on this resource")
	})

	// The few routes anybody can open without an account share one limit per
	// address. See perIP for why it exists when the tokens cannot be guessed.
	public := newPerIP(60, time.Minute, time.Now)

	// The root of the hostname is a page for a person, like a route link.
	r.Get("/", deps.handleLanding)
	r.Head("/", deps.handleLanding)
	// Lets Android hand https route links straight to the app once installed.
	r.Get("/.well-known/assetlinks.json", deps.handleAssetLinks)
	r.Head("/.well-known/assetlinks.json", deps.handleAssetLinks)
	if deps.WebDir != "" {
		app := webApp(deps.WebDir)
		toApp := http.RedirectHandler("/app/", http.StatusMovedPermanently).ServeHTTP
		r.Get("/app", toApp)
		r.Head("/app", toApp)
		r.Get("/app/*", app)
		r.Head("/app/*", app)
		// Browsers ask the root for it on every page, the landing included.
		icon := favicon(deps.WebDir)
		r.Get("/favicon.ico", icon)
		r.Head("/favicon.ico", icon)
	}
	// Twenty messages a minute is a conversation typed fast. Each one is a push
	// on somebody's phone, and nothing else stopped forty in two seconds.
	chat := newPerIP(20, time.Minute, time.Now)
	// Thirty searches a minute is somebody moving pins around a lot.
	supply := newPerIP(30, time.Minute, time.Now)
	// Publishing is a few times a day for a person. The ceiling is for a
	// script filling the schedule with recurring routes, each of which
	// materialises three weeks of departures.
	publishing := newPerIP(20, time.Hour, time.Now)
	// A search box asks on every keystroke or two, so a person typing fast
	// stays well under two a second. The ceiling is for a script walking the
	// list, which costs a linear scan each time.
	places := newPerIP(120, time.Minute, time.Now)
	// An estimate routes through OSRM. A person moves pins around a little;
	// thirty a minute is a lot of that.
	estimates := newPerIP(30, time.Minute, time.Now)
	// A search costs routing calls per car, and repeating it is how somebody
	// would map who drives where.
	options := newPerIP(30, time.Minute, time.Now)
	// The app sends a position every few seconds and the service keeps at most
	// one per five, so sixty a minute is five times what a phone sends.
	positions := newPerIP(60, time.Minute, time.Now)
	if deps.Pool != nil {
		// A route link, as tapped in a chat. Outside /v1 because it is a page
		// for a person, not an API for the app.
		r.With(public.middleware).Get("/r/{token}", deps.handleRoutePage)
		if deps.Guest != nil {
			deps.guestPageRoutes(r.With(public.middleware))
		}
		// A group's join link and QR.
		r.With(public.middleware).Get("/j/{code}", deps.handleGroupPage)
		// A passenger's trip link, opened by their family.
		r.With(public.middleware).Get("/t/{token}", deps.handleTripPage)
		// Some chat apps ask with HEAD before they fetch a preview.
		r.With(public.middleware).Head("/r/{token}", deps.handleRoutePage)
	}

	r.Route("/v1", func(r chi.Router) {
		r.Get("/livez", handleLivez)
		// /health is the name used in ARCHITECTURE.md's API sketch; it is a
		// liveness probe, so it shares the handler.
		r.Get("/health", handleLivez)
		r.Get("/readyz", handleReadyz(deps.Ready))

		// The health probes above are the only routes that work without the
		// service dependencies, so that a half-configured process still reports
		// honestly rather than panicking.
		if deps.Pool == nil {
			return
		}

		r.Get("/regions", deps.handleListRegions)

		// Public, because joining asks for a home town before there is a
		// session to ask it with. The list is Greek place names out of
		// OpenStreetMap, embedded in the binary — public data, and a search
		// through it is a linear scan of 12k rows measured at under a
		// millisecond, so there is neither a secret nor a cost to protect.
		r.With(places.middleware).Get("/places", deps.handlePlaces)
		// The same list, asked by coordinate instead: «Από εδώ» on a form.
		r.With(places.middleware).Post("/places/near", handlePlaceNear)

		// What a route link says, for the app to show before anybody has an
		// account. Only what the page says; see store.SharedRoute.
		r.With(public.middleware).Get("/shared-routes/{token}", deps.handleSharedRoute)
		r.With(public.middleware).Get("/shared-trips/{token}", deps.handleSharedTrip)

		r.Route("/auth", func(r chi.Router) {
			// Guarded on their collaborator like every other group here: these
			// three dereference deps.Signup, and a half-wired process should
			// answer 404 rather than panic on the first sign-in.
			if deps.Signup != nil {
				if deps.OTPPerIPPerHour > 0 {
					otpIP := newPerIP(deps.OTPPerIPPerHour, time.Hour, time.Now)
					r.With(otpIP.middleware).Post("/otp/request", deps.handleOTPRequest)
				} else {
					r.Post("/otp/request", deps.handleOTPRequest)
				}
				r.Post("/otp/verify", deps.handleOTPVerify)
				r.Post("/signup/complete", deps.handleSignupComplete)
			}
			r.Post("/refresh", deps.handleRefresh)
			r.Post("/logout", deps.handleLogout)
			if deps.Identity != nil && deps.IdentityVerifier != nil {
				r.Post("/identity/{provider}", deps.handleIdentitySignIn)
				r.Post("/identity/signup/complete", deps.handleIdentitySignup)
			}
		})

		r.Group(func(r chi.Router) {
			r.Use(requireAuth(deps.Issuer, deps.Pool))
			if deps.Guest != nil {
				r.Get("/guest/requests", deps.handleGuestPending)
				r.Post("/guest/requests/{id}/reveal", deps.handleGuestReveal)
				r.Post("/guest/requests/{id}/accept", deps.handleGuestAccept)
				r.Post("/guest/requests/{id}/decline", deps.handleGuestDecline)
			}

			r.Get("/me", deps.handleGetMe)
			r.Patch("/me", deps.handlePatchMe)
			if deps.Identity != nil && deps.IdentityVerifier != nil {
				r.Post("/me/identities/{provider}", deps.handleIdentityLink)
			}
			r.Put("/me/contact-phone", deps.handleSetContactPhone)
			if deps.Account != nil && deps.DeleteCode != nil {
				r.Get("/me/export", deps.handleExportMe)
				r.Post("/me/delete-code", deps.handleRequestDeleteCode)
				r.Delete("/me", deps.handleDeleteMe)
			}
			r.Put("/me/push-token", deps.handlePutPushToken)
			r.Delete("/me/push-token", deps.handleDeletePushToken)

			// A driver seeing and retiring their own routes. Reads and writes
			// the pool directly, so there is no collaborator to guard on.
			r.Get("/me/routes", deps.handleMyRoutes)
			r.Get("/me/pet", deps.handleGetPet)
			r.Put("/me/pet", deps.handlePutPet)
			r.Delete("/me/pet", deps.handleDeletePet)

			// What the caller is still waiting on. Read-only over the pool, so
			// it sits outside the matcher's guard below — see the handler.
			r.Get("/requests/mine", deps.handleMyRequests)
			// One request, with the state the server derives for it. Read-only
			// too; the static /mine above wins over the {id} here.
			r.Get("/requests/{id}", deps.handleGetRequest)

			// The home screen in one read: next trip, what waits on the caller,
			// the request they wait on. Read-only over the pool, one snapshot.
			r.Get("/home", deps.handleHome)
			// The home signs: places real routes reach from here.
			r.Get("/places/popular", deps.handlePopularPlaces)

			// The other direction: which roads people are waiting on, for a
			// driver deciding whether publishing is worth it. Counts only, and
			// behind auth because it is other people's journeys.
			r.Get("/demand", deps.handleDemand)
			r.Delete("/me/routes/{id}", deps.handleRetireRoute)
			// An edit, in place. It shares the publish limit: it is the same
			// form, and it rewrites up to three weeks of departures.
			r.With(publishing.perUser).Put("/me/routes/{id}", deps.handleEditRoute)
			r.Post("/me/routes/{id}/share", deps.handleShareRoute)
			r.Put("/me/routes/{id}/nudge", deps.handleRouteNudge)
			r.Delete("/me/routes/{id}/share", deps.handleRevokeRouteShare)

			if deps.PhoneChange != nil {
				r.Post("/me/phone/request", deps.handleRequestPhoneChange)
				r.Post("/me/phone/confirm", deps.handleConfirmPhoneChange)
			}

			r.Put("/me/photo", deps.handlePutPhoto)
			r.Delete("/me/photo", deps.handleDeletePhoto)

			// Guarded on its own collaborator: without it there is no way to
			// become a driver at all, and a nil dereference would be a panic
			// rather than an honest 404.
			if deps.Drivers != nil {
				r.Put("/me/driver", deps.handlePutDriver)

				// The garage. A driver with one car never opens it; a driver
				// with a van at the weekend chooses per trip.
				r.Get("/me/vehicles", deps.handleListVehicles)
				r.Post("/me/vehicles", deps.handleAddVehicle)
				r.Post("/me/vehicles/{id}/default", deps.handleSetDefaultVehicle)
				r.Delete("/me/vehicles/{id}", deps.handleRetireVehicle)

				r.Get("/vehicles/makes", deps.handleListVehicleMakes)
				r.Get("/vehicles/models", deps.handleListVehicleModels)
			}

			// No collaborator to guard: the settlement list is embedded in
			// the binary, so these handlers cannot be half-wired.
			r.Get("/places/points", deps.handleMeetingPoints)
			r.Post("/places/points", deps.handleProposeMeetingPoint)
			r.Get("/me/meeting-points", deps.handleMyMeetingPointProposals)
			if deps.Moderation != nil {
				r.Get("/me/reports", deps.handleMyReports)
			}

			// Moderation. The check is a database read on every request, so a
			// revoked moderator stops being one at once rather than when their
			// access token expires.
			r.Route("/moderation", func(r chi.Router) {
				r.Use(deps.requireModerator)
				r.Get("/meeting-points", deps.handlePendingMeetingPoints)
				r.Post("/meeting-points/{id}/approve", deps.handleDecideMeetingPoint(true))
				r.Post("/meeting-points/{id}/reject", deps.handleDecideMeetingPoint(false))
				r.Post("/meeting-points/edit", deps.handleModeratorEdit)
				r.Delete("/places/points/photo", deps.handleRemovePointPhoto)

				if deps.Moderation != nil {
					r.Get("/reports", deps.handleOpenReports)
					r.Post("/reports/{id}/dismiss", deps.handleDecideReport(false))
					r.Post("/reports/{id}/suspend", deps.handleDecideReport(true))
					r.Post("/users/{id}/reinstate", deps.handleReinstate)
				}
			})

			if deps.Router != nil {
				r.With(publishing.perUser).Post("/routes", deps.handleCreateRoute)
				// A POST because it carries coordinates: a query string ends up
				// in proxy logs, analytics and history, and a pair of
				// coordinates is where somebody lives and where they go.
				r.With(estimates.perUser).Post("/estimates", deps.handleEstimate)
				// Same budget as an estimate: one OSRM call per pin move.
				r.With(estimates.perUser).Post("/routes/preview", deps.handleRoutePreview)
			}
			if deps.Asks != nil {
				r.Post("/requests", deps.handleCreateRequest)
				r.With(options.perUser).Post("/options", deps.handleOptions)
				r.Delete("/requests/{id}", deps.handleCancelRequest)
				r.Get("/requests/{id}/alternatives", deps.handleRequestAlternatives)
				r.Post("/bookings/{id}/again", deps.handleAgain)
				// Rate limited per person, on its own budget so that searching
				// cannot use up somebody's chat: each call is a spatial query,
				// and asking in a loop is how a floor is probed.
				r.With(supply.perUser).Post("/supply", deps.handleSupply)
				r.Get("/asks/pending", deps.handlePendingAsks)
				r.Get("/asks/{id}", deps.handleGetAsk)
				r.Post("/asks/{id}/accept", deps.handleAcceptAsk)
				r.Post("/asks/{id}/decline", deps.handleDeclineAsk)
				r.Post("/asks/{id}/proposal", deps.handleProposePoint)
				r.Post("/requests/{id}/proposal/accept", deps.handleAcceptPoint)
				r.Delete("/requests/{id}/proposal", deps.handleRejectPoint)
			}

			// Guarded on its own collaborator: the handler dereferences
			// deps.Bookings, and hanging it off the asks check would panic in
			// any wiring that has one and not the other.
			if deps.Bookings != nil {
				r.Delete("/bookings/{id}", deps.handleCancelBooking)
			}

			deps.tripDayRoutes(r)
			r.Get("/trips/upcoming", deps.handleUpcomingTrips)
			// What is on the road now, anonymously. See store.LiveMap.
			r.Get("/live/map", deps.handleLiveMap)
			r.Get("/trips/past", deps.handlePastTrips)
			r.Get("/invites/mine", deps.handleMyInvite)
			r.Get("/me/privacy", deps.handlePrivacy)
			r.Put("/me/privacy", deps.handleSetPrivacy)
			r.Get("/me/favorites", deps.handleFavorites)
			r.Put("/me/favorites/{id}", deps.handleSetFavorite)
			r.Delete("/me/favorites/{id}", deps.handleSetFavorite)
			r.Get("/me/payment", deps.handleGetPayment)
			r.Put("/me/payment", deps.handlePutPayment)
			r.Get("/me/news", deps.handleNews)
			r.Get("/me/watches", deps.handleWatches)
			r.Post("/me/watches", deps.handleCreateWatch)
			r.Patch("/me/watches/{id}", deps.handleSetWatch)
			r.Delete("/me/watches/{id}", deps.handleDeleteWatch)
			r.Post("/me/watches/{id}/dismiss", deps.handleDismissHit)
			r.Get("/me/rules", deps.handleRules)
			r.Put("/me/rules", deps.handleSetRules)
			r.Get("/me/music", deps.handleMusic)
			r.Put("/me/music", deps.handleSetMusic)
			r.Get("/me/channels", deps.handleGetChannels)
			r.Put("/me/channels", deps.handlePutChannels)
			r.Get("/me/safety-contact", deps.handleSafetyContact)
			r.Put("/me/safety-contact", deps.handleSetSafetyContact)
			r.Delete("/me/safety-contact", deps.handleDeleteSafetyContact)
			r.Get("/support", deps.handleSupport)
			r.Get("/me/travel-prefs", deps.handleTravel)
			r.Put("/me/travel-prefs", deps.handleSetTravel)
			r.Get("/routes/{id}/announce", deps.handleAnnounce(true))
			r.Post("/routes/{id}/announce", deps.handleAnnounce(true))
			r.Get("/requests/{id}/announce", deps.handleAnnounce(false))
			r.Post("/requests/{id}/announce", deps.handleAnnounce(false))
			if deps.Groups != nil {
				r.Get("/groups/mine", deps.handleMyGroups)
				r.Post("/groups", deps.handleCreateGroup)
				r.Post("/groups/join", deps.handleJoinGroup)
				r.Delete("/groups/{id}/membership", deps.handleLeaveGroup)
				r.Post("/groups/{id}/code", deps.handleRotateGroupCode)
				r.Get("/groups/{id}/trips.csv", deps.handleGroupExport)
				r.Get("/groups/{id}/stats", deps.handleGroupStats)
				r.Put("/groups/{id}/mute", deps.handleMuteGroup)
			}
			r.Route("/trips/{id}", func(r chi.Router) {
				r.Get("/", deps.handleGetTrip)
				r.Post("/confirm", deps.handleConfirmTrip)
				if deps.Guest != nil {
					r.Get("/guests", deps.handleTripGuests)
				}
				if deps.Bookings != nil {
					r.Delete("/", deps.handleCancelTrip)
				}
				r.Post("/rate", deps.handleRateTrip)
				r.Post("/share", deps.handleShareTrip)
				r.Delete("/share", deps.handleRevokeTripShare)
				r.Get("/messages", deps.handleListMessages)
				r.With(chat.perUser).Post("/messages", deps.handlePostMessage)
				if deps.Hub != nil {
					r.Get("/socket", deps.handleTripSocket)
				}
				if deps.Drives != nil {
					r.Post("/drive", deps.handleStartDrive)
					r.Patch("/drive", deps.handleAdjustDrive)
					r.Post("/drive/end", deps.handleEndDrive)
					r.Post("/here", deps.handleHere)
				}
				if deps.Live != nil {
					r.Get("/live", deps.handleLive)
					r.With(positions.perUser).Put("/position", deps.handlePutPosition)
					r.Delete("/position", deps.handleStopPosition)
				}
			})

			r.Get("/me/blocks", deps.handleMyBlocks)
			r.Route("/users/{id}", func(r chi.Router) {
				r.Get("/photo", deps.handleGetPhoto)
				r.Head("/photo", deps.handleGetPhoto)
				r.Post("/block", deps.handleBlockUser)
				r.Delete("/block", deps.handleUnblockUser)
				if deps.Moderation != nil {
					r.Post("/report", deps.handleReportUser)
				}
			})
		})
	})

	return r
}

func handleLivez(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]string{"status": "alive"})
}

func handleReadyz(ready func(context.Context) error) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(r.Context(), readyTimeout)
		defer cancel()

		if ready != nil {
			if err := ready(ctx); err != nil {
				writeError(w, http.StatusServiceUnavailable, "not_ready", "dependencies are not ready")
				return
			}
		}
		writeJSON(w, http.StatusOK, map[string]string{"status": "ready"})
	}
}

// chiURLParam reads a path parameter. It exists so handlers do not each import
// chi directly.
func chiURLParam(r *http.Request, name string) string {
	return chi.URLParam(r, name)
}

// routingDeadline bounds an OSRM call made while a client waits.
const routingDeadline = 15 * time.Second

func contextWithRoutingDeadline(r *http.Request) (context.Context, context.CancelFunc) {
	return context.WithTimeout(r.Context(), routingDeadline)
}
