package api

import (
	"encoding/hex"
	"errors"
	"net/http"
	"net/url"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"carpool/internal/photos"
	"carpool/internal/places"
	"carpool/internal/plates"
	"carpool/internal/store"
	"carpool/internal/tripday"
)

func (d Deps) tripDay() *tripday.Service {
	return &tripday.Service{Pool: d.Pool, Now: d.now, Live: d.Live}
}

// tripDayRoutes mounts slice 5 «the trip»; see docs/plan/trip-contract.md.
func (d Deps) tripDayRoutes(r chi.Router) {
	r.Post("/bookings/{id}/plate-confirm", d.handlePlateConfirm)
	r.Post("/bookings/{id}/stop-request", d.handleStopRequest)
	r.Post("/bookings/{id}/come-to-you", d.handleComeToYou)
	r.Delete("/bookings/{id}/come-to-you", d.handleCancelComeToYou)
	r.Post("/bookings/{id}/trust-mark", d.handleTrustMark)
	r.Get("/me/trust", d.handleMyTrust)
	// Each new plate is a question to the public registry, and walking through
	// plates is how somebody would harvest it.
	lookups := newPerIP(10, time.Minute, time.Now)
	r.With(lookups.perUser).Get("/vehicles/plate/{plate}", d.handlePlateLookup)
	r.Put("/places/points/photo", d.handlePutPointPhoto)
	r.Get("/places/points/photo", d.handleGetPointPhoto)
}

func tripDayError(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, tripday.ErrNotFound):
		writeError(w, http.StatusNotFound, "not_found", "no such booking")
	case errors.Is(err, tripday.ErrNotNow):
		writeError(w, http.StatusConflict, "not_now", "not at this time of the trip")
	case errors.Is(err, tripday.ErrNotShared):
		writeError(w, http.StatusConflict, "position_not_shared", "the passenger has not shared where they are")
	default:
		writeError(w, http.StatusInternalServerError, "internal", "that could not be done")
	}
}

