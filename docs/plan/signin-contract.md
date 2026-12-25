# Συμβόλαιο εισόδου Google και Apple

Το API δεν χρησιμοποιεί email. Ο client παίρνει ένα opaque identity token από το
SDK του Google ή του Apple και το στέλνει στον server. Ο server επαληθεύει το
κρυπτογραφημένο token μέσω `IdentityTokenVerifier`.

## Νέα είσοδος

`POST /v1/auth/google` ή `POST /v1/auth/apple`

```json
{"identity_token":"opaque-token"}
```

Υπάρχων λογαριασμός επιστρέφει το ίδιο ζεύγος με το OTP:

```json
{"access_token":"...","refresh_token":"...","expires_at":"..."}
```

Νέος λογαριασμός επιστρέφει ticket, χωρίς session:

```json
{"signup_token":"...","expires_at":"..."}
```

Ο client στέλνει το ticket στο `POST /v1/auth/identity/signup/complete` με
`name`, `home_place_id` και `date_of_birth`. Η απάντηση είναι το ζεύγος session.

## Σύνδεση παλιού λογαριασμού

Με ενεργό session, `POST /v1/me/identities/google` ή `apple` με το ίδιο body.
Η σύνδεση είναι ατομική και δεν αλλάζει ταξίδια, κρατήσεις ή προφίλ.

## Προαιρετική επαφή

Ο κάτοχος βάζει ή αφαιρεί αριθμό με `PUT /v1/me/contact-phone`:

```json
{"phone":"+306900000000"}
```

Η επαφή δεν εμφανίζεται από το προφίλ. Ο άλλος ζητά συμφωνία με
`POST /v1/users/{id}/contact-agreement` και `{"status":"pending"}`. Ο κάτοχος
απαντά με `accepted` ή `declined`. Μόνο μετά από `accepted` επιστρέφει
`GET /v1/users/{id}/contact` το `{"phone":"..."}`.
