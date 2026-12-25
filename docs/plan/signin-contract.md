# Συμβόλαιο εισόδου Google και Apple

Το API δεν χρησιμοποιεί email. Ο client παίρνει opaque identity token από το
SDK και το στέλνει στον server. Ο server επαληθεύει το token μέσω
`IdentityTokenVerifier`.

## Είσοδος

`POST /v1/auth/identity/google` ή `POST /v1/auth/identity/apple`

```json
{"identity_token":"opaque-token"}
```

Υπάρχων ενεργός λογαριασμός επιστρέφει το ίδιο ζεύγος με το OTP. Νέος
λογαριασμός επιστρέφει `signup_token` χωρίς session.

Ο client στέλνει το ticket στο `POST /v1/auth/identity/signup/complete` με
`name`, `home_place_id`, `date_of_birth` και, όταν `INVITE_ONLY=true`,
`invite_code`. Η απάντηση είναι το ζεύγος session. Η ίδια πρόσκληση ισχύει για
OTP και identity sign-up.

## Σύνδεση παλιού λογαριασμού

Με ενεργό session, `POST /v1/me/identities/google` ή `apple` με το ίδιο body.
Η σύνδεση δεν αλλάζει ταξίδια, κρατήσεις ή προφίλ.

## Προαιρετικός αριθμός επαφής

Ο κάτοχος αποθηκεύει ή αφαιρεί αριθμό με `PUT /v1/me/contact-phone`:

```json
{"phone":"+306900000000"}
```

Ο αριθμός απαιτεί E.164 μορφή. Δεν εμφανίζεται στο προφίλ. Εμφανίζεται ως
τηλέφωνο του άλλου συμμετέχοντα μόνο σε υπάρχουσα confirmed booking και μόνο
μέσα στο call window της σχετικής trip response. Δεν υπάρχει endpoint συμφωνίας
ή αναζήτησης επαφής.
