# Flutter ↔ Expo: ισοδυναμία ροών (2026-12-09)

Τοπικός κλάδος `t3/flutter-parity-integration`, μέσα στο απομονωμένο worktree.
Βάση: `master` efbe1a8 + merge του `feat/flutter-app` baa0926 (PR #13, κοινή
βάση a3fb9e9). Το merge έγινε χωρίς συγκρούσεις. Το Expo (`app/`) και το Go
backend δεν άλλαξαν σε αυτό τον γύρο. Η μόνη αλλαγή κάτω από `app/` είναι
μία γραμμή σε test, και ήρθε από το #13.

Αναφορά: η συμπεριφορά του Expo. «Απόδειξη» σημαίνει Flutter test που τρέχει
στο `flutter test`. «Ανεπιβεβαίωτο» σημαίνει ότι δεν υπάρχει test ή εκτέλεση
σε συσκευή.

## Cutover (slice 10): τι έγινε με κάθε Expo-only

Ελέγχθηκε στον κώδικα του Flutter. Οι πίνακες πιο κάτω είναι της 09/12 και
μένουν ως ιστορικό.

| Expo | Απόφαση | Πού / γιατί |
|---|---|---|
| Deep links `carpool://r/`, `/r/`, `/app/r/`, `/j/` και οθόνη κοινής διαδρομής | ported | `platform/deep_links.dart`, `shared_route_screen.dart`, `AndroidManifest.xml` |
| Ομάδες (`profile/groups.tsx`): δημιουργία, συμμετοχή, αποχώρηση | ported | `ui/circle/groups_screen.dart` |
| Ομάδες: στατιστικά, export CSV, νέος κωδικός | dropped on purpose | εργαλεία διαχειριστή, καμία ομάδα-πελάτης ακόμη. Το API μένει |
| Οχήματα (`profile/vehicles.tsx`): λίστα, προσθήκη | ported | `ui/trip/car_screen.dart`, `car_add_screen.dart` |
| Οχήματα: απόσυρση, αλλαγή προεπιλογής | dropped on purpose | σπάνιο, θέλει νέα UI. Για τον ιδιοκτήτη |
| Οι διαδρομές μου, μπλοκ, διαγραφή λογαριασμού | ported | `my_routes_screen.dart`, `blocked_screen.dart`, `delete_account_screen.dart` |
| Θέση του επιβάτη προς τον οδηγό | ported | `trip_screen.dart _sharePosition`, κοντά στην ώρα |
| Αλλαγή αριθμού σύνδεσης (`profile/phone.tsx`) | dropped on purpose | η είσοδος πάει σε Google/Apple, το τηλέφωνο είναι πια στοιχείο επαφής. Για τον ιδιοκτήτη |
| Ανέβασμα/σβήσιμο φωτογραφίας προφίλ | dropped on purpose | θέλει νέα εξάρτηση και άδειες. Για τον ιδιοκτήτη |
| `driving.tsx`, ανίχνευση οδήγησης (Shortcuts/CarPlay, `drive-detect`) | dropped on purpose | νέα native δουλειά |
| Σχέδιο Σαββατοκύριακου, εβδομαδιαία επανάληψη (arrangements) | dropped on purpose | εκτός σχεδίου v2. Όσα υπάρχουν στον server τρέχουν χωρίς οθόνη να σταματήσουν |
| Οδηγός προσφέρει θέση σε αναμένοντα (waiting/offers), ζήτηση, χάρτης live | dropped on purpose | το v2 έχει ραντάρ. Προσφορά από παλιά εφαρμογή δεν φαίνεται στη νέα |
| Αίτημα για πολλές μέρες, εναλλακτικές `/alternatives` | dropped on purpose | το v2 έχει δικές του οθόνες «δεν βρέθηκε» |
| Κουμπιά «Πάρ' τον / Όχι» στην ειδοποίηση | dropped on purpose | το πάτημα ανοίγει την πρόταση. Για τον ιδιοκτήτη |
| Σημείωση «ως το λιμάνι», αγγλικά | dropped on purpose | το v2 είναι ελληνικό· τη σημείωση ας την κρίνει ο ιδιοκτήτης |
| Web app `/app` (και για iPhone) | dropped on purpose | βλ. `docs/CUTOVER.md` |

## Πίνακας ισοδυναμίας