func (d Deps) handlePlateConfirm(w http.ResponseWriter, r *http.Request) {
	userID, booking, ok := d.callerAndID(w, r)
	if !ok {
		return
	}
	var body struct {
		Matches *bool `json:"matches"`
	}
	if !decodeJSON(w, r, &body) {
		return
	}
	if body.Matches == nil {
		writeError(w, http.StatusBadRequest, "invalid_request", "matches is required")
		return
	}
	if err := d.tripDay().ConfirmPlate(r.Context(), userID, booking, *body.Matches); err != nil {
		tripDayError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (d Deps) handleStopRequest(w http.ResponseWriter, r *http.Request) {
	userID, booking, ok := d.callerAndID(w, r)
	if !ok {
		return
	}
	stop, err := d.tripDay().RequestStop(r.Context(), userID, booking)
	if err != nil {
		tripDayError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"stop": stop})
}

func comeToYouJSON(metres int) map[string]any {
	return map[string]any{"walk_m": metres, "walk_min": tripday.WalkMinutes(metres)}
}

func (d Deps) handleComeToYou(w http.ResponseWriter, r *http.Request) {
	userID, booking, ok := d.callerAndID(w, r)
	if !ok {
		return
	}
	walk, err := d.tripDay().ComeToYou(r.Context(), userID, booking)
	if err != nil {
		tripDayError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, comeToYouJSON(walk))
}

func (d Deps) handleCancelComeToYou(w http.ResponseWriter, r *http.Request) {
	userID, booking, ok := d.callerAndID(w, r)
	if !ok {
		return
	}
	if err := d.tripDay().CancelComeToYou(r.Context(), userID, booking); err != nil {
		tripDayError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (d Deps) handleTrustMark(w http.ResponseWriter, r *http.Request) {
	userID, booking, ok := d.callerAndID(w, r)
	if !ok {
		return
	}
	var body struct {
		Same *bool `json:"same"`
	}
	if !decodeJSON(w, r, &body) {
		return
	}
	if body.Same == nil {
		writeError(w, http.StatusBadRequest, "invalid_request", "same is required")
		return
	}
	if err := d.tripDay().MarkTrust(r.Context(), userID, booking, *body.Same); err != nil {
		tripDayError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (d Deps) handleMyTrust(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	out, err := d.tripDay().MyTrust(r.Context(), userID)
	if err != nil {
		tripDayError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, out)
}

// addTripDay puts the slice 5 keys on a trip card: on the card itself for a
// passenger, on each passenger for the driver.
func (d Deps) addTripDay(r *http.Request, userID uuid.UUID, trip store.TripDetail,
	out map[string]any, passengers []map[string]any,
) error {
	seats, err := d.tripDay().Seats(r.Context(), trip.OccurrenceID, userID)
	if err != nil {
		return err
	}
	if trip.Role == store.RolePassenger {
		seat, ok := seats[userID]
		if !ok {
			return nil
		}
		out["board"] = seat.Board
		out["plate_confirmed"] = seat.PlateConfirmed
		out["trust_marked"] = seat.TrustMarked
		out["come_to_you"] = nil
		if seat.ComeToYouM != nil {
			out["come_to_you"] = comeToYouJSON(*seat.ComeToYouM)
		}
		return nil
	}
	for i, p := range trip.Passengers {
		seat, ok := seats[p.UserID]
		if !ok {
			continue
		}
		passengers[i]["board"] = seat.Board
		passengers[i]["to_point_m"] = seat.ToPointM
		passengers[i]["come_to_you"] = seat.ComeToYouM != nil
		passengers[i]["trust_marked"] = seat.TrustMarked
	}
	return nil
}

func (d Deps) handlePlateLookup(w http.ResponseWriter, r *http.Request) {
	raw, err := url.PathUnescape(chiURLParam(r, "plate"))
	if err != nil {
		raw = ""
	}
	plate, err := plates.Normalise(raw)
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_request", "that is not a plate number")
		return
	}
	if d.Plates == nil {
		writeError(w, http.StatusServiceUnavailable, "lookup_unavailable", "plates cannot be looked up now")
		return
	}
	car, err := plates.Cached(r.Context(), d.Pool, d.now(), d.Plates, plate)
	switch {
	case errors.Is(err, plates.ErrNotFound):
		writeError(w, http.StatusNotFound, "plate_not_found", "the registry has no vehicle with that plate")
	case errors.Is(err, plates.ErrBadPlate):
		writeError(w, http.StatusBadRequest, "invalid_request", "that is not a plate number")
	case errors.Is(err, plates.ErrUnavailable):
		writeError(w, http.StatusServiceUnavailable, "lookup_unavailable", "plates cannot be looked up now")
	case err != nil:
		writeError(w, http.StatusInternalServerError, "internal", "the plate could not be looked up")
	default:
		writeJSON(w, http.StatusOK, car)
	}
}

func pointPhotoURL(id string, sum []byte) string {
	return "/v1/places/points/photo?point=" + url.QueryEscape(id) + "&v=" + hex.EncodeToString(sum)[:12]
}

// addPointPhotos fills photo_url on the points that have a photo.
func (d Deps) addPointPhotos(r *http.Request, points []places.MeetingPoint) error {
	ids := make([]string, len(points))
	for i, p := range points {
		ids[i] = p.ID
	}
	sums, err := store.MeetingPointPhotoSums(r.Context(), d.Pool, ids)
	if err != nil {
		return err
	}
	for i := range points {
		if sum, ok := sums[points[i].ID]; ok {
			u := pointPhotoURL(points[i].ID, sum)
			points[i].PhotoURL = &u
		}
	}
	return nil
}

func (d Deps) handlePutPointPhoto(w http.ResponseWriter, r *http.Request) {
	userID, ok := callerID(r.Context())
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "a bearer token is required")
		return
	}
	point, found, err := store.MeetingPointByID(r.Context(), d.Pool, r.URL.Query().Get("point"))
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "the photo could not be saved")
		return
	}
	if !found {
		writeError(w, http.StatusNotFound, "not_found", "no such meeting point")
		return
	}
	body := http.MaxBytesReader(w, r.Body, photos.MaxUpload+1)
	defer body.Close()
	photo, err := photos.Canonicalise(body)
	switch {
	case errors.Is(err, photos.ErrTooLarge):
		writeError(w, http.StatusRequestEntityTooLarge, "too_large", "that image is too large")
		return
	case err != nil:
		writeError(w, http.StatusBadRequest, "invalid_image", "that is not a JPEG or PNG")
		return
	}
	err = store.SaveMeetingPointPhoto(r.Context(), d.Pool, point, userID, photo.Data, photo.ContentType, photo.SHA256)
	switch {
	case errors.Is(err, store.ErrNotAtPoint):
		writeError(w, http.StatusForbidden, "forbidden", "only somebody who meets at this point may add its photo")
	case err != nil:
		writeError(w, http.StatusInternalServerError, "internal", "the photo could not be saved")
	default:
		w.WriteHeader(http.StatusNoContent)
	}
}

func (d Deps) handleGetPointPhoto(w http.ResponseWriter, r *http.Request) {
	var data []byte
	var contentType string
	err := d.Pool.QueryRow(r.Context(),
		`SELECT data, content_type FROM meeting_point_photos WHERE point_id = $1`,
		r.URL.Query().Get("point")).Scan(&data, &contentType)
	if errors.Is(err, pgx.ErrNoRows) {
		writeError(w, http.StatusNotFound, "not_found", "no photo")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "the photo could not be read")
		return
	}
	// As for faces: behind the session, so no cache keeps it.
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Content-Type", contentType)
	w.Header().Set("X-Content-Type-Options", "nosniff")
	_, _ = w.Write(data)
}

// handleRemovePointPhoto lets a moderator take a photo down; the next upload
// then stands.
func (d Deps) handleRemovePointPhoto(w http.ResponseWriter, r *http.Request) {
	if _, err := d.Pool.Exec(r.Context(), `DELETE FROM meeting_point_photos WHERE point_id = $1`,
		r.URL.Query().Get("point")); err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "the photo could not be removed")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
