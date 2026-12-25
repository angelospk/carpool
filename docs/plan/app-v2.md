# App v2: από το πρωτότυπο στο Flutter

Πηγή αλήθειας: `specs/IDEAS.md` (κερδίζει τα υπόλοιπα), μετά `design/DESIGN.md` και `design/screens-*.js`.
Κατάσταση: `todo` · `wip` · `done` (με το test) · `blocked` (με ό,τι μόνο ο Άγγελος μπορεί να δώσει).

**Επόμενο βήμα:** ευρήματα Greptile 1/3, μετά slices 5–8 σε lanes (απόφαση 9).
Όλη η e2e σουίτα (12 σενάρια) πράσινη μετά το slice 4.
Το σκούρο θέμα ανάβει όταν φύγει και το τελευταίο `Ink`.
Go tests: `CARPOOL_TEST_DSN` στο docker `carpool-v2-pg` (55441), σβήνει στο τέλος.

## Νέες αποφάσεις (Άγγελος, 25/12 βράδυ, μέσω του αρχικού thread). Κερδίζουν όπου διαφέρουν.

1. **Το Flutter είναι η εφαρμογή.** Καμία νέα δουλειά στο Expo `app/`. Το API μένει συμβατό ως το cutover (slice 10).
2. **PR και review (πληρωμένες μονάδες).** Το #16 είναι το μόνο PR, μένει draft ως το τέλος. Πριν από κάθε push πολλών commit: έλεγχος ότι draft και push δεν ξεκινούν πληρωμένο review (config αν χρειαστεί). **Greptile: το πολύ 3** συνολικά, χειροκίνητα, σε business logic: (1) κρεμμύδι slice 3, (2) χρήματα και επισκέπτης slices 4+6, (3) το τελικό PR. Μετρητής: **1/3** (slice 3, σε αναμονή των ευρημάτων). **Astra: σύντομα**, `medium`, ένας γύρος, μόνο τα ριψοκίνδυνα Go αρχεία, μόνο slices 3, 4, 5, 6. Όχι άλλες βοηθητικές εργασίες σε Astra. Δεύτερη ματιά: Gemini Helium.
3. **Εξωτερικές υπηρεσίες: όλες mock.** Είσοδος Google και Apple, χωρίς email· OTP μόνο για παλιούς λογαριασμούς και dev, πίσω από config· οι παλιοί μπορούν να συνδέσουν Google/Apple. Τηλέφωνο προαιρετική επαφή, φαίνεται μετά τη συμφωνία. **SMS όχι στον επισκέπτη**: η σελίδα δείχνει 4ψήφιο κωδικό, ο οδηγός καλεί, ο επισκέπτης τον λέει, ο οδηγός τον πληκτρολογεί. Πριν από αυτό: ένα ανοιχτό αίτημα ανά αριθμό και συσκευή, όρια ανά στάση, αριθμό και IP. Η σελίδα ανανεώνεται μόνη της (poll ή SSE). Ενημέρωση `specs/IDEAS.md` §11.1, `design/screens-f.js`, οθόνες εισόδου στο `design/`. Στο κρεμμύδι «επαληθευμένο κινητό» → «επαληθευμένος λογαριασμός». Κάθε υπηρεσία πίσω από ένα Go interface με mock που αρνείται να ξεκινήσει σε production χωρίς ρητό flag. Νέο `docs/REAL_SERVICES.md`, σημεία `TODO(real-service)`.
4. **Slice 9, δίχτυ ασφαλείας** (A ταξίδια σε πραγματικό stack μέσα από τον Dart client, <3′· B κοινά fixtures fake/server· C smoke 3 ροών στο emulator· D upgrade βάσης από 00048 και down κάθε migration· **E γρήγορα Go tests με template database, ΠΡΙΝ από το slice 3** (στόχος <10′, σήμερα ~70′)· F ένα υποχρεωτικό PR gate ~10′ με path filters και health check μετά το deploy· G κάθε A1–A7 να έχει φανεί να αποτυγχάνει). Να διορθωθούν τα κόκκινα e2e του #16 (auth_otp, driver_vehicle_publish).
5. **Slice 10, cutover (τελευταίο, μέσα στο #16):** tag `expo-final` στο master, μεταφορά ή συνειδητή εγκατάλειψη κάθε οθόνης μόνο-Expo (`docs/flutter-parity-2026-12.md`), το `/get` σερβίρει Flutter APK, αντικατάσταση του web build `/app` και των share links, φεύγει το Expo CI και το `app/`. Γραμμένο τι γίνεται σε όποιον έχει το παλιό. Ισχύει μόνο με merge του Άγγελου.
6. **Υπόλοιπο:** από το `qa-fixes-2026-11-16` το `fcb0b5a` (400 σε αδύνατα στοιχεία κινητήρα/CO2) με τα tests του. Το `7ca43ea` είναι Expo: στο Flutter η λάθος ημερομηνία γέννησης λέει «λάθος ημερομηνία», όχι «είσαι μικρός».
7. **Βάση/γλώσσα:** άλλος agent κάνει benchmark στο `research/db-bench`· δεν το περιμένουμε, δεν αλλάζουμε κάτι. Business rules έξω από τους HTTP handlers. Δεν μένουν ανοιχτοί emulators.
8. **Όχι άλλο Astra** (τέλος των credits, 25/12 βράδυ). Ούτε για review: όπου γράφει Astra, το κάνει το Gemini Helium.

9. **Νέα σειρά (Άγγελος, 25/12 20:58, κερδίζει το 8 και τον μετρητή του 2):** όλα τα υπόλοιπα slices παράλληλα, με Astra `medium` και Sonnet παιδιά σε δικά τους worktrees. Ένας integrator γράφει στο `feat/app-v2`, pushάρει και κρατά αυτό το plan. Ένα PR (#16)· τα lanes δεν γίνονται PR. **Greptile: 1 ακόμα**, στο τελικό PR. Σύντομο δεύτερο μάτι στα ριψοκίνδυνα diffs (4, 5, 6, είσοδος) από μοντέλο που δεν τα έγραψε (Gemini Helium ή Astra). Migrations ανά lane: επισκέπτης 00060–64, είσοδος 00065–69, slice 7 00070–79, slice 5 00080–89.

| Lane | Ποιος | Δουλειά |
|---|---|---|
| A | Astra | slice 6 (`qr`, `guest*`, `guest-req`) |
| B | Astra | είσοδος Google/Apple, mocks, `docs/REAL_SERVICES.md`, `fcb0b5a` |
| C | Sonnet | slice 7 με server |
| D | Sonnet | slice 7 χωρίς νέους πίνακες |
| E | Astra | slice 5 server |
| integrator | Sonnet | slice 5 Flutter |
| F | Astra | slice 9 A, B, D |
| G | Sonnet | slice 8 φωνή |

Μετά: 9 C, F, G και τελευταίο το 10.

10. **Άγγελος, 25/12 αργά: τέλος τα Astra.** Τα A και B διακόπηκαν (WIP commits στα branches τους). Ό,τι έμεινε από A, B, E, F το κάνουν Sonnet παιδιά. Δεύτερο μάτι: μόνο Gemini Helium.

Σειρά μετά από αυτά (πριν το 9): 2 → **9E** → 3 → 4 → 5 → 6 → 7 → 8 → 9 (A–D, F, G) → 10.

## Σειρά

| Slice | Περιεχόμενο | Κατάσταση |
|---|---|---|
| 0 | Αυτό το σχέδιο | done |
| 0b | «Μόνο γυναίκες» σε όλο το αμάξι, `non_binary` (server) | done (`internal/match`, `internal/asks`, `internal/api` women-only tests) |
| 1 | Tokens ανοιχτό/σκούρο, γραμματοσειρές, κοινά widgets, contrast test, `home`, `request`, `drive` | done (review Astra: όλα διορθώθηκαν) |
| 2 | `search`, `items`, `pet`, `options`, `waiting`, `seat`, `offer`, `trunk`, `deal`, `offers` | done |
| 3 | Κρεμμύδι στον server, `onion`, `widen`, `notify`, `prefs`, `groups` | done (review Helium server: 1 διορθώθηκε, 3 απορρίφθηκαν) |
| 4 | Χρήματα: `price`, `budget`, λογαριασμός στο τέλος, `after` | done (`internal/settle`, Go money_test, money_test.dart, e2e history_complete_rate_again) |
| 5 | Ταξίδι: `trip`, `point`, `board`, `chat`, `safety`, `net`, `fetch`, `wallet`, `trust`, `car`, `car-add` | done |
| 6 | Επισκέπτης από QR: `qr`, `guest*` | done |
| 7 | `radar`, `rules`, `music`, `tour`, `guide`, `chapter`, `support`, αποτυχίες, λογαριασμός | partial: μένουν οθόνες εισόδου, `offline`, κεφάλαια οδηγού |
| 8 | Φωνή: `voice` | todo |
| 9 | Δίχτυ ασφαλείας (E πριν το 3) | wip: E done (`testdb` με template, `go test ./internal/...` σε 44″ από ~70′) |
| 10 | Cutover: φεύγει το Expo | todo |

## Αποφάσεις (τεχνικές, δικές μου)

1. **Ένας κανόνας συμβατότητας στη βάση.** Συνάρτηση SQL `ride_allowed(driver, passenger, occurrence)`
   (φύλο, σύμμαχοι, έλεγχος, στρώμα) που τη διαβάζουν `gross.go`, `waiting.go`, `miss.go`,
   `supply.go` και `accept.go`. Στην αποδοχή τρέχει με κλειδωμένη την occurrence, άρα δύο
   ταυτόχρονες αποδοχές δεν βάζουν ασύμβατους ανθρώπους στο ίδιο αμάξι.
2. **Φύλο:** `female, male, other, non_binary`, `NULL` = «δεν λέω». `women_only` το ανάβει `female`
   ή `non_binary`. `women_only_nb` = «και non-binary» (υποχρεωτικό για non_binary).
3. **Έλεγχος ταυτότητας:** δεν υπάρχει ακόμα έγγραφος έλεγχος. «Ελεγμένος» = 3 σήματα Wallet από
   διαφορετικούς ανθρώπους. Το φίλτρο είναι σβηστό εξ ορισμού, αλλιώς δεν βρίσκεις κανέναν.
4. **Τιμή:** `bookings.price_eur` μένει, και γίνεται το «έως Χ €» (ταβάνι). Νέο
   `final_price_eur`, γράφεται όταν φτάσουν. Το Expo συνεχίζει να διαβάζει `price_eur`.
5. **Συμβατότητα Expo:** μόνο νέα προαιρετικά πεδία και νέα endpoints.
8. **Αίτημα οδηγού:** «Παίρνεις μαζί σου;» + όνομα, όχι «τη Μαρία» (το άρθρο θέλει φύλο, που δεν φαίνεται).
   Πιστοποίηση και «19 από τα 20» μπαίνουν όταν υπάρξουν τα δεδομένα.
6. **Support:** ποσά κόστους μόνο από config του server. Χωρίς config, η οθόνη δεν γράφει αριθμούς.
7. **ΚΤΕΛ:** δεν υπάρχουν δεδομένα (issue #15). Δεν εμφανίζεται πουθενά.

## Σχέδιο server (μετά την κριτική του Astra, 25/12)

**Κρεμμύδι, όπως χτίστηκε.** `seen_layer` για τον ρόλο του οδηγού, `find_layer` για του επιβάτη.
Στο στρώμα 2 μετρούν όλες οι ομάδες (όχι επιλογή ανά ομάδα). Τα φίλτρα ισχύουν για όλο το αμάξι, το
στρώμα μόνο οδηγός↔επιβάτης. Η αλλαγή ανά διαδρομή/αναζήτηση είναι `visibility jsonb` (λείπει = προφίλ).
Διαδρομή ή επιβάτης με περιορισμό δεν μπαίνει σε δημόσια σύνολα ούτε στον χάρτη. Ο δημόσιος σύνδεσμος
`/r/` μένει: τον μοιράζεται ο ίδιος ο οδηγός. Γυναίκα μπορεί να δέχεται και non-binary (00055).

**Κρεμμύδι, αρχικό σχέδιο.** Δύο κατευθύνσεις: `user_privacy` έχει `seen_layer`/`find_layer` (1–4), επιλεγμένες
ομάδες, `verified_only`, `women_only`, `allies_only`. Ταίριασμα μόνο αν συμφωνούν και οι δύο.
Κάθε αίτημα και κάθε αγγελία κρατά **αντίγραφο** (στήλες, `NULL` = προφίλ). Δεν λέμε ποιος ή πόσοι
είναι στο επόμενο στρώμα (μόνο boolean), το άνοιγμα ισχύει για μία αναζήτηση.
**Σύμμαχοι:** αμοιβαίο, ρητή συγκατάθεση, σβήνει με τον λογαριασμό, ποτέ σε logs, ειδοποιήσεις, στατιστικά.
**Σήματα Wallet:** `trust_marks(user, by_user, occurrence, created_at, expires_at)`, μοναδικό ανά ζεύγος,
ένας χρόνος, χωρίς έγγραφο ή αριθμό. Μόνο συνεπιβάτης της ίδιας διαδρομής δίνει σήμα.

**Χρήματα (slice 4).** `final_price_eur` + `final_breakdown jsonb` ανά κράτηση: κάθε κομμάτι δρόμου
μοιράζεται σε όσους ήταν μέσα, ο οδηγός μετρά ένα μερίδιο, ποτέ πάνω από το `price_eur` (ταβάνι).
Ακυρωμένες κρατήσεις δεν πληρώνουν. Τα διόδια μπαίνουν στο κόστος όπως σήμερα. **Αλλαγή για το
Expo:** δείχνει το ταβάνι αντί για σταθερή τιμή. Ποτέ μικρότερο από ό,τι θα πληρώσει, και γράφεται στο PR.

**Επισκέπτες (slice 6).** Token με hash, τηλέφωνο φανερό μόνο στον οδηγό που πάτησε να μιλήσει
(εγγραφή σε `guest_reveals`), ένα ανοιχτό αίτημα και όρια τη μέρα (χωρίς SMS, τετραψήφιος κωδικός), janitor σβήνει την
επόμενη μέρα εκτός αν υπάρχει αναφορά.

**Migrations** (μόνο προσθήκες, κάθε slice τη δική του, με down): 00049 φύλο/`ride_allowed` ·
00050 αναζήτηση/κατοικίδιο · 00051 χώρος ανά είδος (`luggage_fits`) · 00052 προτάσεις σημείου · από το 00053 και μετά
κρεμμύδι, ειδοποιήσεις, χρήματα, ταξίδι, επισκέπτες, ραντάρ, με τη σειρά που θα γραφτούν.
Οι νέες στήλες έχουν default ή `NULL`, άρα χωρίς backfill και χωρίς μακριά κλειδώματα.

## Οθόνες

Flutter: αρχεία κάτω από `app_flutter/lib/ui/`. «νέο» = δεν υπάρχει. Tests: `test/ui/` (T),
`integration_test/` (E), Go `internal/` (G).

| Οθόνη | Flutter | API | Migration | Test | Κατάσταση |
|---|---|---|---|---|---|
| welcome | auth_screens | — | — | T,E | done: `test/ui/auth_flow_test.dart` |
| phone | auth_screens | υπάρχει (OTP) | — | T,E | done: `test/ui/auth_flow_test.dart` |
| code | auth_screens | υπάρχει | — | T,E | done: `test/ui/auth_flow_test.dart` |
| about | auth_screens | signup: gender, birth date, invite | gender non_binary, birth_date | T,E,G | done: `test/ui/auth_flow_test.dart` |
| tour | νέο tour_screen | — (άδειες στο κινητό) | — | T,E | done: `test/ui/tour_guide_test.dart` |
| home | home_screen | νέο `GET /v1/places/popular` (μήνας, ≥3 άτομα) | — | T,E,G | done: home_test (signs, count), Go popular_places_test |
| home-trip | home_screen | υπάρχει `/home`, `/trips/upcoming` | — | T,E | done: home_test, contract_gaps_test |
| news | νέο news_screen | νέο `GET /v1/me/news` | από υπάρχοντα asks/notices | T,G | done: `me_screens_test.dart`, `internal/api/me_screens_test.go` |
| search | search_screen | requests: `latest_arrival`, reach, budget, pet | ride_requests στήλες | T,E,G | done: auth_search_test, journey_fields_test, e2e passenger_request_match, Go search_options_test |
| items | journey_fields | luggage + pet + αμαξίδιο | ride_requests.pet, wheelchair | T,G | done: items_pet_test, Go search_options_test |
| pet | νέο pet_screen | `GET/PUT /v1/me/pet` | pets | T,G | done: items_pet_test, Go search_options_test |
| options | request_screen | supply/alternatives: ETA, περπάτημα, ποσό, χωράει | — | T,E | done: auth_search_test, e2e request_no_driver_retry, Go search_options_test |
| waiting | request_screen | υπάρχει `/requests/{id}` (ποιοι ρωτήθηκαν) | — | T,E | done: passenger_flow_test, request_status_test, e2e request_no_driver_retry (χωρίς πρόταση ΚΤΕΛ, issue #15) |
| seat | νέο seat_screen | υπάρχει | — | T,E | done: passenger_flow_test, e2e passenger_request_match (το «πες το σε κάποιον» με το contact, slice 7· «το ποσό πέφτει»: done) |
| offer | publish_screen | routes: reach, pricing | route_templates στήλες | T,E,G | done: offer_trunk_offers_test, screens_test, journey_fields_test, e2e driver_vehicle_publish (ακτίνα: slice 7) |
| trunk | νέο trunk_screen | routes/vehicle: χώρος, «σήμερα κουβαλάω» | vehicles.luggage layout | T,G | done: offer_trunk_offers_test, e2e driver_vehicle_publish, Go luggage_split_test, asks TestASplitBootCountsEachSize (χωρίς «?» ως το guide, slice 7· «σήμερα κουβαλάω» ανά ημέρα: με το car, slice 5) |
| request | ask_screen | asks: party facts, `ride_allowed` | — | T,E | done: screens_test, driver_flow_test |
| deal | ask_screen | νέο proposals (σημείο) | ask_proposals | T,E,G | done: deal_test, Go proposal_test |
| drive | νέο drive_screen | υπάρχει drives, asks/pending | — | T,E | done: drive_screen_test (φωνή στο slice 8) |
| offers | my_routes_screen | υπάρχει, + link opens, pause | — | T,E | done: offer_trunk_offers_test, parity_test, deep_links_and_edit_test, Go TestMyRoutesSaysTheNextDeparture |
| car | driver_setup_screen | υπάρχει vehicles, color, AC, confirmations | vehicles στήλες | T,G | done: `test/ui/trip_slice_test.dart`, Go `trip_day_test` |
| car-add | νέο car_add_screen | νέο `GET /v1/vehicles/plate/{plate}` (opencar, cache, 1 req/s) | plate_lookups | T,G | done: `test/ui/trip_slice_test.dart`, Go `trip_day_test` |
| price | νέο price_screen | routes: `pricing_mode` + `own_price_eur` ≤ προτεινόμενη | route_templates | T,G | done: money_test.dart, e2e driver_vehicle_publish, Go money_test |
| budget | νέο budget_screen | requests: `max_price_eur`, `free_only` | ride_requests | T,G | done: money_test.dart, e2e passenger_request_match, Go money_test |
| onion | circle/onion_screen | `GET/PUT /v1/me/privacy`, `visibility` σε options/requests/routes | 00054, 00055 | T,E,G | done: circle_test (Flutter), e2e circle_test, Go privacy_test |
| widen | options_screen | `/v1/options` → `wider {layer, verified_only}` | — | T,E,G | done: circle_test, e2e circle_test, Go privacy_test (ΚΤΕΛ λείπει, issue #15· φωνή slice 8) |
| notify | circle/notify_screen | `GET/POST /v1/{routes,requests}/{id}/announce` | announcements (1 ανά άτομο/ταξίδι) | T,E,G | done: circle_test, e2e driver_vehicle_publish, Go privacy_test (φωνή slice 8) |
| prefs | circle/prefs_screen | `GET/PUT /v1/me/travel-prefs`, `ally` στο privacy | travel_prefs | T,E,G | done: circle_test, e2e circle_test, Go privacy_test (φωνή slice 8) |
| groups | circle/groups_screen | groups + mute, `/j/{code}` | group_members.muted | T,E,G | done: circle_test, e2e circle_test, Go TestAGroupLinkShowsTheCodeAndOpensTheApp (το «Εναλλάξ με…» του δείγματος δεν έχει λειτουργία στο IDEAS· «?» ως το guide, slice 7) |
| trip | trip_screen | υπάρχει live | — | T,E | done: `test/ui/trip_slice_test.dart`, Go `trip_day_test` |
| point | meeting_point_screen | υπάρχει + φωτογραφία σημείου | meeting_point photo | T,G | done: `test/ui/trip_slice_test.dart`, Go `trip_day_test` |
| board | νέο board_screen | code phrase, plate confirm | booking_codes, plate_confirmations | T,E,G | done: `test/ui/trip_slice_test.dart`, Go `trip_day_test` |
| chat | trip_chat | υπάρχει + quick replies, expiry | — | T,E | done: `test/ui/trip_slice_test.dart`, Go `trip_day_test` |
| safety | νέο safety_screen | `POST /v1/bookings/{id}/stop-request`, report, block υπάρχουν | — | T,G | done: `test/ui/trip_slice_test.dart`, Go `trip_day_test` |
| net | home_screen/request_screen | υπάρχει alternatives μετά από ακύρωση | — | T,E,G | done: `test/ui/trip_slice_test.dart`, Go `trip_day_test` |
| fetch | νέο fetch_screen | share passenger position, `come-to-you` | booking columns | T,G | done: `test/ui/trip_slice_test.dart`, Go `trip_day_test` |
| wallet | νέο wallet_screen | `POST /v1/bookings/{id}/trust-mark` | trust_marks | T,G | done: `test/ui/trip_slice_test.dart`, Go `trip_day_test` |
| trust | νέο trust_screen | `GET /v1/me/trust` | trust_marks | T,G | done: `test/ui/trip_slice_test.dart`, Go `trip_day_test` |
| after | νέο after_screen | τελικό μερίδιο, πληρωμή (μόνο εμφάνιση), αγαπημένοι, ratings με καθυστέρηση | final_price_eur, payment handles | T,E,G | done: money_test.dart, parity_test, e2e history_complete_rate_again, Go money_test («Ξανά την επόμενη φορά»: ο server διαλέγει την επόμενη διαδρομή· η οθόνη «Πώς με πληρώνουν» δεν ήταν στο πρωτότυπο) |
| trips | journeys_screen | υπάρχει | — | T,E | done: `test/ui/journey_history_test.dart`, `integration_test/` |
| radar | νέο radar_screen | `GET/POST/DELETE /v1/me/watches` | ride_watches, watch_hits | T,G | done: `me_screens_test.dart`, `internal/api/me_screens_test.go` |
| shared | shared_route_screen | υπάρχει | — | T,E | done: `test/ui/journey_history_test.dart`, `integration_test/` |
| me | profile_screen | υπάρχει + σύνοψη ρυθμίσεων | — | T | partial: `me_screens_test.dart` (χωρίς θέμα, φωνή, εμπιστοσύνη) |
| rules | νέο rules_screen | `GET/PUT /v1/me/rules`, αξιολόγηση σε νέο ask | answer_rules | T,G | done: `me_screens_test.dart`, `internal/api/me_screens_test.go` |
| music | νέο music_screen | `PUT /v1/me/music` (κείμενο/είδη) | users.music | T,G | done: `me_screens_test.dart`, `internal/api/me_screens_test.go` |
| channels | νέο channels_screen | υπάρχει social + επιλογή ορατότητας | users στήλες | T,G | done: `me_screens_test.dart`, `internal/api/me_screens_test.go` |
| contact | νέο contact_screen | `GET/PUT /v1/me/safety-contact`, SMS από το κινητό | safety_contacts | T,G | done: `me_screens_test.dart`, `internal/api/me_screens_test.go` |
| voice | νέο voice_sheet | — (αναγνώριση στη συσκευή) | — | T | todo |
| support | νέο support_screen | `GET /v1/support` (κόστη από config) | — | T,G | done: `me_screens_test.dart`, `internal/api/me_screens_test.go` |
| guide | νέο guide_screen | — | — | T | partial: `test/ui/tour_guide_test.dart`, 4 κεφάλαια |
| chapter | νέο guide_screen | — (μικρές αληθινές οθόνες) | — | T | partial: `test/ui/tour_guide_test.dart`, 4 κεφάλαια |
| qr | operator CLI (`cmd/guest-stop`) | `GET /s/{stop}` | guest_stops | G | done: Go guest_test (poster) |
| guest | server web page | `GET /s/{stop}` λίστα | — | G | done: Go guest_test (χωρίς ΚΤΕΛ, issue #15) |
| guest-ask | server web page | `GET/POST /s/{stop}/ask` | guest_requests | G | done: Go guest_test |
| guest-wait | server web page | `GET /g/{token}` | guest_requests | G | done: Go guest_test |
| guest-req | guest/guest_req_screen | `GET /v1/guest/requests`, `POST …/{id}/reveal, /accept, /decline` | guest_reveals | T,E,G | done: guest_req_test, e2e driver_accept_decline_refusals, Go guest_test |
| none | search/request | υπάρχει | — | T,E | done: `test/ui/bad_states_test.dart` |
| lost | request_screen | επανάληψη με ίδιο attempt id | — | T,E | done: `test/ui/bad_states_test.dart` |
| gone | request_screen | 409 `no_seats` + επόμενη διαδρομή | — | T,E | done: `test/ui/bad_states_test.dart` |
| offline | trip_screen | cache στη συσκευή, σβήνει με τη λήξη | — | T,E | done: `test/ui/trip_slice_test.dart`, Go `trip_day_test` |

## Εκτός σκοπού

`ΜΕΤΑ`/`ΟΧΙ` στο IDEAS: παιχνίδια, βοηθός ταξιδιού, διαδρομή-έκπληξη, επαφές κινητού, σάρωση
του Share the Ride, αναμνηστική φωτογραφία, υποστηρικτής με ξεκλείδωμα.

Θέλουν λογαριασμούς ή έγκριση του Άγγελου (χτίζουμε ως εκεί με fake): πραγματικός πάροχος SMS,
Firebase (push), Google/Apple login, πραγματικές δωρεές/πληρωμές και αγορές store, δημοσίευση στα
stores, έγκριση νομικού κειμένου (επισκέπτες, ανήλικοι, φίλτρο φύλου, λογαριασμός στο τέλος),
άδεια χώρου για τα QR, δοκιμή ελληνικής αναγνώρισης φωνής σε αληθινά κινητά μέσα σε αμάξι.

## Ανοιχτά ευρήματα

Κριτική σχεδίου (Astra): όλα καλύφθηκαν παραπάνω. Απορρίφθηκαν: «ΚΤΕΛ στον επισκέπτη» (το brief λέει: χωρίς
δεδομένα, δεν εμφανίζεται) και «κάθε οθόνη blocked ώσπου να έχει route» (η κατάσταση `todo` το λέει ήδη).
Expo και `non_binary`: η παλιά εφαρμογή δεν το δείχνει ως επιλεγμένο, χωρίς σφάλμα.

- Αλλαγή φύλου ταυτόχρονα με αποδοχή: ο έλεγχος `gender_conflicts_with_booking` δεν είναι στην ίδια συναλλαγή (nit, follow-up).
- Πινακίδα στην αρχική: θέλει διαδρομές από 3 διαφορετικούς οδηγούς. Στην αρχή του pilot μπορεί να
  μη φαίνεται καμία. Ο Άγγελος μπορεί να κατεβάσει το όριο.

## Lanes σε εξέλιξη

Τελείωσαν και έγιναν merge: A (slice 6), B (είσοδος, server), C και D (slice 7).

| Lane | clientRequestId | Δουλειά |
|---|---|---|
| E | `carpool-lane-e-sonnet-1` | slice 5 server, `trip-contract.md` |
| H | `carpool-lane-h-sonnet-1` | `welcome`, `phone`, `code`, `about` |
| review | `carpool-helium-guest-1`, `carpool-helium-signin-1` | Gemini Helium στα diffs 6 και εισόδου |

Μετά: slice 5 Flutter, τα κενά του επισκέπτη (push στον οδηγό, ο δεκτός επισκέπτης στο ταξίδι, ειδοποίηση ακύρωσης), 8, 9, 10.

Review επισκέπτη (Helium, 25/12): **διαφωνία** στο «υπόγραψε το cookie `gd`»: όποιος σβήνει το cookie παίρνει νέο, υπογεγραμμένο ή όχι. Το όριο το κρατούν IP, αριθμός και στάση. Follow-ups (nits): `Accept` λέει `no_seats` όταν η διαδρομή έπαψε να δέχεται επισκέπτες· νέα υποβολή της ίδιας φόρμας μετά από ακύρωση δίνει 500.
Review εισόδου (Helium, 25/12): APPROVE. Nit: `Link` δίνει το ίδιο conflict και για ανενεργό λογαριασμό.
Review ταξιδιού και ασφάλειας (Helium, 26/12): διορθώθηκαν 2 (το push ερώτησης περιμένει 5″ όταν ο οδηγός έχει κανόνες· «έρχομαι σε σένα» ξαναελέγχει ακύρωση μέσα στη συναλλαγή). **Διαφωνία** στο `Dismiss` του radar: γράφει μόνο στη δική σου αναζήτηση, και το 204/404 απαιτεί να ξέρεις ήδη τυχαίο UUID. Follow-ups (nits): `Channels{}` χωρίς εγγραφή λέει «ανοιχτό»· index στο `plate_lookups.fetched_at`.
Για τον Άγγελο (26/12): η οθόνη ταξιδιού στέλνει τη θέση του επιβάτη κοντά στο σημείο, μόνο αν έχει ήδη δώσει άδεια τοποθεσίας, με γραμμή «Ο οδηγός βλέπει πόσο απέχεις από το σημείο.». Αν δεν το θέλεις αυτόματο, θέλει κουμπί. Ακόμα λείπουν: αλλαγή κλιματισμού σε υπάρχον αμάξι (δεν έχει API).