| Ροή | Expo | Flutter | Απόδειξη (Flutter test) | Κατάσταση |
|---|---|---|---|---|
| Είσοδος: τηλέφωνο → OTP → λογαριασμός | `(auth)/phone,otp,profile-setup.tsx` | `ui/auth_screens.dart` | `test/ui/auth_search_test.dart` | ✅ (βλ. ενότητα «Είσοδος και αναζήτηση») |
| Εγγραφή με κωδικό πρόσκλησης (`invite_required`, `invite_invalid`) | `profile-setup.tsx:51-75` | `auth_screens.dart`, `messages.dart:32-35` | `auth_search_test.dart` | ✅ |
| Επαναφορά session στην εκκίνηση | `session.ts:56-87` (ελέγχει με `/me`) | `main.dart _restoreSession` (μόνο τα tokens) | — | ⚠️ διαφορά: νεκρό token → το πρώτο 401 στέλνει στο τηλέφωνο. Ίδιο τελικό αποτέλεσμα. Μη αναγνώσιμα κλειδιά → αποσύνδεση αντί για spinner (νέο) |
| Refresh: 401/403 τερματίζει | `client.ts:135-143` | `api.dart _refreshTokens` | `api_test.dart` «a refused refresh ends the session» | ✅ |
| Refresh: 429/5xx/δίκτυο κρατά το session | `client.ts:151-154,255-259` | `api.dart` | `session_test.dart` group «a refresh the server could not answer» (6 tests) | ✅ διορθώθηκε (πριν: «Η σύνδεση έληξε») |
| Ίδιο `attempt_id` σε επανάληψη | `client.ts:115-118` | `api.dart` | `api_test.dart` «…retried with the same attempt id», `session_test.dart` «an unreadable answer…» | ✅ (Expo το κρατά και στον δίσκο, Flutter μόνο στη μνήμη) |
| Sign-out: τοπικά πρώτα, μετά `POST /v1/auth/logout` | `session.ts:100-110` | `api.dart signOut` | `session_test.dart` group «sign-out» (4 tests) | ✅ διορθώθηκε (πριν: καμία κλήση στον server) |
| Απομόνωση δεδομένων μετά το sign-out | `tokens.ts` listeners καθαρίζουν cache, εικόνες, drive | pop όλων των οθονών, `DriveTracker.stop`, session epoch | `session_test.dart` «a 401 for the account signed out…», `drive_tracker_test.dart` «after a sign-out…», «a fix that arrives after a sign-out…» | ✅ ενισχύθηκε (βλ. Βελτιώσεις) |
| Δημοσίευση και επιλογή διαδρομής (via) | `(tabs)/publish.tsx` (χωρίς επιλογή δρόμου) | `publish_screen.dart` + `POST /v1/routes/preview` | `screens_test.dart` «publishing shows the roads and sends the one picked»; Go `route_preview_test.go` | ✅ υπερσύνολο του Expo |
| Αναζήτηση → αίτημα | `(tabs)/search.tsx` | `search_screen.dart` | `auth_search_test.dart` | ✅ για ένα ταξίδι μιας μέρας. ⚠️ λείπουν αποσκευές, πολλές μέρες (`alternative_of`), εναλλακτικές για «stranded» αίτημα |
| Αίτημα: κατάσταση, ακύρωση, ταίριασμα | `request/[id].tsx` | `request_screen.dart` | `parity_round3_test.dart` group «a request that left the open list» | ✅ διορθώθηκε (πριν: ταίριαζε άλλη μέρα στον ίδιο δρόμο) |
| Αποδοχή από οδηγό → ανοίγει το trip | `ask/[id].tsx:98-108` | `ask_screen.dart onAccepted`, `main.dart _openAsk` | `parity_round3_test.dart` «a yes opens the trip it made» | ✅ νέο. Η αντικατάσταση route στο `main.dart`: μόνο analyzer |
| Άρνηση από server (`no_seats`, `party_cap`, `itinerary_changed`, `no_luggage_room`, `ask_expired`, `ask_closed`, `trip_departed`, `not_yours`, `not_found`) | `ask/[id].tsx:63-95` | `ask_screen.dart _closing` | `parity_round3_test.dart` (9 + 4 tests) | ✅ νέο |
| «Ξανά» σε παλιά κράτηση (`POST /v1/bookings/{id}/again`) | `PastTrips.tsx` | `home_screen.dart _again` | `parity_round3_test.dart` group ««Ξανά» on a past ride» (6 tests) | ✅ νέο. Οι ετικέτες (6feb4f8) τις βάζει ο server |
| Σημείο συνάντησης και ETA | `LiveCard.tsx:263-281` | `trip_screen.dart:553-643` | `screens_test.dart` «the passenger sees the car coming, the walk, and can share and confirm» | ✅. ⚠️ χωρίς σήμανση παλιού fix και χωρίς κατάσταση «έληξε» |
| Live θέση οδηγού και λήξη (404/409) | `tracking.ts:56,134-175` | `drive_tracker.dart` | `drive_tracker_test.dart` «the server closing the drive stops it», «a late refusal…» | ✅ |
| Επανεκκίνηση μετά από kill | `tracking.ts` (background task με αποθηκευμένο trip) | `DriveMemory` + `DriveTracker.resume` στο `_restoreSession` | `drive_tracker_test.dart` group «after a relaunch» (7 tests) | ✅ νέο. ⚠️ Το Flutter συνεχίζει στο επόμενο άνοιγμα της εφαρμογής, όχι χωρίς αυτό |
| Ολοκλήρωση («Τέλος») | `OnTheRoadCard.tsx:48` | `trip_screen.dart` + `DriveTracker.stop` | `screens_test.dart` «a driver mid-drive keeps sharing after a restart, and Τέλος stops it», `drive_tracker_test.dart` ««Τέλος» forgets the drive…» | ✅ |
| Share link ταξιδιού (`/t/<token>`) | — (το Expo δεν το έχει) | `trip_screen.dart shareTrip` | `screens_test.dart` (ελέγχει το κείμενο `/t/tok`); Go `trip_share_test.go` | ✅ νέο στο Flutter |
| Share link διαδρομής (`carpool://r/<token>`, `/app/r/<token>`) | `app/r/[token].tsx` | — | — | ❌ κενό: το Flutter δεν ανοίγει deep links (ούτε intent filter ούτε `app_links`). Η web σελίδα `/r/<token>` του Go δουλεύει και δείχνει τον κωδικό πρόσκλησης |
| Συμβατότητα `via` | το Expo δεν στέλνει `via` | στέλνει `[lon,lat]` | Go `TestPublishingThroughAViaRoutesThroughIt`, `TestAViaOutsideTheCountryIsRefused`; όλο το `go test ./...` περνά με βάση | ✅ το `via` είναι προαιρετικό, το Expo δεν επηρεάζεται |
| Push: εγγραφή token, άνοιγμα από tap (ask/trip/home) | `usePushRegistration.ts`, `destination.ts` | `platform/push.dart`, `main.dart _openRoute` | — | ⚠️ ανεπιβεβαίωτο: θέλει Firebase και συσκευή. Λείπουν τα κουμπιά Take/Skip στην ειδοποίηση |
| Confirm dialogs | `confirm.tsx` (οι αλλαγές b62939f..efbe1a8 αφορούν μόνο web) | `showDialog` | `parity_test.dart` (αποχώρηση, ακύρωση, διαγραφή) | ✅ δεν αφορά το Flutter (δεν έχει web target) |
| Διαγραφή λογαριασμού, μπλοκ, αναφορά, chat, βαθμολογία | `profile/*`, `trip/[id].tsx` | αντίστοιχες οθόνες | `parity_test.dart`, `parity_round2_test.dart` | ✅ (από το #13) |

### Οθόνες του Expo εκτός των ελεγμένων ροών (δεν υπάρχουν στο Flutter)

`driving.tsx` (Shortcuts/CarPlay), `weekend/new.tsx` (σχέδιο Σαββατοκύριακου),
`profile/groups.tsx`, `profile/vehicles.tsx` (πολλά αυτοκίνητα),
`profile/phone.tsx` (αλλαγή αριθμού), `r/[token].tsx`. Το cutover χρειάζεται
απόφαση για κάθε μία: μεταφορά ή συνειδητή αφαίρεση.

## Βελτιώσεις πέρα από την ισοδυναμία

- **Session epoch** (`api.dart`): απάντηση σε αίτημα παλιού session δεν κάνει
  refresh, δεν ξαναστέλνεται με τα tokens του νέου λογαριασμού και δεν τον
  αποσυνδέει. Το Expo έχει παρόμοιο epoch guard μόνο στο refresh.
- **Sign-out χωρίς αναμονή** σε refresh που δεν απαντά.
- **Drive δεμένο στο session**: fix μετά από sign-out σταματά το drive και δεν
  στέλνεται.
- **Resume με έλεγχο ιδιοκτησίας**: συνεχίζει μόνο αν ο τρέχων λογαριασμός είναι
  ο οδηγός και το drive τρέχει. Αν ο server δεν απαντά, κρατά το checkpoint.
- **Σειριακή μνήμη drive** και έλεγχος generation: stop κατά το παράθυρο
  άδειας ή κατά την εγγραφή δεν αφήνει GPS ανοιχτό.

## Εντολές και αποτελέσματα (fresh, στο τελικό commit)

```
cd app_flutter && flutter analyze          → No issues found
cd app_flutter && flutter test             → 143/143 passed (78 πριν από αυτό τον γύρο)
go vet ./...                               → ok
CARPOOL_TEST_DSN=postgres://…@127.0.0.1:55433/carpool go test -count=1 ./...
                                           → 29 πακέτα ok, 0 FAIL; 14 skips στο
                                             internal/api θέλουν OSRM_URL (extract
                                             εκτός server, δεν υπάρχει τοπικά)
cd app && npx tsc --noEmit                 → ok
cd app && npx jest --maxWorkers=2          → 833/833
cd app && npx jest (όλοι οι πυρήνες)       → 833/833 (σε 2 από 3 τρεξίματα, βλ. κάτω)
```

Το Postgres ήταν προσωρινό container (`postgis/postgis:16-3.4`, tmpfs, port
55433 μόνο στο loopback). Χωρίς `CARPOOL_TEST_DSN` τα 354 integration tests του
`internal/api` κάνουν skip.

Expo: το `app/__tests__/trip.test.tsx` «the tracking warning survives the card
being swapped for the on-the-road one» αποτυγχάνει μόνο με όλους τους πυρήνες
(το `waitFor` έχει όριο 1 s). Περνά μόνο του (49/49) και με `--maxWorkers=2`,
όπως στο CI. Υπάρχει ήδη στο master, και ο κλάδος δεν αλλάζει κώδικα του Expo.

## Reviews

- Codex (bridge `review`, 2 γύροι, το όριο): γύρος 1 REVISE με 12 ευρήματα.
  Όλα διορθώθηκαν. Ο γύρος 2 επιβεβαίωσε C2, I4, I6, I7 και I8 ως διορθωμένα
  και έβγαλε REVISE για τα υπόλοιπα. Μετά τον γύρο 2 διορθώθηκαν: έλεγχος
  session μετά την ανάγνωση του token στο `_send`, δέσιμο των uploads στο
  session, φραγή ειδοποιήσεων κατά το sign-out, test για μη αναγνώσιμη
  απάντηση refresh με ίδιο attempt id, fixture 404 για ληγμένο ask, μετάβαση
  `pushReplacement`. Απορρίφθηκαν με λόγο:
  - SecureStore interleave (refresh write και sign-out clear): το `read()`
    θέλει και τα δύο κλειδιά, άρα κάθε σειρά καταλήγει signed-out.
  - Retry του resume όσο είναι offline: το trip screen ξεκινά ξανά το drive
    όταν ο οδηγός το ανοίξει (`trip_screen.dart:116-122`).
  - Test με CarpoolApp για το route replace: το `CarpoolApp` δεν δέχεται
    dependencies. Μένει follow-up.
  Τρίτος γύρος δεν επιτρέπεται, οπότε οι διορθώσεις μετά τον γύρο 2 δεν
  έχουν δεύτερη ματιά από το Codex.
- CodeRabbit (`--base-commit efbe1a8`): 15 major, τα περισσότερα σε κώδικα του
  #13. Διορθώθηκαν: ταίριασμα αιτήματος (`request_screen.dart`) και token read
  στην εκκίνηση. Τα υπόλοιπα μένουν ως follow-ups (λίστα στο τέλος).

## Συγκεκριμένα κενά (ανοιχτά)

1. Deep links `carpool://r/<token>` και `/app/r/<token>` και οθόνη κοινής
   διαδρομής. Δεν μπλοκάρει τον πιλότο: ο κωδικός πρόσκλησης φαίνεται στη web
   σελίδα.
2. Αναζήτηση: αποσκευές, πολλές μέρες, εναλλακτικές για αίτημα χωρίς οδηγό,
   `DELETE /v1/requests/{id}?days=all`.
3. Επιβάτης «μοιράσου τη θέση μου». Κουμπιά Take/Skip στην ειδοποίηση.
4. Το drive συνεχίζει μετά από kill μόνο όταν ανοίξει ξανά η εφαρμογή. Το Expo
   συνεχίζει μόνο του.
5. Push token μένει στον λογαριασμό μετά το sign-out, **και στις δύο
   εφαρμογές**. Το Go `handleLogout` κάνει μόνο `Sessions.Revoke`. Σε κοινό
   κινητό, ειδοποιήσεις του Α φτάνουν μετά το sign-out. Θέλει αλλαγή στο Go
   (π.χ. `DELETE /v1/me/push-token`) και στις δύο εφαρμογές. Δεν μπλοκάρει
   πιλότο με δύο ξεχωριστά κινητά.
6. CodeRabbit follow-ups στον κώδικα του #13: παλιά αποτελέσματα αναζήτησης
   τόπου (`place_search.dart:67`, `publish_screen.dart:583`), εναλλακτική
   διαδρομή με δύο παρακάμψεις και ένα `via` (`publish_screen.dart:179`,
   `route_preview_handlers.go:66`), επεξεργασία διαδρομής με νέο `via`
   (`route_handlers.go:480`, `store/routes.go:86`), `StopVia` σε όλους τους
   καλούντες (`asks/candidates.go:357`), επανενεργοποίηση share token μετά από
   ακύρωση και νέα κράτηση (`store/trip_shares.go:99`), APK χωρίς
   google-services (`flutter-apk.yml:55`), fallback διαγραφής λογαριασμού
   (`profile_screen.dart:132`), αποτυχία tracker στο `_startDrive` (μετά το
   νέο `DriveTracker` το `start` δεν πετά, άρα είναι κυρίως ήδη καλυμμένο).
7. Επαναφορά session χωρίς έλεγχο `/me` (βλ. πίνακα).

## Checklist πιλότου (δύο φυσικά κινητά)

Προϋποθέσεις (απόφαση του Άγγελου): πλατφόρμες (Android/Android ή
Android/iOS), δύο δοκιμαστικοί λογαριασμοί, εγκεκριμένο test backend. Η
πραγματική παράδοση push έχει χωριστή έγκριση.

1. Build: `flutter build apk --release --dart-define=API_URL=<test backend>`
   (+ `EAS_PROJECT_ID` μόνο αν εγκριθεί push). Το Flutter εγκαθίσταται ως
   `gr.carpool.app.flutter`, δίπλα στο Expo `gr.carpool.app`. **Χωρίς
   `API_URL` η build μιλά στον δημόσιο server** (`lib/config.dart`,
   default `https://carpool.haroldpoi.dev`), άρα το `--dart-define` είναι
   υποχρεωτικό για τον πιλότο.
2. Κινητό Α (οδηγός): είσοδος, δημοσίευση διαδρομής με δεύτερη επιλογή δρόμου.
3. Κινητό Β (επιβάτης): είσοδος/εγγραφή με κωδικό πρόσκλησης, αναζήτηση,
   αίτημα.
4. Α: ask → «Ναι» → ανοίγει το trip. Δοκιμή άρνησης: δεύτερο αίτημα σε
   γεμάτο αυτοκίνητο → «Δεν υπάρχουν ελεύθερες θέσεις», χωρίς κουμπιά.
5. Α: «Φεύγω». Β: βλέπει ETA και σημείο συνάντησης. Α: force-stop της
   εφαρμογής, άνοιγμα ξανά → η θέση συνεχίζει (Β το βλέπει).
6. Α: «Τέλος» → η θέση σταματά. Β: βαθμολογία. Β: «Ξανά» στην παλιά διαδρομή.
7. Δίκτυο: airplane mode στη μέση, επιστροφή → καμία αποσύνδεση.
8. Sign-out στο Α, είσοδος με τον λογαριασμό Β στο Α → κανένα δεδομένο του Α,
   καμία θέση του Α.
9. Share link ταξιδιού από τον Β → ανοίγει σε browser.

## Rollback

- Το Expo δεν άλλαξε και μένει εγκατεστημένο δίπλα στο Flutter (άλλο
  package id). Το backend είναι κοινό και συμβατό και με τα δύο: το `via` είναι
  προαιρετικό, και τα migrations 00046/00047 μόνο προσθέτουν.
- Δοκιμή επιστροφής πριν από το cutover: κράτηση από το Flutter → άνοιγμα
  στο Expo με τον ίδιο λογαριασμό → η κράτηση φαίνεται, ακύρωση από το Expo
  δουλεύει.
- Rollback κώδικα: ο κλάδος είναι τοπικός. Το `master` δεν άλλαξε.
- Cutover μόνο μετά τον πιλότο, την επαληθευμένη ισοδυναμία και τη δοκιμή
  επιστροφής.
