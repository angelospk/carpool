# Συμβόλαιο εισόδου Google και Apple

Για τις οθόνες welcome, phone, code, about. Ο client στο Flutter είναι έτοιμος:
`lib/data/signin.dart` (`SignInClient`) και οι μέθοδοι στο `lib/data/api.dart`.

Το API δεν χρησιμοποιεί email. Ο client παίρνει identity token από το SDK και
το στέλνει στον server, που το επαληθεύει πίσω από το `IdentityTokenVerifier`.
Με το mock (ανάπτυξη) το token είναι `mock:<subject>`, π.χ. `mock:maria`.
Αν ο server δεν έχει verifier, οι διαδρομές εισόδου απαντούν `404`.

Όλα τα σφάλματα: `{"error":{"code":"...","message":"..."}}`.

## Είσοδος (welcome)

`POST /v1/auth/identity/google` ή `.../apple`, χωρίς session.

```json
{"identity_token":"mock:maria"}
```

Υπάρχων λογαριασμός, `200`:

```json
{"access_token":"...","refresh_token":"...","expires_at":"2026-12-25T12:15:00Z"}
```

Νέος, `200`, χωρίς session. Το ticket ισχύει λίγα λεπτά. Το `display_name`
μπορεί να είναι `""`.

```json
{"signup_token":"...","expires_at":"2026-12-25T12:10:00Z","display_name":""}
```

Σφάλματα: `400 invalid_request`, `400 invalid_provider`, `401 invalid_identity`,
`403 account_suspended`.

## Ολοκλήρωση εγγραφής (about)

`POST /v1/auth/identity/signup/complete`

```json
{"signup_token":"...","name":"Μαρία","home_place_id":"...","date_of_birth":"1990-01-31","invite_code":"ABCD2345"}
```

Το `invite_code` χρειάζεται μόνο με `INVITE_ONLY=true`. Απάντηση `200`: session.

Σφάλματα: `400 invalid_request` / `invalid_name` / `invalid_birth_date` /
`unknown_place`, `401 invalid_token` (ληγμένο ή χρησιμοποιημένο ticket),
`403 underage` / `invite_required` / `invite_invalid`, `409 identity_in_use`.
Μετά από `invite_*` το ίδιο ticket ξαναχρησιμοποιείται.

## Παλιοί λογαριασμοί (phone, code)

Οι `/v1/auth/otp/request`, `/otp/verify`, `/signup/complete` μένουν ίδιες.
Με `OTP_SIGNUP=false` (και όχι `DEV_MODE`) το `verify` άγνωστου αριθμού και το
`signup/complete` απαντούν `403 signup_closed`. Προεπιλογή: `true`.

## Σύνδεση Google/Apple σε υπάρχοντα λογαριασμό

`POST /v1/me/identities/google` ή `apple`, με session, body όπως στην είσοδο.
`204`. Άκυρο token: `403 invalid_identity` (όχι `401`, που ο client το διαβάζει
ως λήξη του session). Ξανά η ίδια ταυτότητα: `204`. Ταυτότητα άλλου λογαριασμού, ή δεύτερη
του ίδιου παρόχου: `409 identity_in_use`.

## Προαιρετικός αριθμός επαφής

`PUT /v1/me/contact-phone` με `{"phone":"+306900000000"}`, ή `{"phone":null}`
για αφαίρεση. `204`, ή `400 invalid_phone` (E.164). Το `GET /v1/me` δίνει
`contact_phone` (ή `null`). Για λογαριασμό Google/Apple το `phone` είναι `""`.

Στον άλλο συμμετέχοντα φαίνεται μόνο στο `phone` της διαδρομής, με
`confirmed` κράτηση και μέσα στο παράθυρο κλήσης. Προηγείται του αριθμού
εισόδου. Χωρίς κανέναν αριθμό, το κλειδί `phone` λείπει. Δεν υπάρχει endpoint
συμφωνίας ή αναζήτησης επαφής.

## Λογαριασμός χωρίς αριθμό εισόδου

- `POST /v1/me/delete-code` → `409 identity_required`. Διαγραφή με
  `DELETE /v1/me` και `{"provider":"google","identity_token":"..."}` (νέο token
  συνδεδεμένης ταυτότητας). `204`, ή `403 invalid_identity`.
  `Api.deleteAccountWithIdentity`.
- `POST /v1/me/phone/request` → `409 no_login_phone`.
