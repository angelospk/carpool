# Εξωτερικές υπηρεσίες

| Υπηρεσία | Σήμερα | Κώδικας (`TODO(real-service)`) | Τι δίνει ο ιδιοκτήτης | Κόστος |
|---|---|---|---|---|
| Google sign-in | `FakeIdentityVerifier` (mock) | `cmd/api/main.go`, `internal/auth/identity.go`, `app_flutter/lib/ui/auth/identity.dart` | Google Cloud project, OAuth client IDs (Android με SHA-1, iOS, web) | Δωρεάν |
| Apple sign-in | ίδιο mock | ίδιο | Apple Developer account, Bundle ID με «Sign in with Apple», Services ID, Team ID, Key ID, private key | Ετήσια συνδρομή |
| SMS (OTP) | HTTP gateway αν υπάρχει `SMS_URL`· αλλιώς μόνο με `DEV_MODE` τυπώνει στο log | `internal/auth/sms.go` | `SMS_URL`, `SMS_TOKEN`, `SMS_SENDER`, `SMS_TEMPLATE` | Ανά SMS |
| Push | Expo Push (πραγματικό)· mock μόνο στα tests | `internal/push/expo.go` | Expo project και Firebase credentials (`docs/PUSH.md`) | Δωρεάν με όρια |
| Αναζήτηση πινακίδας | mock (κάθε πινακίδα δίνει το ίδιο Toyota Yaris· `…0000` δεν υπάρχει) | `internal/plates/mock.go`, `cmd/api/main.go` | `OPENCAR_URL=https://opencar.data.gov.gr` | Δωρεάν, 1 αίτημα/δευτ. ανά IP |
| Routing (OSRM) | δικός μας server· mock μόνο στα tests | `internal/geo/osrm.go` | `OSRM_URL` και δεδομένα χάρτη | Ο server |

Η κατανάλωση δεν έρχεται από το μητρώο: βγαίνει από dataset μέσα στο binary.

## Αναζήτηση πινακίδας (opencar)

- `TODO(real-service)`: βάλε `OPENCAR_URL`. Ο client υπάρχει
  (`internal/plates/opencar.go`, API: <https://opencar.data.gov.gr/docs>).
- Χωρίς `OPENCAR_URL`, το mock ξεκινά μόνο όπου επιτρέπονται mocks
  (`ALLOW_MOCK_SERVICES=true`, ή `DEV_MODE=true` χωρίς `DEV_OTP_LOG_ONLY`).
  Αλλιώς το `GET /v1/vehicles/plate/{plate}` απαντά `503 lookup_unavailable`.
- 1 αίτημα/δευτ. από τον server, 10/λεπτό ανά άνθρωπο. Οι απαντήσεις μένουν
  24 ώρες στο `plate_lookups`, χωρίς VIN και χιλιόμετρα.
- Η υπηρεσία κόβει αναζητήσεις πινακίδων «στη σειρά» (429 → εμείς 503).
- Πριν την παραγωγή: έλεγξε τους όρους χρήσης του data.gov.gr για χρήση από
  server εφαρμογής.

## Mocks και παραγωγή

- Το mock ταυτότητας ξεκινά μόνο με `ALLOW_MOCK_SERVICES=true`, ή με
  `DEV_MODE=true` χωρίς `DEV_OTP_LOG_ONLY`. Αλλιώς οι διαδρομές Google/Apple
  δεν υπάρχουν (`404`) και η εκκίνηση γράφει warning. Το υπόλοιπο API ξεκινά.
- Δέχεται `mock:<οτιδήποτε>`: όποιος φτάνει τον server μπαίνει σε όποιον
  mock λογαριασμό θέλει. Όχι σε server με πραγματικούς χρήστες.
- Χωρίς `SMS_URL` και χωρίς `DEV_MODE` ο server δεν ξεκινά.
- `OTP_SIGNUP=false`: ο κωδικός SMS μπάζει μόνο παλιούς λογαριασμούς.
  Προεπιλογή `true`: χωρίς πραγματικό verifier είναι ο μόνος τρόπος εγγραφής.

## Πριν μπει ο πραγματικός verifier

Υλοποίηση του `auth.IdentityTokenVerifier`: υπογραφή με τα JWKS του παρόχου,
`iss`, `aud`, `exp`, και πρόσφατο `iat` ή nonce (το ίδιο token εγκρίνει και
διαγραφή λογαριασμού). Επιστρέφει μόνο `sub` και όνομα, ποτέ email· το SDK να
μη ζητά scope email. Στο Flutter λείπουν τα SDK adapters του `IdentityProvider` (`app_flutter/lib/ui/auth/identity.dart`). Ως τότε το mock υπάρχει μόνο σε debug/profile builds· σε release μόνο με `--dart-define=MOCK_IDENTITY=true`, αλλιώς τα κουμπιά Google/Apple δεν φαίνονται.

Οι λογαριασμοί που φτιάχτηκαν με το mock δεν ανοίγουν με πραγματικό token.

## Rollback

Το down των 00065–00068 κρατά όλους τους χρήστες. Όσοι δεν έχουν αριθμό
παίρνουν προσωρινό `+999…` (δεν στέλνεται SMS εκεί) και το ξαναχάνουν στο up.
Οι ταυτότητες Google/Apple και οι αριθμοί επαφής χάνονται.
