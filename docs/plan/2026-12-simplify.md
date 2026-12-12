# 1. Βόρειο αστέρι

Δύο άνθρωποι κανονίζουν μία προγραμματισμένη διαδρομή σε τρεις οθόνες ανά ρόλο.  
Κάθε στιγμή γνωρίζουν αν έχουν συμφωνήσει, πού θα συναντηθούν και τι πρέπει να κάνουν.  
Η κράτηση παραμένει σωστή μετά από ακύρωση, αποτυχία δικτύου, καθυστερημένη ειδοποίηση και επανεκκίνηση.

## ΑΠΑΓΟΡΕΥΕΤΑΙ

| Περιοχή | Περιορισμός |
|---|---|
| Προϊόν | Νέες λειτουργίες πέρα από την προγραμματισμένη διαδρομή. |
| Πεδίο εργασίας | Φάση 0, νοσοκομείο, κοινότητες, βάρδιες, νομικά. |
| Εφαρμογή | Νέα ανάπτυξη Expo, δεύτερος πελάτης, νέα εφαρμογή ιστού. |
| Αναζήτηση | Νέος matcher, νέα στρατηγική κατάταξης, εύρεση εν κινήσει. |
| Χρόνος | «Άφιξη έως» χωρίς αντίστοιχη υποστήριξη του matcher. |
| Αρχιτεκτονική | Microservices, Redis, νέο message broker, νέο ORM, νέα βιβλιοθήκη διαχείρισης κατάστασης. |
| Δεδομένα | Νέος πίνακας κατάστασης κράτησης, αντιγραφή επιχειρησιακής λογικής στο Flutter. |
| Ασφάλεια | Αφαίρεση κλειδωμάτων, περιορισμών μοναδικότητας, ελέγχων πρόσβασης ή αποκλεισμών. |
| Ειδοποιήσεις | Αντικατάσταση του παρόχου push σε αυτές τις φάσεις. |
| Τιμολόγηση | Αλλαγή οικονομικού μοντέλου, αυθαίρετο `pricing_mode = 'free'`. |
| Υποδομή | Αλλαγές παραγωγής, εγκατάσταση σε VPS, διαγραφή πραγματικών δεδομένων. |
| Βάση | `DROP TABLE`, τροποποίηση ιστορικών migrations, επαναφορά παλιού migration. |
| Σχεδιασμός | Νέο design system, αλλαγή ταυτότητας, διακοσμητικά χαρακτηριστικά. |
| Συντήρηση | Γενική αναδιάρθρωση άσχετων αρχείων, μεταφορά όλου του Expo στο Flutter. |

**Κανόνας για τον orchestrator:** κάθε αλλαγή πρέπει να αντιστοιχεί σε ένα αριθμημένο βήμα αυτού του σχεδίου. Κάθε άλλη ιδέα καταγράφεται χωριστά και μένει εκτός υλοποίησης.

---

# 2. Αφετηρία και τελικό αποτέλεσμα

Βάση εργασίας `t3/flutter-parity-integration` στο `5cb66e3`. Όλες οι παραπομπές αφορούν αυτό το commit.

**Παραδοχή:** διατηρούμε τα υπάρχοντα χρονικά παράθυρα αναχώρησης, τον υπολογισμό κόστους και τη δυνατότητα πολλών επιβατών. Απλοποιούμε την παρουσίασή τους.

## 2.1 Μετρημένη αφετηρία

Επανέλαβα την καταμέτρηση της προηγούμενης αναφοράς. Οι αριθμοί συμφωνούν.

| Περιοχή | Αρχεία | Γραμμές |
|---|---:|---:|
| Go `internal/`, `cmd/` | 135 | 29.907 |
| Expo `app/app`, `app/src` | 123 | 17.089 |
| Flutter `app_flutter/lib` | 30 | 7.934 |
| SQL migrations | 47 | 2.426 |
| **Σύνολο** | **335** | **57.356** |

Η μέτρηση περιλαμβάνει σχόλια και κενές γραμμές. Εξαιρεί τις δοκιμές.

## 2.2 Προβλήματα που πρέπει να κλείσουν

| Πρόβλημα | Απόδειξη | Βήμα |
|---|---|---|
| Το Flutter χρησιμοποιεί παραγωγή από προεπιλογή | `app_flutter/lib/config.dart:4` | 1.1 |
| Η αναμονή μαντεύει την κράτηση | `app_flutter/lib/ui/request_screen.dart:67` | 1.2–1.4 |
| Η επιβεβαίωση δεν περιέχει `occurrence_id` | `internal/asks/accept.go:500` | 1.5 |
| Η αποστολή χάνει το `request_id` | `internal/dispatch/router.go:145` | 1.5 |
| Το Flutter αναγνωρίζει μόνο δύο προορισμούς ειδοποίησης | `app_flutter/lib/platform/push.dart:170` | 1.6 |
| Η αποσύνδεση αφήνει ενεργό token | `app_flutter/lib/data/api.dart:243`, `internal/api/router.go:252` | 1.7–1.8 |
| Η αρχική κάνει έξι κλήσεις | `app_flutter/lib/ui/home_screen.dart:92` | 2.1–2.3 |
| Η αποτυχία μοιάζει με άδειο λογαριασμό | `app_flutter/lib/ui/home_screen.dart:103` | 2.3 |
| Η κατασκευή του API εξαρτάται από Expo web | `Dockerfile:8` | 4.7 |

## 2.3 Στόχοι

| Μέτρηση | Σήμερα | Τελικό κριτήριο |
|---|---:|---:|
| Κλήσεις δεδομένων αρχικής ανά ανανέωση | 6 | 1 |
| Αντιστοίχιση κράτησης με ονόματα και ώρες | Ναι | 0 περιπτώσεις |
| Κύριες οθόνες ανά ρόλο | Μεταβλητές | 3 |
| Ενεργοί πελάτες υπό ανάπτυξη | 2 | 1 |
| Ασυνέπειες κρατήσεων στις δοκιμές | Αμέτρητες | 0 |
| Νέοι πίνακες επιχειρησιακής κατάστασης | 0 | 0 |
| Υποψήφιες δηλώσεις HTTP προς απόσυρση | 24 | 24 ελεγμένες |
| Ενεργός κώδικας εφαρμογής | 54.930 | Κάτω από 37.841 μετά την πλήρη απόσυρση Expo |

Ο τελευταίος στόχος απαιτεί καθαρή μείωση και στο σύνολο Go + Flutter. Η αφαίρεση του Expo μόνη της αφήνει 37.841 γραμμές εφαρμογής.

Η μείωση κατά 50% παραμένει μακροπρόθεσμος στόχος. Δεν αποτελεί άδεια διαγραφής χρήσιμου κώδικα.

---

# 3. Συμβόλαια δεδομένων

Τα παρακάτω JSON είναι **προτεινόμενα δεσμευτικά συμβόλαια υλοποίησης**. Τα δύο νέα endpoints χρειάζονται υλοποίηση στο Go.

## 3.1 Κοινοί κανόνες

| Κανόνας | Απόφαση |
|---|---|
| Αναγνωριστικά | UUID σε συμβολοσειρά. |
| Χρόνος | RFC 3339 με χρονική ζώνη. Το Flutter εμφανίζει ώρα Ελλάδας. |
| Σημεία | `[longitude, latitude]`, όπως στο υπάρχον API. |
| Απουσία αντικειμένου | Ρητό `null`. |
| Απουσία στοιχείων λίστας | `[]`. |
| Ποσά | JSON αριθμός σε ευρώ, όπως στο υπάρχον API. |
| Πρόσβαση | Υποχρεωτικό υπάρχον bearer token. |
| Αποτυχία | Κατάλληλος HTTP κωδικός και υπάρχον σχήμα σφάλματος. |
| Προσωρινή αποθήκευση | `Cache-Control: private, no-store`. |
| Άγνωστα πεδία | Το Flutter τα αγνοεί για συμβατότητα. |

Χρησιμοποιούμε το υπάρχον σχήμα σφαλμάτων του `internal/api/errors.go:12` και τις συναρτήσεις ώρας του `app_flutter/lib/core/athens_time.dart`.

## 3.2 `GET /v1/requests/{id}`

Επιστρέφει το συγκεκριμένο αίτημα του συνδεδεμένου επιβάτη.

### Επιβεβαιωμένη κράτηση — `200 OK`

```json
{
  "id": "11111111-1111-4111-8111-111111111111",
  "status": "matched",
  "origin_label": "Αλεξανδρούπολη · Λιμάνι",
  "destination_label": "Κομοτηνή · Κέντρο",
  "window_start": "2026-12-14T07:15:00+02:00",
  "window_end": "2026-12-14T07:45:00+02:00",
  "seats": 1,
  "ask_expires_at": null,
  "booking_id": "22222222-2222-4222-8222-222222222222",
  "occurrence_id": "33333333-3333-4333-8333-333333333333",
  "server_time": "2026-12-13T21:00:00+02:00"
}
```

### Αναμονή απάντησης — `200 OK`

```json
{
  "id": "11111111-1111-4111-8111-111111111111",
  "status": "asking",
  "origin_label": "Αλεξανδρούπολη · Λιμάνι",
  "destination_label": "Κομοτηνή · Κέντρο",
  "window_start": "2026-12-14T07:15:00+02:00",
  "window_end": "2026-12-14T07:45:00+02:00",
  "seats": 1,
  "ask_expires_at": "2026-12-13T21:25:00+02:00",
  "booking_id": null,
  "occurrence_id": null,
  "server_time": "2026-12-13T21:00:00+02:00"
}
```

### Περιορισμοί πεδίων

| `status` | `ask_expires_at` | `booking_id` | `occurrence_id` |
|---|---|---|---|
| `open` | `null` | `null` | `null` |
| `asking` | Μελλοντική ώρα | `null` | `null` |
| `matched` | `null` | UUID | UUID |
| `cancelled` | `null` | `null` | `null` |
| `expired` | `null` | `null` | `null` |
| `completed` | `null` | UUID | UUID |

Τα `origin_label`, `destination_label` μπορούν να είναι `null` σε παλιές εγγραφές. Το Flutter εμφανίζει «Σημείο παραλαβής» ή «Προορισμός».

### Σφάλματα

| HTTP | `error.code` | Περίπτωση |
|---|---|---|
| 400 | `invalid_request` | Λανθασμένο UUID. |
| 401 | `unauthorized` | Απουσία έγκυρης συνεδρίας. |
| 404 | `not_found` | Ανύπαρκτο ή ξένο αίτημα. |
| 500 | `internal` | Αποτυχία ανάγνωσης ή ασυνεπή δεδομένα. |

```json
{
  "error": {
    "code": "not_found",
    "message": "no such request"
  }
}
```

Ο έλεγχος ιδιοκτησίας γίνεται στο SQL.

```sql
WHERE r.id = $1
  AND r.passenger_id = $2
```

Το ήδη υπάρχον `GET /v1/requests/mine` συνεχίζει να λειτουργεί. Η στατική διαδρομή `/mine` χρειάζεται δοκιμή μετά την προσθήκη της παραμέτρου `{id}`.

Πηγές `internal/api/router.go:260`, `internal/api/router.go:343`, `internal/api/request_handlers.go:462`.

---

## 3.3 Παραγωγή της κατάστασης

### Πηγές αλήθειας

| Πληροφορία | Πηγή |
|---|---|
| Ιδιοκτήτης και χρονικό παράθυρο | `ride_requests`, `internal/store/migrations/00001_init.sql:212` |
| Εκκρεμής πρόταση | `asks`, ίδιο αρχείο `:246` |
| Μοναδική εκκρεμής πρόταση | `asks_one_pending`, ίδιο αρχείο `:269` |
| Συμφωνημένη θέση | `bookings`, ίδιο αρχείο `:278` |
| Μοναδική ενεργή κράτηση | `bookings_one_live_per_request`, ίδιο αρχείο `:306` |
| Αναχώρηση | `trip_occurrences`, ίδιο αρχείο `:177` |
| Ολοκλήρωση | `internal/store/trips.go:559` |
| Επαναφορά αναζήτησης μετά από ακύρωση | `internal/dispatch/router.go:570` |

### Προτεινόμενο SQL ανάγνωσης

Νέο αρχείο `internal/store/request_status.go`.

```sql
SELECT
    r.id,
    r.status AS request_status,
    r.origin_label,
    r.destination_label,
    r.window_start,
    r.window_end,
    r.seats,
    b.id AS booking_id,
    b.occurrence_id,
    b.status AS booking_status,
    o.status AS occurrence_status,
    a.expires_at AS ask_expires_at,
    last_booking.status AS last_booking_status
FROM ride_requests r
LEFT JOIN bookings b
       ON b.request_id = r.id
      AND b.passenger_id = r.passenger_id
      AND b.status IN ('confirmed', 'completed')
LEFT JOIN trip_occurrences o
       ON o.id = b.occurrence_id
LEFT JOIN LATERAL (
    SELECT pending.expires_at
    FROM asks pending
    JOIN trip_occurrences candidate
      ON candidate.id = pending.occurrence_id
    WHERE pending.request_id = r.id
      AND pending.status = 'pending'
      AND pending.offered_by = 'matcher'
      AND pending.expires_at > $3
      AND candidate.status IN ('scheduled', 'started')
    ORDER BY pending.expires_at, pending.id
    LIMIT 1
) a ON true
LEFT JOIN LATERAL (
    SELECT previous.status
    FROM bookings previous
    WHERE previous.request_id = r.id
      AND previous.passenger_id = r.passenger_id
    ORDER BY previous.created_at DESC, previous.id DESC
    LIMIT 1
) last_booking ON true
WHERE r.id = $1
  AND r.passenger_id = $2;
```

Το `$3` είναι η ώρα του server από το υπάρχον ρολόι. Όλοι οι υπολογισμοί μιας απάντησης χρησιμοποιούν την ίδια τιμή.

Το `offered_by` προστέθηκε στο `internal/store/migrations/00045_weekend_plans.sql:81`.

### Σειρά προτεραιότητας

Η παρακάτω λογική βρίσκεται σε μία συνάρτηση Go. Την καλούν και τα δύο νέα endpoints.

```text
resolveRequest(row, now):

    if row.booking_status == "completed":
        return completed

    if row.booking_status == "confirmed":
        if row.occurrence_status is missing or cancelled:
            return consistency_error
        return matched

    if row.request_status == "cancelled":
        return cancelled

    if row.request_status == "expired":
        return expired

    if row.request_status == "matched":
        if row.last_booking_status in (
            "cancelled_by_driver",
            "cancelled_by_passenger",
            "no_show"
        ):
            return cancelled
        return consistency_error

    if row.ask_expires_at > now:
        return asking

    if row.window_end <= now:
        return expired

    return open
```

Ο παραπάνω υπολογισμός αφορά την προγραμματισμένη ροή του matcher. Οι παλιές προτάσεις οδηγών διατηρούν τη δική τους διαδρομή συμβατότητας μέχρι τη Φάση 4.

### Γιατί χρειάζεται αυτή η σειρά

**Περίπτωση Α — έληξε μία πρόταση.**

Το `ride_requests.status` μπορεί να παραμένει `asking` μέχρι να τρέξει η εργασία λήξης. Αν πέρασε η προθεσμία και το χρονικό παράθυρο παραμένει ανοικτό, ο χρήστης βλέπει «Ψάχνουμε θέση».

Πηγή `internal/store/open_requests.go:35`.

**Περίπτωση Β — ακύρωσε ο οδηγός.**

Το `ride_requests.status` μπορεί προσωρινά να παραμένει `matched`. Η κράτηση έχει ήδη ακυρωθεί. Η εργασία `reopen_request` επαναφέρει αργότερα το αίτημα σε `open`.

Η εφαρμογή εμφανίζει την ακύρωση. Συνεχίζει την ανανέωση όταν η ακύρωση προέρχεται από τον οδηγό και το παράθυρο παραμένει ανοικτό. Μετά την επαναφορά εμφανίζει «Ψάχνουμε ξανά θέση».

Πηγές `internal/bookings/bookings.go:412`, `internal/dispatch/router.go:515`, `internal/dispatch/router.go:570`.

**Περίπτωση Γ — βρέθηκε δεύτερος οδηγός.**

Η ενεργή κράτηση προηγείται κάθε παλιότερης ακύρωσης. Μία καθυστερημένη ειδοποίηση της πρώτης κράτησης οδηγεί στην πραγματική σημερινή κατάσταση.

**Περίπτωση Δ — ένας επιβάτης ολοκλήρωσε νωρίτερα.**

Η κατάσταση του επιβάτη προκύπτει από το δικό του `bookings.status`. Το `trip_occurrences.status` μπορεί να περιμένει την επιβεβαίωση άλλου επιβάτη.

Πηγή `internal/store/trips.go:556`.

**Περίπτωση Ε — παλιά μόνιμη συμφωνία.**

Μια κράτηση μπορεί νόμιμα να έχει `request_id = NULL` και `ask_id = NULL`. Η αρχική πρέπει να συνεχίσει να την εμφανίζει μέσω `occurrence_id`.

Πηγή `internal/store/migrations/00004_standing_arrangements.sql:62`.

---

## 3.4 Καταστάσεις στην εφαρμογή

Τα έξι ονόματα αφορούν τη μετακίνηση του συγκεκριμένου χρήστη. Δεν αποθηκεύονται ως καθολική κατάσταση λογαριασμού.

| Κατάσταση | Επιβάτης | Οδηγός | Κύρια ενέργεια |
|---|---|---|---|
| `open` | Ψάχνουμε θέση | Η διαδρομή δημοσιεύτηκε | Προβολή ή ακύρωση |
| `asking` | Περιμένεις απάντηση | Σου ζητούν θέση | Απάντηση οδηγού |
| `matched` | Έχεις θέση | Έχεις επιβάτη | Δες το σημείο |
| `cancelled` | Η κράτηση ακυρώθηκε | Η διαδρομή ακυρώθηκε | Νέα διαδρομή |
| `expired` | Δεν βρέθηκε θέση | Η αναχώρηση πέρασε χωρίς κράτηση | Ξανά |
| `completed` | Φτάσατε | Η διαδρομή ολοκληρώθηκε | Ξανά |

### Ειδικός κανόνας οδηγού

Ο οδηγός μπορεί να έχει δύο επιβεβαιωμένους επιβάτες και ένα νέο αίτημα.

Η διαδρομή του συνεχίζει να είναι `matched`. Το νέο αίτημα εμφανίζεται στο `pending_actions`.

```text
resolveDriverTrip(occurrence, bookings, pending, now):

    if occurrence.status == "cancelled":
        return cancelled

    if occurrence.status == "completed":
        return completed

    if any booking.status == "confirmed":
        return matched

    if any booking.status == "completed":
        return matched

    if pending is not empty:
        return asking

    if tripEndsAt(occurrence) <= now:
        return expired

    return open
```

Η αρχική εφαρμόζει το υπάρχον όριο λήξης της διαδρομής. Η λήξη του χρόνου μεταφέρει μια διαδρομή στο ιστορικό. Η ολοκλήρωση εξακολουθεί να χρειάζεται τις προβλεπόμενες επιβεβαιώσεις.

Πηγές `internal/store/trips.go:56`, `internal/store/trips.go:503`, `internal/store/trips.go:566`.

---

## 3.5 `GET /v1/home`

Μία ανάγνωση της αρχικής οθόνης.

Το endpoint επιστρέφει την επόμενη μετακίνηση, τις ενέργειες που περιμένουν τον χρήστη και το επόμενο ανοικτό αίτημά του.

### Επιβάτης με κράτηση — `200 OK`

```json
{
  "server_time": "2026-12-13T21:00:00+02:00",
  "user": {
    "id": "44444444-4444-4444-8444-444444444444",
    "name": "Γιώργος"
  },
  "next_trip": {
    "id": "33333333-3333-4333-8333-333333333333",
    "role": "passenger",
    "status": "matched",
    "request_id": "11111111-1111-4111-8111-111111111111",
    "booking_id": "22222222-2222-4222-8222-222222222222",
    "depart_earliest": "2026-12-14T07:30:00+02:00",
    "depart_latest": "2026-12-14T07:40:00+02:00",
    "pickup_at": "2026-12-14T07:35:00+02:00",
    "pickup_label": "Αλεξανδρούπολη · Λιμάνι",
    "destination_label": "Κομοτηνή · Κέντρο",
    "driver_name": "Μαρία",
    "car_model": "Toyota Yaris",
    "car_color": "Λευκό",
    "seats": 1,
    "seats_free": 0,
    "passenger_count": 1,
    "price_eur": 2.37,
    "confirmed_by_me": false
  },
  "pending_actions": [],
  "open_request": null
}
```

### Οδηγός με εκκρεμές αίτημα — `200 OK`

```json
{
  "server_time": "2026-12-13T21:00:00+02:00",
  "user": {
    "id": "55555555-5555-4555-8555-555555555555",
    "name": "Μαρία"
  },
  "next_trip": {
    "id": "33333333-3333-4333-8333-333333333333",
    "role": "driver",
    "status": "asking",
    "request_id": null,
    "booking_id": null,
    "depart_earliest": "2026-12-14T07:30:00+02:00",
    "depart_latest": "2026-12-14T07:40:00+02:00",
    "pickup_at": null,
    "pickup_label": "Αλεξανδρούπολη",
    "destination_label": "Κομοτηνή",
    "driver_name": null,
    "car_model": null,
    "car_color": null,
    "seats": 1,
    "seats_free": 1,
    "passenger_count": 0,
    "price_eur": null,
    "confirmed_by_me": false
  },
  "pending_actions": [
    {
      "type": "answer_ask",
      "ask_id": "66666666-6666-4666-8666-666666666666",
      "occurrence_id": "33333333-3333-4333-8333-333333333333",
      "passenger_name": "Γιώργος",
      "seats": 1,
      "expires_at": "2026-12-13T21:25:00+02:00"
    }
  ],
  "open_request": null
}
```

### Επιβάτης σε αναμονή — `200 OK`

```json
{
  "server_time": "2026-12-13T21:00:00+02:00",
  "user": {
    "id": "44444444-4444-4444-8444-444444444444",
    "name": "Γιώργος"
  },
  "next_trip": null,
  "pending_actions": [],
  "open_request": {
    "id": "11111111-1111-4111-8111-111111111111",
    "status": "asking",
    "origin_label": "Αλεξανδρούπολη · Λιμάνι",
    "destination_label": "Κομοτηνή · Κέντρο",
    "window_start": "2026-12-14T07:15:00+02:00",
    "window_end": "2026-12-14T07:45:00+02:00",
    "seats": 1,
    "ask_expires_at": "2026-12-13T21:25:00+02:00",
    "booking_id": null,
    "occurrence_id": null
  }
}
```

Το `open_request` χρησιμοποιεί το ίδιο αντικείμενο με το `GET /v1/requests/{id}`. Το κοινό `server_time` βρίσκεται στη ρίζα της απάντησης.

### Χωρίς ενεργή μετακίνηση — `200 OK`

```json
{
  "server_time": "2026-12-13T21:00:00+02:00",
  "user": {
    "id": "44444444-4444-4444-8444-444444444444",
    "name": "Γιώργος"
  },
  "next_trip": null,
  "pending_actions": [],
  "open_request": null
}
```

### Προέλευση πεδίων

| Πεδίο | Υπολογισμός |
|---|---|
| `user` | Συνδεδεμένος χρήστης. Μόνο `id`, `name`. |
| `next_trip.id` | `trip_occurrences.id`. |
| `role` | `route_templates.driver_id` ή συμμετοχή μέσω `bookings.passenger_id`. |
| `request_id`, `booking_id` | Η συγκεκριμένη κράτηση επιβάτη. `null` για οδηγό. |
| `depart_*` | `trip_occurrences.depart_earliest`, `depart_latest`. |
| `pickup_at` | Προγραμματισμένη ώρα της δικής του στάσης για τον επιβάτη. Πρώτη επόμενη παραλαβή για τον οδηγό, όταν υπάρχει. |
| `pickup_label` | Ετικέτα συμφωνημένης στάσης. Για οδηγό χωρίς επιβάτη, αφετηρία. |
| `destination_label` | Προορισμός αιτήματος για τον επιβάτη. Προορισμός διαδρομής για τον οδηγό. |
| `seats` | Κρατημένες θέσεις επιβάτη ή συνολικές θέσεις οδηγού. |
| `passenger_count` | Πλήθος ενεργών κρατήσεων της αναχώρησης. |
| `price_eur` | `bookings.price_eur` του συγκεκριμένου επιβάτη. |
| `confirmed_by_me` | Η υπάρχουσα λογική επιβεβαίωσης ανά ρόλο. |

Η αρχική αποκλείει τηλέφωνα, πινακίδες, ακριβείς συντεταγμένες, ιστορικό μηνυμάτων και πλήρη γεωμετρία διαδρομής. Η εξουσιοδοτημένη οθόνη λεπτομερειών τα ανακτά όταν χρειάζονται.

Πηγές `internal/store/trips.go:67`, `internal/store/trips.go:275`, `internal/api/trip_handlers.go:151`, `internal/api/trip_handlers.go:163`.

## 3.6 Επιλογή επόμενης μετακίνησης

```text
loadHome(userID, now):

    begin read-only repeatable-read transaction

    user = loadUserSummary(userID)

    trips = upcomingTripsFor(userID, now)
    trips = sortBy(depart_earliest, occurrence_id)

    nextTrip = firstOrNull(trips)

    actions = visiblePendingAsks(userID, now)
    actions = sortBy(expires_at, ask_id)

    requests = activeRequestsFor(userID, now)
    requests = resolveRequestStatuses(requests, now)
    requests = filter(status in ["open", "asking"])
    requests = sortBy(window_start, request_id)

    openRequest = firstOrNull(requests)

    commit

    return home(user, nextTrip, actions, openRequest, now)
```

### Υποχρεωτικοί κανόνες

1. Μία συνεπής ανάγνωση της βάσης για ολόκληρη την απάντηση.
2. Μία αποτυχία ανάγνωσης επιστρέφει σφάλμα για ολόκληρη την απάντηση.
3. Όλα τα ενεργά αιτήματα προς οδηγό παραμένουν προσβάσιμα.
4. Οι υπόλοιπες μετακινήσεις εμφανίζονται στις «Διαδρομές μου».
5. Η αρχική λειτουργεί με απενεργοποιημένο OSRM.

Προτιμώ μικρά SQL ερωτήματα στην ίδια συναλλαγή. Έτσι διατηρούμε την υπάρχουσα λογική πρόσβασης και αποφεύγουμε ένα μεγάλο ερώτημα με πολλαπλασιασμό εγγραφών.

Η υλοποίηση πρέπει να επιτρέπει στα σχετικά υπάρχοντα ερωτήματα να χρησιμοποιούν τη συναλλαγή. Η απλή κλήση συναρτήσεων που διαβάζουν ανεξάρτητα από το `pool` παραβιάζει το συμβόλαιο.

Πηγές `internal/store/trips.go:63`, `internal/store/pending_asks.go:48`, `internal/store/pending_asks.go:87`.

---

## 3.7 Ώρα και σημείο συνάντησης

Υπάρχει ήδη υπολογισμός προγραμματισμένης ώρας στάσης.

`internal/store/trips.go:438`

```sql
o.depart_earliest
+ ST_LineLocatePoint(
    o.route_geom,
    ST_ClosestPoint(o.route_geom, s.pt)
  ) * o.route_min * interval '1 minute'
```

Η αποδοχή αντιγράφει τα σημεία της πρότασης στην κράτηση.

`internal/asks/accept.go:436`

```sql
SELECT
    a.pickup_point,
    a.dropoff_point
FROM asks a
WHERE a.id = $1;
```

### Απόφαση

- Το συμφωνημένο σημείο προκύπτει από `bookings.pickup_point`.
- Η ώρα προκύπτει από τον υπάρχοντα υπολογισμό προγραμματισμένης στάσης.
- Ο οδηγός και ο επιβάτης βλέπουν την ίδια εκτίμηση για την ίδια στάση.
- Το Flutter γράφει «Περίπου 07:35».
- Η αναλυτική οθόνη χρησιμοποιεί τα υπάρχοντα `stops[].point`, `stops[].at` και `stops[].mine`.

Το σημερινό `TripDetail.pickup_at` αφορά κυρίως διαδρομή εν κινήσει. Η προγραμματισμένη στάση βρίσκεται στο `stops`.

Πηγές `internal/store/trips.go:199`, `internal/store/trips.go:421`, `internal/store/trips.go:461`, `internal/api/trip_handlers.go:527`.

**Κόστος επιλογής:** ο γεωμετρικός υπολογισμός δίνει εκτίμηση. Η πραγματική κίνηση και οι χρόνοι αναμονής μπορούν να αλλάξουν την ώρα.

Δεν προσθέτουμε νέα υπηρεσία υπολογισμού άφιξης.

---

## 3.8 Ενιαίο συμβόλαιο ειδοποιήσεων

Η προγραμματισμένη ροή χρησιμοποιεί τέσσερα συμβάντα.

| `event` | Παραλήπτης | Προορισμός |
|---|---|---|
| `ask_created` | Οδηγός | `AskScreen` |
| `booking_confirmed` | Επιβάτης | `RequestScreen` → `TripScreen` |
| `booking_cancelled_for_passenger` | Επιβάτης | Τρέχουσα κατάσταση αιτήματος |
| `booking_cancelled_for_driver` | Οδηγός | Τρέχουσα διαδρομή |

Τα δύο τελευταία ονόματα υπάρχουν ήδη στο `internal/notices/notices.go:43`.

### Εσωτερικό payload του `outbox`

```json
{
  "version": "1",
  "event": "booking_confirmed",
  "recipient_id": "44444444-4444-4444-8444-444444444444",
  "request_id": "11111111-1111-4111-8111-111111111111",
  "ask_id": null,
  "booking_id": "22222222-2222-4222-8222-222222222222",
  "occurrence_id": "33333333-3333-4333-8333-333333333333",
  "trace_id": "11111111-1111-4111-8111-111111111111"
}
```

### Τελικό `data` προς τη συσκευή

Όλες οι τιμές είναι συμβολοσειρές. Τα προαιρετικά αναγνωριστικά χρησιμοποιούν `""` όταν απουσιάζουν. Αυτό διευκολύνει τη μεταφορά μέσω του υπάρχοντος παρόχου.

**Νέο αίτημα οδηγού**

```json
{
  "version": "1",
  "event": "ask_created",
  "idempotency_key": "ask:66666666-6666-4666-8666-666666666666",
  "request_id": "11111111-1111-4111-8111-111111111111",
  "ask_id": "66666666-6666-4666-8666-666666666666",
  "booking_id": "",
  "occurrence_id": "33333333-3333-4333-8333-333333333333",
  "trace_id": "11111111-1111-4111-8111-111111111111"
}
```

**Επιβεβαίωση κράτησης**

```json
{
  "version": "1",
  "event": "booking_confirmed",
  "idempotency_key": "booking_confirmed:22222222-2222-4222-8222-222222222222",
  "request_id": "11111111-1111-4111-8111-111111111111",
  "ask_id": "",
  "booking_id": "22222222-2222-4222-8222-222222222222",
  "occurrence_id": "33333333-3333-4333-8333-333333333333",
  "trace_id": "11111111-1111-4111-8111-111111111111"
}
```

**Ακύρωση προς επιβάτη**

```json
{
  "version": "1",
  "event": "booking_cancelled_for_passenger",
  "idempotency_key": "booking_cancelled:22222222-2222-4222-8222-222222222222",
  "request_id": "11111111-1111-4111-8111-111111111111",
  "ask_id": "",
  "booking_id": "22222222-2222-4222-8222-222222222222",
  "occurrence_id": "33333333-3333-4333-8333-333333333333",
  "trace_id": "11111111-1111-4111-8111-111111111111"
}
```

**Ακύρωση προς οδηγό**

```json
{
  "version": "1",
  "event": "booking_cancelled_for_driver",
  "idempotency_key": "booking_cancelled:22222222-2222-4222-8222-222222222222",
  "request_id": "11111111-1111-4111-8111-111111111111",
  "ask_id": "",
  "booking_id": "22222222-2222-4222-8222-222222222222",
  "occurrence_id": "33333333-3333-4333-8333-333333333333",
  "trace_id": "11111111-1111-4111-8111-111111111111"
}
```

Το `recipient_id` μένει στον server. Τα κείμενα τίτλου και σώματος δημιουργούνται από το υπάρχον `internal/notices`.

### Συμβατότητα

- Οι παλιές εγγραφές του `outbox` συνεχίζουν να διαβάζονται.
- Ο dispatcher συμπληρώνει αναγνωριστικά μέσω `booking_id` όπου είναι δυνατό.
- Οι παλιές ειδοποιήσεις με `ask_id` ή `occurrence_id` συνεχίζουν να ανοίγουν.
- Οι παλιές κρατήσεις χωρίς `request_id` ανοίγουν μέσω εξουσιοδοτημένης ανάγνωσης της διαδρομής.
- Άγνωστο ή ελαττωματικό payload οδηγεί σε ασφαλή ανανέωση αρχικής.

Πηγές `internal/asks/candidates.go:788`, `internal/asks/accept.go:500`, `internal/dispatch/router.go:69`, `internal/dispatch/router.go:145`, `app_flutter/lib/platform/push.dart:184`.

### Συμπεριφορά στο πάτημα

```text
onNotificationTap(data):

    payload = decodeExpoOrLocalPayload(data)

    waitUntilSessionIsReady()

    if alreadyHandled(payload.idempotency_key):
        return

    switch payload.event:

        ask_created:
            loadAuthorizedAsk(payload.ask_id)

        booking_confirmed:
            loadCurrentRequest(payload.request_id)

        booking_cancelled_for_passenger:
            loadCurrentRequest(payload.request_id)

        booking_cancelled_for_driver:
            loadAuthorizedTrip(payload.occurrence_id)

        otherwise:
            handleLegacyPayloadOrRefreshHome()

    markHandledAfterSuccessfulNavigation()
```

Η ειδοποίηση υποδεικνύει ποια εγγραφή χρειάζεται ανάγνωση. Η απάντηση του server καθορίζει τι θα εμφανιστεί.

Η αποτυχία δικτύου αφήνει δυνατότητα επανάληψης. Η αποσύνδεση ακυρώνει εκκρεμείς ενέργειες της προηγούμενης συνεδρίας.

---

## 3.9 Ανάκληση push token

Υπάρχει ήδη εγγραφή token με `PUT /v1/me/push-token`.

Πηγή `internal/api/request_handlers.go:619`.

Προσθέτουμε την αντίστοιχη ανάκληση.

```http
DELETE /v1/me/push-token
Content-Type: application/json
Authorization: Bearer <access-token>
```

```json
{
  "token": "ExponentPushToken[synthetic-device-token]"
}
```

Απάντηση `204 No Content`.

```sql
UPDATE push_tokens
SET disabled_at = now()
WHERE token = $1
  AND user_id = $2
  AND disabled_at IS NULL;
```

Η επανάληψη επιστρέφει `204`. Η ανάκληση από παλιό λογαριασμό δεν επηρεάζει token που έχει ήδη αποδοθεί σε νέο λογαριασμό.

Το Flutter κρατά το token της εγκατάστασης σε ασφαλή τοπική αποθήκευση. Κατά την αποσύνδεση προσπαθεί να το ανακαλέσει πριν καταστρέψει τη συνεδρία.

Αν η συσκευή είναι εκτός δικτύου, η τοπική αποσύνδεση ολοκληρώνεται. Η εφαρμογή ακυρώνει τις τοπικές ειδοποιήσεις και απορρίπτει παλιές ενέργειες. Η εγγραφή στην επόμενη συνεδρία μεταφέρει το token στον σωστό λογαριασμό.

**Περιορισμός:** η πλήρης ανάκληση στον server απαιτεί επικοινωνία μαζί του. Η δοκιμή αποσύνδεσης χωρίς δίκτυο πρέπει να καταγράψει αυτό το όριο. Το κείμενο ειδοποιήσεων κλειδωμένης συσκευής παραμένει γενικό.

---

# 4. Προδιαγραφή εμπειρίας Flutter

## 4.1 Πλοήγηση

| Οθόνη | Περιεχόμενο |
|---|---|
| Αρχική | Επόμενη μετακίνηση, εκκρεμής ενέργεια, επιλογή ρόλου. |
| Διαδρομές μου | Επόμενες διαδρομές, ανοικτά αιτήματα, ιστορικό. |
| Προφίλ | Υπάρχοντα στοιχεία και ρυθμίσεις λογαριασμού. |

Η επιλογή ρόλου γίνεται με «Θέλω θέση» ή «Έχω θέση». Ο ίδιος χρήστης μπορεί να χρησιμοποιήσει και τους δύο ρόλους.

## 4.2 Ροή οδηγού

| Οθόνη | Ενέργεια | Αποτέλεσμα |
|---|---|---|
| Ο1 — Προσφορά | Συμπληρώνει διαδρομή, ημέρα, αναχώρηση και θέσεις. | `POST /v1/routes` |
| Ο2 — Αίτημα | Βλέπει επιβάτη, σημεία, παράκαμψη, χρόνο και συνεισφορά. | Αποδοχή ή απόρριψη. |
| Ο3 — Συμφωνία | Βλέπει τις στάσεις, τους επιβάτες και την επικοινωνία. | Συνάντηση, ακύρωση ή ολοκλήρωση. |

Η πρώτη καταχώριση αυτοκινήτου ανοίγει μέσα στη διαδικασία προσφοράς. Οι επόμενες δημοσιεύσεις επαναχρησιμοποιούν τα στοιχεία του οδηγού.

## 4.3 Ροή επιβάτη

| Οθόνη | Ενέργεια | Αποτέλεσμα |
|---|---|---|
| Ε1 — Αναζήτηση | Συμπληρώνει διαδρομή, ημέρα και παράθυρο αναχώρησης. | `POST /v1/requests` |
| Ε2 — Αναμονή | Βλέπει αν ψάχνουμε ή αν περιμένουμε συγκεκριμένο οδηγό. | Ανανέωση συγκεκριμένου αιτήματος. |
| Ε3 — Επιβεβαίωση | Βλέπει οδηγό, αυτοκίνητο, ώρα, σημείο και συνεισφορά. | Επικοινωνία, ακύρωση ή ολοκλήρωση. |

Η αρχική και οι βοηθητικές επιλογές σημείου δεν προσθέτουν στάδια στην κύρια ροή.

## 4.4 Κανόνες παρουσίασης

1. Η κύρια κατάσταση βρίσκεται πάνω από τον χάρτη.
2. Κάθε οθόνη έχει μία κυρίαρχη ενέργεια.
3. Η ακύρωση παραμένει ορατή και απαιτεί επιβεβαίωση.
4. Οι ώρες αναχώρησης και παραλαβής έχουν διαφορετικές ετικέτες.
5. Η ολοκλήρωση και το «Ξανά» εμφανίζονται όταν επιτρέπονται.

### Χρονικά παράθυρα

Ο οδηγός δηλώνει «Αναχώρηση από» και «Έως». Ο επιβάτης δηλώνει «Αναχώρηση μεταξύ».

Ο υπάρχων matcher συγκρίνει την αναχώρηση του οδηγού με το παράθυρο του επιβάτη. Η φόρμα πρέπει να περιγράφει ακριβώς αυτή τη συμπεριφορά.

Πηγές `internal/match/gross.go:326`, `internal/api/trip_limits.go:65`.

### Τιμολόγηση

Η οθόνη επιβεβαίωσης εμφανίζει το αποθηκευμένο ποσό της κράτησης. Το αναλυτικό κόστος παραμένει διαθέσιμο στη λεπτομέρεια.

Πηγές `internal/asks/accept.go:436`, `internal/api/trip_handlers.go:197`.

---

# 5. Φάση 1 — Σταθεροποίηση κράτησης

**Εκτίμηση:** 7–9 ανθρωποημέρες. Κάθε βήμα διαρκεί έως μία ημέρα.

Οι εντολές Go εκτελούνται από τη ρίζα του repo. Οι εντολές Flutter εκτελούνται από `app_flutter/`. Κάθε worker παραδίδει την αποτυχία της νέας δοκιμής πριν από τη διόρθωση και την επιτυχία της μετά.

## 1.1 Απομόνωση δοκιμών

**Εξάρτηση:** καμία.

| | |
|---|---|
| Αρχεία | `app_flutter/lib/config.dart`, `app_flutter/lib/main.dart`, `.github/workflows/flutter-apk.yml`, `app_flutter/test/data/config_test.dart` |
| Πρώτη δοκιμή | `debugBuildRequiresExplicitApiUrl` — κατασκευή δοκιμών χωρίς διεύθυνση δεν χρησιμοποιεί παραγωγή. |
| Αλλαγή | Ρητό `API_URL`. Ρητή παραγωγική διεύθυνση μόνο στην αντίστοιχη κατασκευή διανομής. |
| Επαλήθευση | `flutter test test/data/config_test.dart` |
| Τελείωσε | Η καταγραφή δικτύου μιας τοπικής δοκιμής δείχνει μηδέν συνδέσεις στο παραγωγικό API. |
| Εκτός | Αλλαγή παραγωγικού server, λογαριασμών ή παρόχου. |

## 1.2 Ανάγνωση κατάστασης αιτήματος

**Εξάρτηση:** 1.1 για το κοινό περιβάλλον δοκιμών.

| | |
|---|---|
| Αρχεία | `internal/store/request_status.go`, `internal/store/request_status_test.go` |
| Πρώτη δοκιμή | `TestRequestStatusUsesExactBooking` — δύο παρόμοιες διαδρομές επιστρέφουν τη σωστή κράτηση μέσω `request_id`. |
| Αλλαγή | SQL και κοινή συνάρτηση παραγωγής των έξι καταστάσεων. |
| Επαλήθευση | `go test ./internal/store -run RequestStatus -count=1 -v` |
| Τελείωσε | Περνούν και οι έξι καταστάσεις, η ακύρωση, η επαναφορά και η δεύτερη κράτηση. |
| Εκτός | HTTP, Flutter, migrations. |

Στην ίδια ομάδα δοκιμών προσθέτουμε `TestRequestStatusAfterDriverCancellation`, `TestRequestStatusAfterRematch` και `TestRequestStatusWithExpiredPendingAsk`.

## 1.3 Endpoint συγκεκριμένου αιτήματος

**Εξάρτηση:** 1.2.

| | |
|---|---|
| Αρχεία | `internal/api/router.go`, `internal/api/request_handlers.go`, `internal/api/request_status_test.go` |
| Πρώτη δοκιμή | `TestGetRequestIsOwnerOnly` — ο ιδιοκτήτης λαμβάνει `200`, άλλος χρήστης λαμβάνει `404`. |
| Αλλαγή | `GET /v1/requests/{id}` και ακριβής σειριοποίηση του συμβολαίου. |
| Επαλήθευση | `go test ./internal/api -run 'GetRequest\|MyRequests' -count=1 -v` |
| Τελείωσε | Όλα τα παραδείγματα JSON συμφωνούν με τα fixtures. Το `/mine` λειτουργεί. |
| Εκτός | Αλλαγή δημιουργίας ή ακύρωσης αιτήματος. |

## 1.4 Αφαίρεση της εικασίας από το Flutter

**Εξάρτηση:** 1.3.

| | |
|---|---|
| Αρχεία | `app_flutter/lib/data/api.dart`, `app_flutter/lib/data/models.dart`, `app_flutter/lib/ui/request_screen.dart`, `app_flutter/test/ui/request_status_test.dart` |
| Πρώτη δοκιμή | `acceptedBeforeFirstRefreshOpensExactTrip` — η αποδοχή προηγείται της πρώτης ανάγνωσης. |
| Αλλαγή | `api.requestStatus(id)`. Κατάργηση αναζήτησης μέσω `myRequests()` και `upcomingTrips()` μέσα στην αναμονή. |
| Επαλήθευση | `flutter test test/ui/request_status_test.dart` |
| Τελείωσε | Όλα τα `matched` ανοίγουν το επιστρεφόμενο `occurrence_id`. Καμία σύγκριση ονομάτων ή ωρών. |
| Εκτός | Ανασχεδιασμός εμφάνισης. |

Διατηρούμε την υπάρχουσα περιοδική ανανέωση των 15 δευτερολέπτων όσο η οθόνη είναι ορατή. Σταματά όταν η εφαρμογή περνά στο παρασκήνιο ή κλείνει η οθόνη.

Πηγή `app_flutter/lib/ui/request_screen.dart:39`.

## 1.5 Ενιαία payloads κράτησης

**Εξάρτηση:** 1.2.

| | |
|---|---|
| Αρχεία | `internal/notices/notices.go`, `internal/asks/candidates.go`, `internal/asks/accept.go`, `internal/bookings/bookings.go`, `internal/dispatch/router.go` και αντίστοιχα tests |
| Πρώτη δοκιμή | `TestBookingConfirmedPushContainsExactOccurrence` — έλεγχος του τελικού `Notification.Data` μετά τον dispatcher. |
| Αλλαγή | Τα τέσσερα συμβάντα της §3.8. Κοινός κατασκευαστής payload και ανάγνωση παλιών εγγραφών. |
| Επαλήθευση | `go test ./internal/notices ./internal/asks ./internal/bookings ./internal/dispatch -count=1` |
| Τελείωσε | Κάθε νέο συμβάν έχει τα προβλεπόμενα αναγνωριστικά. Τα παλιά fixtures εξακολουθούν να περνούν. |
| Εκτός | Αλλαγή παρόχου push ή μηχανισμού επανάληψης `outbox`. |

Επέκταση της υπάρχουσας `TestAcceptQueuesAConfirmationForThePassenger` στο `internal/asks/accept_test.go:171`.

## 1.6 Άνοιγμα σωστής οθόνης από ειδοποίηση

**Εξαρτήσεις:** 1.4, 1.5.

| | |
|---|---|
| Αρχεία | `app_flutter/lib/platform/push.dart`, `app_flutter/lib/main.dart`, `app_flutter/test/platform/push_test.dart` |
| Πρώτη δοκιμή | `coldStartConfirmationLoadsCurrentRequest` — εκκίνηση από κλειστή εφαρμογή πριν ολοκληρωθεί η φόρτωση της συνεδρίας. |
| Αλλαγή | Ανάγνωση ενιαίου payload, αναμονή συνεδρίας και ασφαλής πλοήγηση. |
| Επαλήθευση | `flutter test test/platform/push_test.dart` |
| Τελείωσε | Περνούν κλειστή εφαρμογή, παρασκήνιο, προσκήνιο, διπλό πάτημα και παλιά ακύρωση μετά από νέα κράτηση. |
| Εκτός | Οθόνη ιστορικού ειδοποιήσεων. |

Το `main.dart:138` ήδη συγκεντρώνει την πλοήγηση από ειδοποιήσεις. Την επεκτείνουμε εκεί.

## 1.7 Ανάκληση token στον server

**Εξάρτηση:** 1.1.

| | |
|---|---|
| Αρχεία | `internal/api/router.go`, `internal/api/request_handlers.go`, `internal/api/push_token_test.go` |
| Πρώτη δοκιμή | `TestRevokePushTokenOnlyForCurrentOwner` — επανεκχώρηση token στον Β και καθυστερημένη ανάκληση από τον Α. |
| Αλλαγή | `DELETE /v1/me/push-token` με έλεγχο ιδιοκτησίας. |
| Επαλήθευση | `go test ./internal/api -run PushToken -count=1 -v` |
| Τελείωσε | Η ανάκληση είναι επαναλήψιμη. Οι άλλες συσκευές του χρήστη παραμένουν ενεργές. |
| Εκτός | Νέο σύστημα ταυτότητας συσκευής. |

## 1.8 Αποσύνδεση και αλλαγή λογαριασμού

**Εξαρτήσεις:** 1.6, 1.7.

| | |
|---|---|
| Αρχεία | `app_flutter/lib/data/api.dart`, `app_flutter/lib/platform/push.dart`, `app_flutter/lib/main.dart`, `app_flutter/test/data/session_test.dart`, `app_flutter/test/platform/push_test.dart` |
| Πρώτη δοκιμή | `logoutRevokesTokenBeforeClearingSession` — ανάκληση με την παλιά συνεδρία πριν από την καταστροφή της. |
| Αλλαγή | Ανάκληση, ακύρωση εκκρεμών ενεργειών, καθαρισμός τοπικής κατάστασης και νέα εγγραφή token. |
| Επαλήθευση | `flutter test test/data/session_test.dart test/platform/push_test.dart` |
| Τελείωσε | Μετά από επιτυχή ανάκληση ο Α δεν έχει ενεργό token της συσκευής. Ο Β δεν βλέπει κράτηση του Α. |
| Εκτός | Αλλαγή διαδικασίας OTP. |

Πρόσθετος έλεγχος `offlineLogoutClearsLocalState`. Η αποτυχία ανάκλησης καταγράφεται χωριστά.

## 1.9 Ίχνος κράτησης και έλεγχοι συνέπειας

**Εξαρτήσεις:** 1.3–1.8.

| | |
|---|---|
| Αρχεία | `internal/asks/accept.go`, `internal/asks/candidates.go`, `internal/dispatch/router.go`, `internal/bookings/bookings.go`, `scripts/e2e.sh`, νέο `scripts/check-booking-invariants.sql` |
| Πρώτη δοκιμή | `TestBookingTraceSurvivesOutboxRetry` — η δεύτερη προσπάθεια αποστολής διατηρεί τη συσχέτιση της κράτησης. |
| Αλλαγή | Δομημένα συμβάντα με `request_id`, `ask_id`, `booking_id`, `occurrence_id` και `trace_id`. |
| Επαλήθευση | `go test ./internal/dispatch ./internal/asks ./internal/bookings -count=1` |
| Τελείωσε | Ανακατασκευάζεται μία πλήρης κράτηση από τα logs. Οι πέντε έλεγχοι βάσης επιστρέφουν μηδέν παραβάσεις. |
| Εκτός | Νέα πλατφόρμα παρακολούθησης. |

### Ελάχιστο ίχνος

```text
request.created
match.selected
ask.created
push.enqueued
push.provider_accepted
ask.accepted
booking.confirmed
seats.updated
push.enqueued
push.provider_accepted
push.opened
trip.rendered
booking.completed
```

Οι καταγραφές `push.opened` και `trip.rendered` προέρχονται από τη δοκιμαστική εφαρμογή. Το `push.device_received` καταγράφεται μόνο όταν το λειτουργικό σύστημα παρέχει σχετικό συμβάν.

Χωριστά αποτελέσματα αποστολής:

```text
push.no_token
push.provider_accepted
push.provider_rejected
push.retry_scheduled
push.opened
```

Το σημερινό `internal/dispatch/router.go:135` αντιμετωπίζει την απουσία token ως επιτυχή ολοκλήρωση της εργασίας. Η νέα καταγραφή πρέπει να τη διακρίνει από την αποδοχή του παρόχου.

Απαγορεύονται στα logs τηλέφωνα, OTP, πλήρη tokens, περιεχόμενο μηνυμάτων και ακριβείς συντεταγμένες.

---

# 6. Πύλη Φάσης 1

## 6.1 Περιβάλλον

Χρειάζονται απομονωμένα PostgreSQL/PostGIS, OSRM και API με συνθετικούς λογαριασμούς.

```bash
test -n "$CARPOOL_TEST_DSN"
test -n "$CARPOOL_TEST_OSRM"
test -n "$DSN"
test -n "$API"
test -n "$LOG"
```

Το `CARPOOL_TEST_DSN` δείχνει στη βάση δοκιμών Go. Το `DSN` δείχνει στη βάση του απομονωμένου E2E API.

Ο υπεύθυνος εκτέλεσης ελέγχει τις διευθύνσεις πριν δημιουργήσει δεδομένα.

Πηγές `Makefile:27`, `Makefile:42`, `scripts/e2e.sh:10`.

## 6.2 Εντολές

Από τη ρίζα:

```bash
make check
make test-race
make test-routed
./scripts/e2e.sh
psql "$DSN" -v ON_ERROR_STOP=1 -f scripts/check-booking-invariants.sql
```

Από `app_flutter/`:

```bash
flutter analyze
flutter test
```

## 6.3 Πέντε έλεγχοι βάσης

Το νέο `scripts/check-booking-invariants.sql` εκτελεί τους παρακάτω ελέγχους. Προκαλεί αποτυχία της εντολής όταν υπάρχει έστω μία παράβαση.

```sql
WITH occupied AS (
    SELECT occurrence_id, SUM(seats) AS seats
    FROM bookings
    WHERE status IN ('confirmed', 'completed')
    GROUP BY occurrence_id
),
violations AS (
    SELECT 'overbooked' AS problem, o.id
    FROM trip_occurrences o
    JOIN occupied b ON b.occurrence_id = o.id
    WHERE b.seats > o.seats_total

    UNION ALL

    SELECT 'duplicate_booking', request_id
    FROM bookings
    WHERE request_id IS NOT NULL
      AND status IN ('confirmed', 'completed')
    GROUP BY request_id
    HAVING COUNT(*) > 1

    UNION ALL

    SELECT 'pending_on_cancelled_trip', a.id
    FROM asks a
    JOIN trip_occurrences o ON o.id = a.occurrence_id
    WHERE a.status = 'pending'
      AND o.status = 'cancelled'

    UNION ALL

    SELECT 'invalid_confirmed_trip', b.id
    FROM bookings b
    LEFT JOIN trip_occurrences o ON o.id = b.occurrence_id
    WHERE b.status = 'confirmed'
      AND (o.id IS NULL OR o.status = 'cancelled')

    UNION ALL

    SELECT 'seat_counter_mismatch', o.id
    FROM trip_occurrences o
    LEFT JOIN occupied b ON b.occurrence_id = o.id
    WHERE o.status <> 'cancelled'
      AND o.seats_free + COALESCE(b.seats, 0) <> o.seats_total
)
SELECT problem, id
FROM violations;
```

Το αρχείο χρειάζεται επιπλέον έλεγχο με `RAISE EXCEPTION` ή `psql \gset` και `\quit 1`. Ένα απλό `SELECT` με παραβάσεις μπορεί να επιστρέψει κωδικό εξόδου μηδέν.

## 6.4 Υποχρεωτικά σενάρια

| Σενάριο | Κριτήριο επιτυχίας |
|---|---|
| Αποδοχή πριν από την πρώτη φόρτωση | Ανοίγει η ακριβής διαδρομή. |
| Δύο παρόμοιες διαδρομές | Επιλέγεται το σωστό UUID. |
| Δύο διεκδικητές τελευταίας θέσης | Μία ενεργή κράτηση. |
| Ακύρωση οδηγού και νέα αντιστοίχιση | Εμφανίζεται η δεύτερη κράτηση. |
| Καθυστερημένη ειδοποίηση | Εμφανίζεται η τρέχουσα κατάσταση. |
| Διπλή αποδοχή μετά από timeout | Μία κράτηση και μία αφαίρεση θέσης. |
| Αλλαγή χρήστη στην ίδια συσκευή | Καμία εμφάνιση δεδομένων προηγούμενου χρήστη. |
| Διακοπή OSRM | Ανάγνωση, ακύρωση και μηνύματα λειτουργούν. |

Διατηρούμε τις υπάρχουσες δοκιμές ανταγωνισμού στα `internal/asks/accept_test.go:316`, `internal/asks/overlap_race_test.go:269`, `internal/asks/suspend_race_test.go:29`.

## 6.5 Αποδεικτικά

| Βίντεο | Περιεχόμενο |
|---|---|
| `phase1-confirmation.mp4` | Αποδοχή και άνοιγμα επιβεβαίωσης από κλειστή εφαρμογή. |
| `phase1-rematch.mp4` | Ακύρωση οδηγού και δεύτερη κράτηση. |
| `phase1-account-switch.mp4` | Αποσύνδεση Α, είσοδος Β, απομόνωση δεδομένων. |

Κάθε βίντεο διαρκεί 5–20 δευτερόλεπτα. Χρησιμοποιεί συνθετικά δεδομένα.

Η τοπική εισαγωγή payload αποδεικνύει την πλοήγηση. Η πραγματική παράδοση push χρειάζεται δοκιμή σε συσκευή με ενεργό δοκιμαστικό πάροχο.

**Πύλη 1:** όλες οι εντολές περνούν, οι πέντε έλεγχοι επιστρέφουν μηδέν, τα σενάρια περνούν, υπάρχει καταγραφή πραγματικής παραλαβής push και παραδίδεται η μέτρηση γραμμών.

---

# 7. Φάση 2 — Απλοποίηση εμπειρίας

**Εκτίμηση:** 7–9 ανθρωποημέρες.

Η Φάση 2 ξεκινά μετά την Πύλη 1.

## 2.1 Ενιαία ανάγνωση αρχικής

**Εξάρτηση:** 1.2.

| | |
|---|---|
| Αρχεία | `internal/store/home.go`, `internal/store/home_test.go`, `internal/store/trips.go`, `internal/store/pending_asks.go`, `internal/store/request_status.go` |
| Πρώτη δοκιμή | `TestHomeReturnsConsistentBookingSnapshot` — ταυτόχρονη αποδοχή κατά την ανάγνωση αρχικής. |
| Αλλαγή | Συνεπής ανάγνωση, επιλογή επόμενης μετακίνησης και εκκρεμών ενεργειών. |
| Επαλήθευση | `go test ./internal/store -run Home -count=1 -v` |
| Τελείωσε | Περνούν κενή αρχική, επιβάτης, οδηγός, διπλός ρόλος, πολλά αιτήματα και παλιά κράτηση χωρίς `request_id`. |
| Εκτός | Νέος πίνακας, cache server, OSRM. |

## 2.2 Endpoint αρχικής

**Εξάρτηση:** 2.1.

| | |
|---|---|
| Αρχεία | `internal/api/home_handlers.go`, `internal/api/home_handlers_test.go`, `internal/api/router.go` |
| Πρώτη δοκιμή | `TestHomeFailureNeverReturnsEmptySuccess` — αποτυχία ερωτήματος επιστρέφει `500`. |
| Αλλαγή | `GET /v1/home` με ακριβή συμβόλαια της §3.5. |
| Επαλήθευση | `go test ./internal/api -run Home -count=1 -v` |
| Τελείωσε | Τα τέσσερα JSON fixtures περνούν. Η ανάγνωση λειτουργεί με απενεργοποιημένο OSRM. |
| Εκτός | Αλλαγή παλιών endpoints. |

## 2.3 Αρχική με μία κλήση

**Εξάρτηση:** 2.2.

| | |
|---|---|
| Αρχεία | `app_flutter/lib/data/api.dart`, `app_flutter/lib/data/models.dart`, `app_flutter/lib/ui/home_screen.dart`, `app_flutter/test/ui/home_test.dart` |
| Πρώτη δοκιμή | `homeRefreshMakesExactlyOneDataRequest` — καταγραφή όλων των κλήσεων της αρχικής. |
| Αλλαγή | `api.home()`, μοντέλο `HomeSnapshot`, αφαίρεση του `Future.wait` έξι κλήσεων. |
| Επαλήθευση | `flutter test test/ui/home_test.dart` |
| Τελείωσε | Μία κλήση ανά φόρτωση. Αποτυχία μετά από επιτυχία διατηρεί την προηγούμενη κάρτα. |
| Εκτός | Ιστορικό, αυτόματη φόρτωση χάρτη. |

### Ακριβής συμπεριφορά αποτυχίας

| Προηγούμενα δεδομένα | Αποτέλεσμα ανάγνωσης | Εμφάνιση |
|---|---|---|
| Κανένα | Αναμονή | Ένδειξη φόρτωσης. |
| Κανένα | Σφάλμα | «Δεν ενημερώθηκε» και «Δοκίμασε ξανά». |
| Επιβεβαιωμένη κράτηση | Σφάλμα | Προηγούμενη κάρτα με ώρα τελευταίας ενημέρωσης. |
| Επιβεβαιωμένη κράτηση | Επιτυχής κενή απάντηση | Αφαίρεση της παλιάς κάρτας. |
| Οποιαδήποτε | Αποσύνδεση | Καθαρισμός όλων των δεδομένων χρήστη. |

Η πρώτη έκδοση κρατά το τελευταίο στιγμιότυπο στη μνήμη της συνεδρίας. Μετά από επανεκκίνηση χωρίς δίκτυο εμφανίζει την κατάσταση αποτυχίας. Έτσι περιορίζουμε την αποθήκευση προσωπικών δεδομένων στη συσκευή.

Διατηρούμε τον υπάρχοντα έλεγχο γενιάς αιτήματος στο `app_flutter/lib/ui/home_screen.dart:90`.

## 2.4 Κοινή κάρτα μετακίνησης

**Εξάρτηση:** 2.3.

| | |
|---|---|
| Αρχεία | Νέο `app_flutter/lib/ui/trip_ticket.dart`, `home_screen.dart`, `request_screen.dart`, `trip_screen.dart`, `app_flutter/test/ui/trip_ticket_test.dart` |
| Πρώτη δοκιμή | `ticketShowsCorrectStatusForEachRole` — έλεγχος ελληνικού κειμένου και κύριας ενέργειας για κάθε κατάσταση. |
| Αλλαγή | Κοινή εμφάνιση ημερομηνίας, ώρας, κατάστασης και σημείων. |
| Επαλήθευση | `flutter test test/ui/trip_ticket_test.dart` |
| Τελείωσε | Τα έξι κείμενα κατάστασης συμφωνούν με το συμβόλαιο. Δεν υπάρχει υπερχείλιση στα 320 και 390 px. |
| Εκτός | Νέο σύστημα θεμάτων ή κοινή επιχειρησιακή λογική μέσα στο widget. |

## 2.5 Κοινά πεδία διαδρομής

**Εξάρτηση:** 2.3.

| | |
|---|---|
| Αρχεία | Νέο `app_flutter/lib/ui/journey_fields.dart`, `publish_screen.dart`, `search_screen.dart`, `place_search.dart`, `app_flutter/test/ui/journey_fields_test.dart` |
| Πρώτη δοκιμή | `journeyFieldsPreserveAthensDepartureWindow` — αλλαγή ημερομηνίας και ώρας χωρίς μετατόπιση ημέρας ή ζώνης. |
| Αλλαγή | Κοινά πεδία αφετηρίας, προορισμού, ημερομηνίας και χρονικού παραθύρου. |
| Επαλήθευση | `flutter test test/ui/journey_fields_test.dart` |
| Τελείωσε | Οι δύο φόρμες χρησιμοποιούν τα ίδια πεδία. Τα υπάρχοντα payloads παραμένουν έγκυρα. |
| Εκτός | Ενοποίηση διαφορετικών κανόνων δημοσίευσης και αναζήτησης. |

## 2.6 Ροή οδηγού

**Εξαρτήσεις:** 2.4, 2.5.

| | |
|---|---|
| Αρχεία | `app_flutter/lib/ui/publish_screen.dart`, `driver_setup_screen.dart`, `ask_screen.dart`, `trip_screen.dart`, `app_flutter/test/ui/driver_flow_test.dart` |
| Πρώτη δοκιμή | `driverPublishesAcceptsAndSeesPassenger` — δημοσίευση, αποδοχή και προβολή συμφωνημένης στάσης. |
| Αλλαγή | Οι τρεις οθόνες Ο1–Ο3. Επαναχρησιμοποίηση στοιχείων οχήματος. |
| Επαλήθευση | `flutter test test/ui/driver_flow_test.dart` |
| Τελείωσε | Ο οδηγός ολοκληρώνει τη ροή με τρεις κύριες οθόνες και βλέπει όλους τους επιβάτες. |
| Εκτός | Νέα διαχείριση στόλου, νέα επανάληψη, αλλαγή τιμής. |

Η Ο2 διατηρεί την προθεσμία απάντησης, την παράκαμψη, τις θέσεις και το ποσό που ήδη επιστρέφει το `internal/api/ask_handlers.go:168`.

## 2.7 Ροή επιβάτη

**Εξαρτήσεις:** 2.4, 2.5.

| | |
|---|---|
| Αρχεία | `app_flutter/lib/ui/search_screen.dart`, `request_screen.dart`, `trip_screen.dart`, `app_flutter/test/ui/passenger_flow_test.dart` |
| Πρώτη δοκιμή | `passengerWaitsThenSeesConfirmedSeat` — `open → asking → matched`. |
| Αλλαγή | Οι τρεις οθόνες Ε1–Ε3. Σαφές μήνυμα αναμονής και ακύρωση. |
| Επαλήθευση | `flutter test test/ui/passenger_flow_test.dart` |
| Τελείωσε | Η αναμονή και η επιβεβαίωση διακρίνονται με κείμενο. Η λήξη εμφανίζει δυνατότητα νέας αναζήτησης. |
| Εκτός | Κατάλογος υποψήφιων οδηγών ή νέα φίλτρα αναζήτησης. |

## 2.8 Ίδιο σημείο και ώρα στους δύο ρόλους

**Εξαρτήσεις:** 2.6, 2.7.

| | |
|---|---|
| Αρχεία | `internal/store/trips.go`, `internal/store/home.go`, `app_flutter/lib/data/models.dart`, `app_flutter/lib/ui/trip_screen.dart`, `app_flutter/lib/ui/map/carpool_map.dart` |
| Πρώτη δοκιμή | `TestScheduledPickupMatchesBothParticipants` — διαφορετικά άκρα οδηγού και επιβάτη, δύο επιβάτες και διαφορετικές στάσεις. |
| Αλλαγή | Επαναχρησιμοποίηση του υπολογισμού προγραμματισμένης στάσης. Επιλογή της σωστής στάσης μέσω `mine` ή `passenger_id`. |
| Επαλήθευση | `go test ./internal/store -run 'ScheduledPickup\|TripStops\|Home' -count=1` και `flutter test test/ui/passenger_flow_test.dart test/ui/driver_flow_test.dart` |
| Τελείωσε | Ίδια συμφωνημένη συντεταγμένη και ίδια ώρα για το ίδιο ζεύγος. Ο επιβάτης δεν λαμβάνει ιδιωτικές στάσεις τρίτων. |
| Εκτός | Νέα υπηρεσία πλοήγησης ή υπολογισμού πραγματικής άφιξης. |

## 2.9 Διαδρομές, ολοκλήρωση και «Ξανά»

**Εξαρτήσεις:** 2.6–2.8.

| | |
|---|---|
| Αρχεία | `app_flutter/lib/ui/my_routes_screen.dart`, `home_screen.dart`, `trip_screen.dart`, `app_flutter/lib/main.dart`, `app_flutter/test/ui/journey_history_test.dart` |
| Πρώτη δοκιμή | `completedRideCanBeRequestedAgain` — ολοκλήρωση από δύο χρήστες και δημιουργία νέου αιτήματος. |
| Αλλαγή | Μεταφορά ιστορικού εκτός αρχικής. Χρήση των υπαρχόντων `confirm` και `again`. |
| Επαλήθευση | `flutter test test/ui/journey_history_test.dart` |
| Τελείωσε | Κάθε ενεργή μετακίνηση παραμένει προσβάσιμη. Το «Ξανά» δημιουργεί ανεξάρτητο αίτημα. |
| Εκτός | Μόνιμη συμφωνία ή αυτόματη δέσμευση θέσεων. |

Τα endpoints υπάρχουν ήδη στο `internal/api/router.go:346` και `internal/api/router.go:391`.

---

# 8. Πύλη Φάσης 2

Επαναλαμβάνονται όλες οι εντολές και όλοι οι έλεγχοι της Πύλης 1.

```bash
make check
make test-race
make test-routed
./scripts/e2e.sh
```

Από `app_flutter/`:

```bash
flutter analyze
flutter test
flutter test test/ui/driver_flow_test.dart
flutter test test/ui/passenger_flow_test.dart
flutter test test/ui/home_test.dart
```

## 8.1 Έλεγχος εμφάνισης

| Έλεγχος | Όριο |
|---|---|
| Πλάτος οθόνης | 320, 390 και 430 px χωρίς οριζόντια υπερχείλιση. |
| Μεγέθυνση κειμένου | 100% και 150% χωρίς απώλεια κύριας ενέργειας. |
| Αρχική | Μία κλήση δεδομένων ανά ανανέωση. |
| Οδηγός | Τρεις κύριες οθόνες. |
| Επιβάτης | Τρεις κύριες οθόνες. |
| Αποτυχία δικτύου | Καμία ψευδώς κενή κράτηση. |
| Χάρτης | Φορτώνεται με ενέργεια χρήστη. |
| Σημείο συνάντησης | Ίδια ώρα και σημείο για τους δύο συμμετέχοντες. |

## 8.2 Βίντεο

| Αρχείο | Περιεχόμενο |
|---|---|
| `phase2-driver.mp4` | Προσφορά → αίτημα → συμφωνία. |
| `phase2-passenger.mp4` | Αναζήτηση → αναμονή → επιβεβαίωση. |
| `phase2-network.mp4` | Επιβεβαιωμένη θέση → διακοπή δικτύου → επανασύνδεση. |
| `phase2-completion.mp4` | Επιβεβαίωση ολοκλήρωσης → ιστορικό → ξανά. |

Καταγράφουμε και την παλιά αρχική από το `5cb66e3`, εφόσον η κατασκευή της είναι διαθέσιμη τοπικά.

## 8.3 Έλεγχος δύο δευτερολέπτων

Δείχνουμε τις οθόνες σε πέντε άτομα που δεν γνωρίζουν την εφαρμογή. Κάθε εικόνα παραμένει ορατή για δύο δευτερόλεπτα.

Ρωτάμε:

1. Έχεις θέση ή περιμένεις;
2. Πότε φεύγεις;
3. Πού θα συναντηθείτε;
4. Ποιος πρέπει να απαντήσει;
5. Πώς ακυρώνεις;

Όριο επιτυχίας 4/5 σωστές απαντήσεις ανά βασική κατάσταση. Για την επιβεβαιωμένη θέση και την ακύρωση απαιτούνται 5/5.

Η αυτοματοποιημένη δοκιμή ελέγχει την παρουσία των πληροφοριών. Η ανθρώπινη δοκιμή ελέγχει την κατανόηση. Καταγράφονται χωριστά.

**Πύλη 2:** πράσινες εντολές, τέσσερα βίντεο, μία κλήση αρχικής, τρεις οθόνες ανά ρόλο, μηδέν ψευδώς κενές κρατήσεις και μέτρηση γραμμών. Η κατανόηση από ανθρώπους σημειώνεται ως ανεπιβεβαίωτη μέχρι να υπάρξουν πραγματικές απαντήσεις.

---

# 9. Φάση 4 — Χάρτης αφαίρεσης

**Εκτίμηση:** 8–12 ανθρωποημέρες. Η πραγματική διάρκεια εξαρτάται από τους ενεργούς καλούντες και τις παλιές εγκαταστάσεις.

Η Φάση 4 ξεκινά μετά την τεχνική Πύλη 2.

## 9.1 Σειρά απόσυρσης

1. Σταματά η δημιουργία νέων δεδομένων της λειτουργίας.
2. Αφαιρούνται τα σημεία εισόδου της εφαρμογής.
3. Διατηρούνται η ανάγνωση και η ασφαλής ακύρωση παλιών δεδομένων.
4. Ελέγχονται καλούντες, ενεργές εγγραφές, εργασίες και συμβατότητα.
5. Διαγράφεται ο κώδικας που έχει αποδεδειγμένα αποσυνδεθεί.

**Η απουσία αποτελεσμάτων στο `rg` αποδεικνύει μόνο την απουσία στατικών αναφορών στο εξεταζόμενο repo.** Η οριστική απόσυρση δημόσιου endpoint χρειάζεται επιπλέον στοιχεία χρήσης από τις υποστηριζόμενες εκδόσεις.

### Κωδικοί απόφασης

| Απόφαση | Σημασία |
|---|---|
| Κρατάω | Παραμένει διαθέσιμο και δοκιμασμένο. |
| Πάγωμα | Σταματά η ανάπτυξη ή η δημιουργία νέων δεδομένων. Παραμένει η απαραίτητη συμβατότητα. |
| Διαγραφή | Αφαιρείται αφού περάσουν οι αναφερόμενες προϋποθέσεις. |

---

## 9.2 Πακέτα Go και εργασίες

Οι εντολές εκτελούνται από τη ρίζα του repo. Εξετάζουμε κάθε αποτέλεσμα και διαχωρίζουμε ορισμούς, δοκιμές και πραγματικούς καλούντες.

| Πακέτο ή αρχείο | Ενέργεια | Προϋπόθεση | Έλεγχος |
|---|---|---|---|
| `internal/weekend/` | Πάγωμα → διαγραφή | Καμία ενεργή δημιουργία εβδομαδιαίων αιτημάτων. | `rg -n 'weekend\.|weekendSvc|Weekend:' cmd internal` |
| `internal/api/weekend_handlers.go` | Διαγραφή | Απόσυρση των πέντε endpoints. | `rg -n 'handle.*Weekend' internal cmd` |
| `internal/standing/` | Πάγωμα → διαγραφή | Λήξη ή ασφαλής διαχείριση παλιών συμφωνιών. | `rg -n 'standing\.|Standing:' internal cmd` |
| `internal/api/standing_handlers.go` | Διαγραφή | Καμία νέα έγκριση συμφωνίας. | `rg -n 'handle.*Arrangement|handleRepeatBooking' internal` |
| `internal/asks/offers.go` | Πάγωμα → διαγραφή | Καμία εκκρεμής πρόταση οδηγού. | `rg -n '\.(Offer|Waiting|AcceptOffer|DeclineOffer)\(' internal cmd` |
| `internal/store/offers.go` | Διαγραφή | Κατάργηση όλων των σχετικών αναγνώσεων. | `rg -n 'store\..*Offer|ListOffers' internal cmd` |
| `internal/api/offer_handlers.go` | Διαγραφή | Απόσυρση της αντίστροφης προσφοράς. | `rg -n 'handle.*Offer|handleWaiting' internal` |
| `internal/drives/` | Πάγωμα → διαγραφή | Καμία ενεργή διαδρομή εν κινήσει, κανένα `Nudge`. | `rg -n 'drives\.|driveSvc|\.Drives\b' internal cmd` |
| `internal/api/drive_handlers.go` | Διαγραφή | Καμία νέα έναρξη και ολοκλήρωση των παλιών διαδρομών. | `rg -n 'handle.*Drive|handleHere' internal` |
| `internal/live/` | Πάγωμα → διαγραφή | Καμία νέα αποστολή θέσης. Έλεγχος κοινόχρηστων συνδέσμων. | `rg -n 'live\.|\.Live\b|trip_live_positions' internal cmd` |
| `internal/store/live_map.go` | Διαγραφή | Η νέα αρχική έχει αποσυνδεθεί. | `rg -n 'LiveMap|liveMap' internal app_flutter/lib app` |
| `internal/api/live_handlers.go` | Διαγραφή | Έχουν αποσυρθεί οι ενέργειες θέσης. | `rg -n 'handleLive|handlePutPosition|handleStopPosition' internal` |
| `internal/api/live_map_handlers.go` | Διαγραφή | Μηδέν καλούντες χάρτη αρχικής. | `rg -n 'handleLiveMap|/live/map' internal app_flutter app` |
| `internal/ws/` | Πάγωμα → διαγραφή | Τα μηνύματα λειτουργούν χωρίς socket σε όλες τις επιλεγμένες ροές. | `rg -n 'ws\.|\.Hub\b|NewHub' internal cmd` |
| `internal/api/ws_handler.go` | Διαγραφή | Μηδέν ενεργοί καλούντες socket. | `rg -n 'handleTripSocket|/socket' internal app_flutter app` |
| `internal/asks/alternatives.go` | Κρατάω προσωρινά | Έλεγχος της ανεξάρτητης λειτουργίας εναλλακτικών αναχωρήσεων. | `rg -n 'Alternatives\(|/alternatives' internal app_flutter app` |
| `internal/vehicles/` | Κρατάω | Η προσφορά εξακολουθεί να χρειάζεται στοιχεία οχήματος. | `rg -n 'vehicles\.|Vehicles:' internal cmd` |
| `internal/tolls/` | Κρατάω | Παραμένει ο υπάρχων υπολογισμός συνεισφοράς. | `rg -n 'tolls\.|Tolls:' internal cmd` |
| `internal/api/estimate_handlers.go` | Κρατάω | Η τιμολόγηση παραμένει ενεργή. | `rg -n 'handleEstimate|/estimates' internal app_flutter app` |
| `internal/outbox/` | Κρατάω | Απαραίτητο για αξιόπιστη αποστολή. | `rg -n 'outbox\.' internal cmd` |
| `internal/jobs/materializer.go` | Κρατάω | Δημιουργεί πραγματικές αναχωρήσεις. | `rg -n 'NewMaterializer|materializer.Run' cmd internal` |
| `internal/jobs/expire.go` | Κρατάω | Λήξη ανοικτών αιτημάτων. | `rg -n 'RequestSweeper|requestSweeper' cmd internal` |
| `internal/jobs/reconcile.go` | Κρατάω | Επαναφορά αναζήτησης όταν χαθεί συμβάν. | `rg -n 'NewReconciler|reconciler' cmd internal` |
| `internal/jobs/janitor.go` | Κρατάω | Απαραίτητος καθαρισμός παλιών δεδομένων. | `rg -n 'NewJanitor|janitor' cmd internal` |

Οι εργασίες `drive nudger` και `weekend plans` δημιουργούνται στο `cmd/api/main.go:189` και `cmd/api/main.go:197`.

### Κρίσιμη εξάρτηση

Η αφαίρεση του `internal/live/` δεν επιτρέπει αυτόματη διαγραφή κάθε αναφοράς στον πίνακα `trip_live_positions`.

Η ακύρωση κράτησης καθαρίζει την παλιά θέση στο `internal/bookings/bookings.go:151`. Αυτός ο καθαρισμός παραμένει όσο υπάρχουν σχετικά δεδομένα.

---

## 9.3 Τα 24 υποψήφια HTTP endpoints

Οι διαδρομές παρακάτω έχουν πρόθεμα `/v1`.

| # | Endpoint | Ενέργεια | Προϋπόθεση | Έλεγχος καλούντων |
|---:|---|---|---|---|
| 1 | `POST /weekend-plans` | Πάγωμα | Διακοπή νέων σχεδίων. | `rg -n 'weekend-plans' app app_flutter scripts` |
| 2 | `GET /weekend-plans` | Διαγραφή | Καμία υποστηριζόμενη οθόνη. | `rg -n 'weekend-plans' app app_flutter scripts` |
| 3 | `DELETE /weekend-plans/{id}` | Πάγωμα | Διατήρηση μέχρι να λήξουν τα ενεργά σχέδια. | `rg -n 'weekend-plans' app app_flutter scripts` |
| 4 | `POST /weekend-plans/{id}/this-week` | Πάγωμα | Διακοπή νέων εβδομαδιαίων αιτημάτων. | `rg -n 'this-week' app app_flutter scripts` |
| 5 | `POST /weekend-plans/{id}/keep` | Πάγωμα | Καμία ανανέωση σχεδίου. | `rg -n 'weekend-plans|/keep' app app_flutter scripts` |
| 6 | `POST /bookings/{id}/repeat` | Πάγωμα | Λειτουργεί το ανεξάρτητο `again`. | `rg -n '/repeat' app app_flutter scripts` |
| 7 | `GET /arrangements` | Διαγραφή | Καμία ενεργή συμφωνία που χρειάζεται προβολή. | `rg -n 'arrangements' app app_flutter scripts` |
| 8 | `POST /arrangements/{id}/approve` | Πάγωμα | Σταματά η δημιουργία δεσμευμένων κρατήσεων. | `rg -n 'arrangements|/approve' app app_flutter scripts` |
| 9 | `POST /arrangements/{id}/decline` | Πάγωμα | Διαχείριση παλιών εκκρεμοτήτων. | `rg -n 'arrangements' app app_flutter scripts` |
| 10 | `DELETE /arrangements/{id}` | Πάγωμα | Διατήρηση δυνατότητας ακύρωσης. | `rg -n 'arrangements' app app_flutter scripts` |
| 11 | `GET /offers` | Διαγραφή | Καμία εκκρεμής προσφορά. | `rg -n '/offers' app app_flutter scripts` |
| 12 | `POST /offers/{id}/accept` | Πάγωμα | Ολοκλήρωση ή λήξη παλιών προσφορών. | `rg -n '/offers' app app_flutter scripts` |
| 13 | `POST /offers/{id}/decline` | Πάγωμα | Διαχείριση παλιών προσφορών. | `rg -n '/offers' app app_flutter scripts` |
| 14 | `GET /trips/{id}/waiting` | Διαγραφή | Απουσία οθόνης αντίστροφης προσφοράς. | `rg -n '/waiting' app app_flutter scripts` |
| 15 | `POST /trips/{id}/offers` | Πάγωμα | Σταματά η δημιουργία αντίστροφων προτάσεων. | `rg -n '/offers' app app_flutter scripts` |
| 16 | `GET /live/map` | Διαγραφή | Επιτυχής νέα αρχική. | `rg -n '/live/map|liveMap\(' app app_flutter scripts` |
| 17 | `POST /trips/{id}/drive` | Πάγωμα | Καμία νέα διαδρομή εν κινήσει. | `rg -n '/drive|startDrive' app app_flutter scripts` |
| 18 | `PATCH /trips/{id}/drive` | Πάγωμα | Λήξη ενεργών διαδρομών εν κινήσει. | `rg -n 'adjustDrive|/drive' app app_flutter scripts` |
| 19 | `POST /trips/{id}/drive/end` | Πάγωμα | Διατήρηση τερματισμού παλιών διαδρομών. | `rg -n 'endDrive|/drive/end' app app_flutter scripts` |
| 20 | `POST /trips/{id}/here` | Διαγραφή | Καμία ενεργή λειτουργία άφιξης. | `rg -n '/here' app app_flutter scripts` |
| 21 | `GET /trips/{id}/live` | Διαγραφή | Έλεγχος ενεργών συνδέσμων κοινοποίησης. | `rg -n '/live|liveState' app app_flutter scripts` |
| 22 | `PUT /trips/{id}/position` | Πάγωμα | Τερματισμός αποστολής θέσεων. | `rg -n '/position|putPosition' app app_flutter scripts` |
| 23 | `DELETE /trips/{id}/position` | Πάγωμα | Διατήρηση διακοπής και καθαρισμού παλιών θέσεων. | `rg -n '/position|stopPosition' app app_flutter scripts` |
| 24 | `GET /trips/{id}/socket` | Διαγραφή | Δοκιμασμένα μηνύματα μέσω REST. | `rg -n '/socket|WebSocket' app app_flutter scripts` |

Πηγές `internal/api/router.go:336`, `:356`, `:368`, `:377`, `:397`, `:405`, `:408`, `:414`.

### Endpoints που προστατεύονται

| Endpoint | Λόγος |
|---|---|
| `POST /v1/bookings/{id}/again` | Ανεξάρτητη επανάληψη μετακίνησης. |
| `GET /v1/requests/{id}/alternatives` | Ξεχωριστή λειτουργία από την αυτόματη δημιουργία εναλλακτικών ημερών. |
| `GET /v1/trips/upcoming`, `/past` | Πλήρης λίστα και ιστορικό. |
| `GET`, `POST /v1/trips/{id}/messages` | Επικοινωνία συμμετεχόντων. |
| `POST /v1/trips/{id}/confirm` | Αξιόπιστη ολοκλήρωση. |
| `DELETE /v1/bookings/{id}` | Ακύρωση συγκεκριμένης κράτησης. |
| `DELETE /v1/trips/{id}` | Ακύρωση ολόκληρης διαδρομής. |
| `POST /v1/routes/preview` | Επιλογή πραγματικής διαδρομής οδηγού. |
| `PUT /v1/me/push-token` | Εγγραφή συσκευής. |
| `GET /v1/asks/{id}` | Ασφαλές άνοιγμα αιτήματος οδηγού. |

Η απόσυρση του `/repeat` και η διατήρηση του `/again` είναι διαφορετικές αποφάσεις.

Πηγές `internal/api/router.go:346`, `internal/api/router.go:368`, `internal/asks/again.go:21`.

---

## 9.4 Flutter και Expo

| Αρχείο ή περιοχή | Ενέργεια | Προϋπόθεση | Έλεγχος |
|---|---|---|---|
| `ui/home_screen.dart` | Κρατάω | Χρησιμοποιεί αποκλειστικά `api.home()`. | `rg -n '_soft|liveMap|pastTrips' app_flutter/lib/ui/home_screen.dart` |
| `ui/request_screen.dart` | Κρατάω | Η αναμονή χρησιμοποιεί ακριβές `request_id`. | `rg -n 'upcomingTrips|myRequests' app_flutter/lib/ui/request_screen.dart` |
| `ui/publish_screen.dart` | Κρατάω | Κοινά πεδία και κανόνες οδηγού. | `rg -n 'PublishScreen' app_flutter/lib` |
| `ui/search_screen.dart` | Κρατάω | Κοινά πεδία και κανόνες επιβάτη. | `rg -n 'SearchScreen' app_flutter/lib` |
| `ui/ask_screen.dart` | Κρατάω | Άμεση απάντηση από ειδοποίηση. | `rg -n 'AskScreen' app_flutter/lib` |
| `ui/trip_screen.dart` | Κρατάω | Διατηρεί συνάντηση, μηνύματα, ακύρωση και ολοκλήρωση. | `rg -n 'TripScreen' app_flutter/lib` |
| `ui/my_routes_screen.dart` | Κρατάω | Περιλαμβάνει όλες τις ενεργές διαδρομές και το ιστορικό. | `rg -n 'MyRoutesScreen' app_flutter/lib` |
| `ui/driver_setup_screen.dart` | Κρατάω | Χρήση στην πρώτη δημοσίευση. | `rg -n 'DriverSetupScreen' app_flutter/lib` |
| `ui/map/carpool_map.dart` | Κρατάω | Παραμένει χάρτης σημείου και διαδρομής. | `rg -n 'CarpoolMap' app_flutter/lib` |
| `ui/trip_chat.dart` | Κρατάω | Επικοινωνία συμμετεχόντων. | `rg -n 'TripChat' app_flutter/lib` |
| `platform/drive_tracker.dart` | Διαγραφή | Καμία νέα αποστολή θέσης και ασφαλής διακοπή παλιών εργασιών. | `rg -n 'DriveTracker|drive_tracker' app_flutter` |
| `data/api.dart` μέθοδοι live | Διαγραφή | Καμία κλήση από Flutter. | `rg -n 'liveMap|putPosition|stopPosition|startDrive|endDrive' app_flutter` |
| `data/models.dart` μοντέλα live | Διαγραφή | Απουσία καλούντων και fixtures ενεργού προϊόντος. | `rg -n 'LiveState|LivePosition' app_flutter` |
| `app/app/weekend/new.tsx` | Πάγωμα | Μαζί με ολόκληρο το Expo. | `rg -n 'weekend/new' app` |
| `app/src/drive/` | Πάγωμα | Μαζί με ολόκληρο το Expo. | `rg -n 'src/drive|drive/tracking' app` |
| `app/modules/drive-detect/` | Πάγωμα | Έλεγχος εγγενών εξαρτήσεων κατασκευής. | `rg -n 'drive-detect|DriveDetect' app` |
| `app/app/`, `app/src/` | Πάγωμα → διαγραφή | Flutter αποδεδειγμένο και API ανεξάρτητο από Expo web. | `rg -n 'app/app|app/src|expo export|npm ci' Dockerfile Makefile .github scripts` |
| `internal/api/web.go` | Πάγωμα | Έλεγχος δημόσιων συνδέσμων και ανεξάρτητων σελίδων. | `rg -n 'handleWeb|webDir|WebDir|index.html' internal cmd` |
| `app_flutter/lib/platform/push.dart` | Κρατάω | Ο πάροχος παραμένει λειτουργικός. | `rg -n 'Expo|easProjectId|PushToken' app_flutter/lib` |

Το Flutter αναφέρεται στον tracker και από το `app_flutter/lib/main.dart:168` και `:232`. Η αφαίρεση χρειάζεται έλεγχο του κύκλου ζωής εφαρμογής, των εγγενών δικαιωμάτων και των εξαρτήσεων κατασκευής.

---

## 9.5 Migrations

**Κρατάμε και τα 47 ιστορικά migrations.**

Ο παρακάτω πίνακας αφορά τη χρήση των δεδομένων τους από τον ενεργό κώδικα.

| Migration | Ενέργεια | Προϋπόθεση | Έλεγχος |
|---|---|---|---|
| `00001_init.sql` | Κρατάω | Βασικός κορμός κρατήσεων. | `rg -n 'ride_requests|bookings|trip_occurrences' internal` |
| `00004_standing_arrangements.sql` | Πάγωμα εγγραφών | Καμία νέα συμφωνία. Ανάγνωση παλιών κρατήσεων με `NULL request_id`. | `rg -n 'standing_arrangements|arrangement_id' internal cmd` |
| `00029_live_asks.sql` | Κρατάω | Ο δείκτης εξυπηρετεί τις εκκρεμείς προτάσεις του matcher. | `rg -n 'asks_occurrence_live|expires_at' internal/asks internal/match` |
| `00033_live_positions.sql` | Πάγωμα εγγραφών | Διακοπή αποστολής θέσεων. | `rg -n 'trip_live_positions' internal cmd` |
| `00037_drives.sql` | Πάγωμα εγγραφών | Καμία νέα έναρξη drive. | `rg -n 'drive_set_at|drive_ended_at' internal cmd` |
| `00038_offers_until.sql` | Πάγωμα εγγραφών | Τερματισμός drive offers. | `rg -n 'offers_until' internal cmd` |
| `00039_drive_detour.sql` | Πάγωμα εγγραφών | Επιβεβαίωση ότι ο κανονικός matcher διατηρεί τον υπολογισμό παράκαμψης. | `rg -n 'drive_detour|detour_min' internal` |
| `00040_moving_drive.sql` | Πάγωμα εγγραφών | Καμία ενημέρωση εν κινήσει. | `rg -n 'DriveFrom|DriveReady|drive_position' internal` |
| `00041_request_missed.sql` | Κρατάω | Έλεγχος χρήσης από τον matcher και τις αιτίες αποτυχίας. | `rg -n 'missed' internal/asks internal/store internal/jobs` |
| `00042_request_alternative.sql` | Πάγωμα νέων εναλλακτικών ημερών | Διατήρηση ακύρωσης αδελφών αιτημάτων στις παλιές ομάδες. | `rg -n 'alternative_of|AlternativeOf' internal app_flutter app` |
| `00043_missed_reasons.sql` | Κρατάω | Διατήρηση υφιστάμενων αιτιών αποτυχίας. | `rg -n 'missed|reason' internal/asks internal/store` |
| `00045_weekend_plans.sql` | Πάγωμα εγγραφών | Διακοπή παραγωγής εβδομαδιαίων αιτημάτων. | `rg -n 'weekend_plan_id|weekend_plans|offered_by' internal cmd` |
| `00046_trip_shares.sql` | Κρατάω | Έλεγχος συμβατότητας υπαρχόντων συνδέσμων. | `rg -n 'trip_shares|TripShare' internal cmd` |
| `00047_route_via.sql` | Κρατάω | Τα υπάρχοντα δρομολόγια πρέπει να συνεχίσουν να διαβάζονται. | `rg -n 'route_via|via_points' internal` |
| Υπόλοιπα 33 migrations | Κρατάω | Παραμένουν στο ιστορικό εγκατάστασης. | `git diff 5cb66e3 -- internal/store/migrations` |

Ιδιαίτερη προσοχή στο `00004_standing_arrangements.sql:89`. Το migration χαρακτηρίζει την αναστροφή του καταστροφική για υπάρχουσες κρατήσεις.

Το `00029_live_asks.sql:17` αφορά δείκτη ενεργών προτάσεων. Η λέξη `live` στο όνομα μπορεί να παραπλανήσει τον worker.

---

# 10. Βήματα Φάσης 4

## 4.1 Καταγραφή εξαρτήσεων και πάγωμα Expo

**Εξάρτηση:** τεχνική Πύλη 2.

| | |
|---|---|
| Αρχεία | Νέο `docs/removal-ledger.md`, έλεγχος `Dockerfile`, `.github/workflows/`, `app/`, `app_flutter/` |
| Πρώτη δοκιμή | `TestScheduledFlowWithoutExpoClient` — ολόκληρο E2E με αποκλειστικό πελάτη Flutter. |
| Αλλαγή | Καταγραφή των 24 endpoints, εργασιών και ενεργών καλούντων. Πάγωμα ανάπτυξης Expo. |
| Επαλήθευση | `./scripts/e2e.sh` και `git diff --stat 5cb66e3 -- app` |
| Τελείωσε | Κάθε στοιχείο του χάρτη έχει κατάσταση, καλούντες και προϋπόθεση απόσυρσης. |
| Εκτός | Διαγραφή πελάτη ή ιστορικού. |

## 4.2 Πάγωμα δημιουργίας επαναλαμβανόμενων σχεδίων

**Εξάρτηση:** 4.1.

| | |
|---|---|
| Αρχεία | `cmd/api/main.go`, `internal/api/weekend_handlers.go`, `internal/api/standing_handlers.go`, `internal/weekend/weekend.go`, `internal/standing/standing.go` |
| Πρώτη δοκιμή | `TestFrozenPlansDoNotCreateNewRequests` — δύο εκτελέσεις της εργασίας δεν δημιουργούν νέα αιτήματα. |
| Αλλαγή | Διακοπή νέων σχεδίων, νέων συμφωνιών και αυτόματης παραγωγής δεδομένων. |
| Επαλήθευση | `go test ./internal/weekend ./internal/standing ./internal/api -count=1` |
| Τελείωσε | Μηδέν νέες εγγραφές από παγωμένες λειτουργίες. Παλιές κρατήσεις παραμένουν αναγνώσιμες και ακυρώσιμες. |
| Εκτός | Διαγραφή πινάκων και ακύρωση υφιστάμενων κρατήσεων. |

Η απόρριψη νέας δημιουργίας από παλιό πελάτη επιστρέφει ελεγχόμενο `410 Gone` με `error.code = "feature_retired"` όταν έχει εγκριθεί η απόσυρση της λειτουργίας.

## 4.3 Πάγωμα αντίστροφων προσφορών και εναλλακτικών ημερών

**Εξάρτηση:** 4.2.

| | |
|---|---|
| Αρχεία | `internal/api/offer_handlers.go`, `internal/asks/offers.go`, `internal/api/request_handlers.go`, `internal/asks/accept.go` μόνο εάν χρειάζεται για συμβατότητα |
| Πρώτη δοκιμή | `TestFrozenOffersPreserveScheduledMatching` — το κανονικό αίτημα παράγει μία πρόταση και μία κράτηση. |
| Αλλαγή | Διακοπή νέων προτάσεων τύπου `offered_by = 'driver'` και νέων συνδεδεμένων ημερών μέσω `alternative_of`. |
| Επαλήθευση | `go test ./internal/asks ./internal/api ./internal/bookings -count=1` |
| Τελείωσε | Η βασική αποδοχή λειτουργεί. Οι παλιές εναλλακτικές ακυρώνονται σωστά όταν γίνει κράτηση. |
| Εκτός | Αφαίρεση `GET /requests/{id}/alternatives` χωρίς ξεχωριστή απόδειξη. |

Η αποδοχή αποσύρει σήμερα τα υπόλοιπα συνδεδεμένα αιτήματα στο `internal/asks/accept.go:490`.

## 4.4 Πάγωμα ζωντανής διαδρομής

**Εξάρτηση:** 4.1.

| | |
|---|---|
| Αρχεία | `cmd/api/main.go`, `internal/api/drive_handlers.go`, `internal/api/live_handlers.go`, `internal/drives/`, `internal/live/` |
| Πρώτη δοκιμή | `TestFrozenDriveAllowsExistingDriveToEnd` — απαγόρευση νέας έναρξης με δυνατότητα τερματισμού υπάρχουσας. |
| Αλλαγή | Διακοπή νέων εκκινήσεων, υπενθυμίσεων drive και νέας αποστολής θέσεων. |
| Επαλήθευση | `go test ./internal/drives ./internal/live ./internal/api ./internal/match -count=1` |
| Τελείωσε | Καμία νέα ζωντανή διαδρομή. Ο τερματισμός, η ανάκληση θέσης και η προγραμματισμένη κράτηση λειτουργούν. |
| Εκτός | Αλλαγή του matcher προγραμματισμένης διαδρομής. |

## 4.5 Αφαίρεση tracker από Flutter

**Εξάρτηση:** 4.4.

| | |
|---|---|
| Αρχεία | `app_flutter/lib/main.dart`, `ui/trip_screen.dart`, `ui/home_screen.dart`, `data/api.dart`, `data/models.dart`, `platform/drive_tracker.dart`, σχετικά tests και εξαρτήσεις κατασκευής |
| Πρώτη δοκιμή | `scheduledTripNeedsNoBackgroundTracking` — δημοσίευση, επιβεβαίωση και συνάντηση χωρίς άδεια παρακολούθησης παρασκηνίου. |
| Αλλαγή | Αφαίρεση ενεργειών drive, αποστολής θέσης και αντίστοιχου tracker. |
| Επαλήθευση | `flutter analyze` και `flutter test` |
| Τελείωσε | Το Flutter εκτελεί την πλήρη ροή χωρίς αποστολή θέσης παρασκηνίου. Ο χάρτης συμφωνημένου σημείου λειτουργεί. |
| Εκτός | Αφαίρεση χάρτη ή αναζήτησης σημείου. |

Πριν αφαιρεθεί εγγενής εξάρτηση, ελέγχονται `pubspec.yaml`, Android manifest και iOS configuration για άλλους χρήστες της.

## 4.6 Αφαίρεση αποσυνδεδεμένων HTTP endpoints

**Εξαρτήσεις:** 4.2–4.5.

| | |
|---|---|
| Αρχεία | `internal/api/router.go`, αντίστοιχοι handlers, `cmd/api/main.go`, δοκιμές HTTP |
| Πρώτη δοκιμή | `TestRetiredRoutesAndCoreRoutes` — οι εγκεκριμένες αποσυρμένες διαδρομές απουσιάζουν και λειτουργούν όλες οι προστατευμένες. |
| Αλλαγή | Αφαίρεση μόνο των εγκεκριμένων δηλώσεων του πίνακα §9.3. |
| Επαλήθευση | `go test ./internal/api -count=1` και `./scripts/e2e.sh` |
| Τελείωσε | Κάθε ένα από τα 24 endpoints έχει τεκμηριωμένο αποτέλεσμα «διαγράφηκε» ή «παραμένει παγωμένο λόγω συγκεκριμένου καλούντα». |
| Εκτός | Μαζική διαγραφή διαδρομών από τον router. |

Αν χρειάζεται περισσότερη από μία ημέρα, χωρίζεται σε `4.6a` σχέδια, `4.6b` προσφορές και `4.6c` ζωντανές λειτουργίες. Κάθε υποβήμα περνά τις ίδιες δοκιμές.

## 4.7 Ανεξάρτητη κατασκευή του Go API

**Εξάρτηση:** 4.1.

| | |
|---|---|
| Αρχεία | `Dockerfile`, `.github/workflows/deploy-api.yml`, `internal/api/web.go`, `cmd/api/main.go` όπου απαιτείται |
| Πρώτη δοκιμή | `TestAPIBuildWithoutExpoBundle` — η εικόνα κατασκευάζεται χωρίς `app/` και εξυπηρετεί τα βασικά endpoints. |
| Αλλαγή | Αφαίρεση υποχρεωτικής κατασκευής Expo από την εικόνα API. Διατήρηση αναγκαίων δημόσιων σελίδων και συνδέσμων. |
| Επαλήθευση | `docker build -t carpool-api:phase4 .` και `go test ./internal/api -count=1` |
| Τελείωσε | Η εικόνα API κατασκευάζεται σε καθαρό περιβάλλον χωρίς εγκατάσταση Expo. Οι υποστηριζόμενοι δημόσιοι σύνδεσμοι περνούν. |
| Εκτός | Νέα διαδικτυακή εφαρμογή ή εγκατάσταση παραγωγής. |

Αν κάποιος ενεργός δημόσιος σύνδεσμος απαιτεί ολόκληρο το Expo web, η αντίστοιχη εξάρτηση παραμένει παγωμένη μέχρι να υπάρξει απόφαση απόσυρσης.

## 4.8 Αφαίρεση αποσυνδεδεμένων πακέτων

**Εξάρτηση:** 4.6.

| | |
|---|---|
| Αρχεία | Εγκεκριμένα πακέτα της §9.2, `cmd/api/main.go`, `go.mod`, `go.sum` όπου υπάρχει πραγματική αλλαγή εξάρτησης |
| Πρώτη δοκιμή | `TestScheduledBookingWithoutRetiredServices` — εκτέλεση διαδρομής με αποσυνδεδεμένες προαιρετικές υπηρεσίες. |
| Αλλαγή | Αφαίρεση πακέτων χωρίς καλούντες και των αποκλειστικών εξαρτήσεών τους. |
| Επαλήθευση | `go list -deps ./cmd/api`, `make check`, `make test-race` |
| Τελείωσε | Κάθε διαγραμμένο πακέτο απουσιάζει από τις εξαρτήσεις του API και οι δοκιμές περνούν. |
| Εκτός | Αναδιάρθρωση των `asks`, `store`, `match` για αισθητικούς λόγους. |

Η αφαίρεση χωρίζεται ανά λειτουργία όταν υπερβαίνει τη μία ημέρα.

## 4.9 Απόσυρση Expo client

**Εξαρτήσεις:** 4.5, 4.7, κάλυψη υποστηριζόμενων συσκευών.

| | |
|---|---|
| Αρχεία | `app/`, σχετικές εργασίες `.github/workflows/`, αναφορές κατασκευής και δοκιμών Expo |
| Πρώτη δοκιμή | `test_flutter_only_build` — καθαρή κατασκευή API και Flutter χωρίς διαθέσιμο κατάλογο `app/`. |
| Αλλαγή | Αφαίρεση του παλιού πελάτη μετά την απόδειξη ότι δεν απαιτείται για διανομή και δημόσιους συνδέσμους. |
| Επαλήθευση | `make check`, `flutter analyze`, `flutter test`, `docker build -t carpool-api:flutter-only .` |
| Τελείωσε | Καθαρή κατασκευή από νέο checkout και επιτυχής ροή Flutter σε κάθε υποστηριζόμενη πλατφόρμα. |
| Εκτός | Αφαίρεση Expo Push API από το Flutter ή διαγραφή ιστορικού Git. |

Αν λείπει η απόδειξη διανομής, το Expo μένει παγωμένο. Η αναφορά ξεχωρίζει τη μείωση ενεργού κώδικα από τη φυσική διαγραφή αρχείων.

## 4.10 Δοκιμή εγκατάστασης και ανάκτησης

**Εξαρτήσεις:** 4.6–4.9.

| | |
|---|---|
| Αρχεία | `scripts/e2e.sh`, `scripts/restore-drill.sh` μόνο αν βρεθεί συγκεκριμένη ασυμβατότητα, `docs/removal-ledger.md` |
| Πρώτη δοκιμή | `TestRestoredLegacyBookingsRemainReadable` — ανάγνωση παλιών κρατήσεων και κράτησης χωρίς `request_id` μετά την επαναφορά. |
| Αλλαγή | Δοκιμή καθαρής εγκατάστασης και επαναφοράς συνθετικού αντιγράφου που δημιουργήθηκε πριν από την απόσυρση. |
| Επαλήθευση | `COMPOSE_FILE=docker-compose.dev.yml ./scripts/restore-drill.sh "$SYNTHETIC_DUMP"` |
| Τελείωσε | Τα δεδομένα επανέρχονται, λειτουργούν τα χωρικά ευρετήρια και διαβάζονται οι παλιές κρατήσεις. |
| Εκτός | Επαναφορά παραγωγικής βάσης ή αλλαγή ιστορικών migrations. |

Το `scripts/restore-drill.sh:22` διαγράφει και δημιουργεί ξανά τη βάση δοκιμαστικής επαναφοράς. Η εκτέλεση απαιτεί αποκλειστικά απομονωμένο περιβάλλον και συγκεκριμένη αναλώσιμη βάση.

---

# 11. Πύλη Φάσης 4

## 11.1 Εντολές τελικής επαλήθευσης

```bash
make check
make test-race
make test-routed
./scripts/e2e.sh
psql "$DSN" -v ON_ERROR_STOP=1 -f scripts/check-booking-invariants.sql
docker build -t carpool-api:phase4 .
COMPOSE_FILE=docker-compose.dev.yml ./scripts/restore-drill.sh "$SYNTHETIC_DUMP"
git diff --check 5cb66e3
git diff --exit-code 5cb66e3 -- internal/store/migrations
```

Από `app_flutter/`:

```bash
flutter analyze
flutter test
flutter build apk --debug --dart-define=API_URL="$TEST_API_URL"
```

Για την υποστηριζόμενη πλατφόρμα iOS χρειάζεται αντίστοιχη καθαρή κατασκευή σε macOS.

## 11.2 Τελικός πίνακας αποδείξεων

| Έλεγχος | Κριτήριο |
|---|---|
| HTTP endpoints | 24 καταγεγραμμένες αποφάσεις. |
| Δημιουργία δεδομένων παγωμένων λειτουργιών | 0 νέες εγγραφές. |
| Ενεργές κρατήσεις | 0 ασυνέπειες. |
| Παλιές κρατήσεις | Επιτυχής ανάγνωση και επιτρεπόμενη ακύρωση. |
| Ιστορικά migrations | 0 τροποποιήσεις. |
| Ανάκτηση | Επιτυχής δοκιμαστική επαναφορά. |
| Flutter | Καθαρή κατασκευή χωρίς εξάρτηση από τον παλιό πελάτη. |
| Ειδοποιήσεις | Επιτυχής πραγματική παράδοση και σωστή πλοήγηση. |
| Γραμμές | Αναφορά πριν και μετά ανά περιοχή. |

## 11.3 Βίντεο

| Αρχείο | Απόδειξη |
|---|---|
| `phase4-scheduled-flow.mp4` | Η πλήρης κράτηση λειτουργεί μετά τις αφαιρέσεις. |
| `phase4-no-tracking.mp4` | Προβολή του σημείου χωρίς ζωντανή παρακολούθηση. |
| `phase4-restored-booking.mp4` | Η επαναφερμένη παλιά κράτηση ανοίγει στο Flutter. |

Κάθε δοκιμή τερματίζει τους εξομοιωτές και τους προσομοιωτές που ξεκίνησε.

---

# 12. Μέτρηση πριν και μετά

Η παρακάτω εντολή χρησιμοποιεί την ίδια μέθοδο με την επαληθευμένη αρχική καταμέτρηση.

Εκτελείται μετά το τελευταίο commit κάθε φάσης.

```bash
python3 - <<'PY'
import re
import subprocess

def git(*args):
    return subprocess.check_output(["git", *args])

patterns = {
    "Go": r"(internal|cmd)/.*\.go",
    "Expo": r"app/(app|src)/.*\.tsx?",
    "Flutter": r"app_flutter/lib/.*\.dart",
    "SQL": r"internal/store/migrations/.*\.sql",
}

excluded = re.compile(r"_test\.go|/__tests__/|\.(test|spec)\.")

for revision in ["5cb66e3", "HEAD"]:
    files = git(
        "ls-tree", "-r", "--name-only", revision
    ).decode().splitlines()

    print(revision)
    total = 0

    for name, pattern in patterns.items():
        selected = [
            path for path in files
            if re.fullmatch(pattern, path)
            and not excluded.search(path)
        ]

        lines = sum(
            len(git("show", f"{revision}:{path}").splitlines())
            for path in selected
        )

        total += lines
        print(f"{name:10} {len(selected):5} {lines:8}")

    print(f"{'Total':10} {'':5} {total:8}")
PY
```

## Υποχρεωτική αναφορά orchestrator

| Περιοχή | `5cb66e3` | Μετά Φ1 | Μετά Φ2 | Μετά Φ4 |
|---|---:|---:|---:|---:|
| Go | 29.907 | — | — | — |
| Expo | 17.089 | — | — | — |
| Flutter | 7.934 | — | — | — |
| SQL | 2.426 | — | — | — |
| **Σύνολο** | **57.356** | — | — | — |
| **Go + Flutter** | **37.841** | — | — | — |

Οι παύλες συμπληρώνονται μόνο με πραγματικές μετρήσεις.

Αν ο orchestrator μεταφέρει αρχεία εκτός των μετρούμενων καταλόγων, καταγράφει χωριστά τις μεταφερμένες γραμμές. Η μετακίνηση αρχείου δεν προσμετράται ως κατάργηση κώδικα.

---

# 13. Κατανομή εργασίας στους workers

## 13.1 Κύματα εκτέλεσης

| Κύμα | Worker A | Worker B | Worker C |
|---|---|---|---|
| 1 | 1.1 Περιβάλλον | Ανάγνωση συμβολαίων | Αρχικά E2E fixtures |
| 2 | 1.2 Κατάσταση | 1.5 Payloads | 1.7 Token |
| 3 | 1.3 Endpoint | Έλεγχος dispatcher | Δοκιμές συνεδρίας |
| 4 | 1.4 Αναμονή | 1.6 Push | 1.8 Αποσύνδεση μετά την ενοποίηση push |
| 5 | 1.9 Ίχνος | Έλεγχοι βάσης | Βίντεο Φ1 |
| 6 | 2.1–2.2 Home API | 2.5 Κοινά πεδία | Fixtures καταστάσεων |
| 7 | 2.3–2.4 Αρχική | 2.6 Οδηγός | 2.7 Επιβάτης |
| 8 | 2.8 Στάσεις | 2.9 Ιστορικό | Έλεγχοι και βίντεο |
| 9 | 4.1–4.3 Πάγωμα σχεδίων | 4.4–4.5 Ζωντανές λειτουργίες | 4.7 Κατασκευή API |
| 10 | 4.6 Endpoints | 4.8 Πακέτα | Έλεγχος παλιών δεδομένων |
| 11 | 4.9 Expo | 4.10 Ανάκτηση | Τελική επαλήθευση |

Τα κύματα περιγράφουν εφικτή κατανομή. Οι εξαρτήσεις των αριθμημένων βημάτων έχουν προτεραιότητα.

### Ιδιοκτησία κοινών αρχείων

| Αρχείο | Υπεύθυνος |
|---|---|
| `internal/api/router.go` | Ένας worker API ανά κύμα. |
| `cmd/api/main.go` | Orchestrator στην ενοποίηση. |
| `app_flutter/lib/main.dart` | Ένας worker πλοήγησης. |
| `app_flutter/lib/data/api.dart` | Ένας worker συμβολαίων Flutter. |
| `app_flutter/lib/data/models.dart` | Ίδιος worker συμβολαίων. |
| `app_flutter/lib/ui/trip_screen.dart` | Ένας worker κοινής οθόνης. |

Οι workers οδηγού και επιβάτη παραδίδουν τις αλλαγές κοινής οθόνης στον ίδιο υπεύθυνο. Αποφεύγονται δύο ανεξάρτητες υλοποιήσεις του `TripScreen`.

## 13.2 Πρότυπο ανάθεσης

```text
Step: 1.4
Base: integrated result of step 1.3

Goal:
Resolve the passenger request by exact request ID.

Allowed files:
- app_flutter/lib/data/api.dart
- app_flutter/lib/data/models.dart
- app_flutter/lib/ui/request_screen.dart
- app_flutter/test/ui/request_status_test.dart

First failing test:
acceptedBeforeFirstRefreshOpensExactTrip

Required proof:
- Failing test before implementation.
- Passing test after implementation.
- No matching based on labels or time windows.
- No unrelated changes.

Stop:
The exact occurrence returned by the API opens.

Return:
- Commit ID.
- Changed files.
- Test output.
- Remaining limitations.
```

## 13.3 Κανόνες ενοποίησης

1. Κάθε worker εξετάζει την υλοποίηση που υπάρχει ήδη.
2. Κάθε worker παραδίδει μικρό, ανεξάρτητο diff.
3. Ο orchestrator συγκρίνει το αποτέλεσμα με το συγκεκριμένο συμβόλαιο.
4. Κάθε διόρθωση επαναλαμβάνει τις σχετικές δοκιμές.
5. Η πύλη κάθε φάσης εκτελείται στο ενοποιημένο commit.

---

# 14. Κίνδυνοι απόκλισης

| Κίνδυνος | Πώς φαίνεται στο diff | Αντίδραση |
|---|---|---|
| Νέα αρχιτεκτονική για δύο αναγνώσεις | Νέες υπηρεσίες, βιβλιοθήκες ή πίνακες. | Επιστροφή σε απλή προβολή PostgreSQL και Go. |
| Κρυφή δεύτερη κατάσταση στο Flutter | Dart συνθήκες που μαντεύουν `matched` από ημερομηνίες. | Χρήση μόνο του `status` και των UUID του API. |
| Επιφανειακή ενοποίηση αρχικής | Το `/home` καλεί εσωτερικά έξι HTTP endpoints. | Άμεση ανάγνωση από το store. |
| Ψευδής απλοποίηση ώρας | Προσθήκη «Άφιξη έως» πάνω στο `window_end`. | Επαναφορά της ονομασίας αναχώρησης. |
| Υπερβολική ενοποίηση φορμών | Μεγάλο widget με πολλά `if (isDriver)`. | Κοινά πεδία και χωριστοί κανόνες ρόλων. |
| Απώλεια τελευταίας κράτησης | `catch` που γράφει `[]`, `null` ή αντικαθιστά το snapshot. | Δοκιμή επιτυχίας → αποτυχίας → επιτυχίας. |
| Χαμένη ακύρωση | Ανάγνωση μόνο `ride_requests.status`. | Έλεγχος ενεργού `bookings` και διαδρομής. |
| Πρόωρη αφαίρεση Expo | Σπάει το Docker build ή δημόσιος σύνδεσμος. | Επιστροφή στην κατάσταση παγώματος. |
| Κατάργηση απαραίτητου δείκτη | Διαγραφή του `00029_live_asks.sql` λόγω ονόματος. | Διατήρηση όλων των migrations. |
| Σιωπηρή αλλαγή οικονομικού μοντέλου | `pricing_mode = 'free'` ή εξαφάνιση συμφωνημένου ποσού. | Επαναφορά υπάρχοντος συμβολαίου. |
| Ψευδής επιτυχία push | Το `outbox` ολοκληρώθηκε χωρίς ενεργό token. | Χωριστή μέτρηση αποδοχής παρόχου και παραλαβής. |
| Ψευδώς πράσινες δοκιμές | Κενό `CARPOOL_TEST_DSN` ή παράλειψη OSRM tests. | Αποτυχία πύλης πριν την εκτέλεση. |
| Διαγραφή δοκιμών για μείωση γραμμών | Αφαιρούνται tests μαζί με λειτουργία που ακόμη χρησιμοποιείται. | Έλεγχος αντιστοίχισης κάθε αφαιρεμένης δοκιμής. |
| Απώλεια ιδιωτικότητας | Το `/home` επιστρέφει τηλέφωνα, πινακίδες ή στάσεις τρίτων. | Έλεγχος επιτρεπόμενων πεδίων του JSON. |
| Ανεξέλεγκτη επέκταση εργασίας | Αρχεία εκτός της ανάθεσης ή νέες οθόνες. | Ο orchestrator αφαιρεί την αλλαγή από το συγκεκριμένο βήμα. |

---

# 15. Τελικό Full Stop του orchestrator

Η εργασία ολοκληρώνεται όταν ισχύουν τα παρακάτω.

| # | Δυαδικό κριτήριο |
|---|---|
| 1 | Ο οδηγός δημοσιεύει και αποδέχεται αίτημα σε τρεις κύριες οθόνες. |
| 2 | Ο επιβάτης ζητά θέση και βλέπει τη σωστή κράτηση σε τρεις κύριες οθόνες. |
| 3 | Το πάτημα επιβεβαίωσης από κλειστή εφαρμογή ανοίγει την ακριβή κράτηση. |
| 4 | Ακύρωση, επανασύνδεση και ταυτόχρονη αποδοχή περνούν τις δοκιμές συνέπειας. |
| 5 | Η αρχική χρειάζεται μία κλήση και διατηρεί την τελευταία γνωστή κατάσταση σε αποτυχία. |
| 6 | Η ώρα και το σημείο συμφωνούν στους δύο ρόλους. |
| 7 | Η αποσύνδεση ανακαλεί το token της εγκατάστασης όταν υπάρχει σύνδεση. |
| 8 | Το Flutter είναι ο μοναδικός πελάτης υπό ενεργή ανάπτυξη. |
| 9 | Οι 24 υποψήφιες δηλώσεις HTTP έχουν εξεταστεί και καταγραφεί. |
| 10 | Οι παγωμένες λειτουργίες έχουν σταματήσει να δημιουργούν νέα δεδομένα. |
| 11 | Η καθαρή εγκατάσταση και η επαναφορά συνθετικού αντιγράφου περνούν. |
| 12 | Όλες οι υποχρεωτικές δοκιμές, τα βίντεο και οι μετρήσεις έχουν παραδοθεί. |

**Εκτίμηση συνολικής προσπάθειας:** 22–30 ανθρωποημέρες. Με τρεις workers, περίπου 10–16 εργάσιμες ημέρες, ανάλογα με τις εξαρτήσεις και τον χρόνο ενοποίησης. Η εκτίμηση δεν περιλαμβάνει αναμονή για εξωτερικά στοιχεία χρήσης παλιών εκδόσεων.

**Όριο της παρούσας αναφοράς:** επαλήθευσα τον κώδικα, το σχήμα, τις δηλώσεις HTTP, τις εικόνες σχεδιασμού και την αρχική καταμέτρηση στο `5cb66e3`. Τα νέα συμβόλαια, οι δοκιμές και οι οθόνες είναι προδιαγραφές προς υλοποίηση. Η συνεδρία παρέχει μόνο ανάγνωση. Δεν εκτέλεσα κατασκευή ή δοκιμή εφαρμογής.

---

# 16. Mockups — Mono Ticket

**Προτεινόμενο αρχείο:** `docs/redesign/scheduled-flutter.html`

Χρησιμοποιώ το πράσινο `#1F5C45`, το μελάνι `#14211C`, το φόντο `#F4F6F5`, τις γραμμές `#DDE3E0` και το κόκκινο `#B3261E` του `app_flutter/lib/ui/theme.dart:8`.

Η κάρτα εισιτηρίου, η έντονη ώρα και η διάτρητη διαχωριστική γραμμή προέρχονται από το ύφος των `docs/redesign/after/10-home-passenger.png` και `docs/redesign/after/15-trip-passenger.png`.

Το HTML περιλαμβάνει δέκα οθόνες στα 390 px. Όλα τα ονόματα, ποσά και δρομολόγια είναι συνθετικά.

**Κράτα:** Η βάση γνωρίζει ποιος έχει θέση. Το Go μετατρέπει αυτή τη γνώση σε μία συνεπή απάντηση. Το Flutter τη δείχνει με την απλούστερη δυνατή μορφή.

**Full Stop φτάστηκε:** παραδόθηκε το σχέδιο των Φάσεων 1, 2 και 4, με συμβόλαια, αριθμημένα βήματα, ελέγχους, χάρτη αφαίρεσης και αυτόνομο HTML δέκα οθονών.

```html
<!doctype html>
<html lang="el">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Carpool — Προγραμματισμένη διαδρομή</title>

  <style>
    :root {
      --ink: #14211C;
      --muted: #5F6B66;
      --line: #DDE3E0;
      --surface: #F4F6F5;
      --accent: #1F5C45;
      --danger: #B3261E;
      --paper: #FFFFFF;
      --soft-green: #E5F0E9;
      --soft-red: #FCECE9;
      --mono: "SFMono-Regular", Consolas, "Liberation Mono", monospace;
      --sans: Roboto, -apple-system, BlinkMacSystemFont, "Segoe UI",
              Arial, sans-serif;
    }

    * {
      box-sizing: border-box;
    }

    body {
      margin: 0;
      background: #E5EAE7;
      color: var(--ink);
      font-family: var(--sans);
      font-size: 15px;
      line-height: 1.45;
      -webkit-font-smoothing: antialiased;
    }

    main {
      width: min(100%, 438px);
      margin: auto;
      padding: 48px 24px 80px;
    }

    header {
      margin-bottom: 48px;
    }

    header h1 {
      font-size: 32px;
      letter-spacing: -1.5px;
      line-height: 1.12;
      margin: 12px 0;
    }

    header p {
      color: var(--muted);
      margin: 0;
    }

    .brand {
      display: flex;
      align-items: center;
      gap: 10px;
      font-size: 18px;
      font-weight: 850;
    }

    .brand-mark {
      display: grid;
      place-items: center;
      width: 34px;
      height: 34px;
      background: var(--accent);
      color: white;
      border-radius: 10px;
      font-family: var(--mono);
      font-weight: bold;
    }

    .example {
      margin-bottom: 64px;
      break-inside: avoid;
    }

    .example > h2 {
      margin: 0 0 14px;
      font-size: 18px;
      line-height: 1.3;
      letter-spacing: -0.3px;
    }

    .phone {
      width: 390px;
      max-width: 100%;
      min-height: 744px;
      display: flex;
      flex-direction: column;
      overflow: hidden;
      background: var(--surface);
      border: 1px solid #CDD5D0;
      border-radius: 28px;
      box-shadow: 0 12px 32px #14211C0B;
    }

    .statusbar {
      display: flex;
      justify-content: space-between;
      align-items: center;
      padding: 16px 24px 8px;
      font-size: 13px;
      font-weight: 750;
      font-variant-numeric: tabular-nums;
    }

    .signal {
      display: flex;
      align-items: center;
      gap: 7px;
      font-size: 12px;
      letter-spacing: -0.5px;
    }

    .battery {
      width: 21px;
      height: 11px;
      border: 1.5px solid var(--ink);
      border-radius: 3px;
      padding: 1.5px;
      display: inline-flex;
      align-items: stretch;
    }

    .battery::before {
      content: "";
      width: 78%;
      background: var(--ink);
      border-radius: 1px;
    }

    .appbar {
      min-height: 57px;
      display: flex;
      align-items: center;
      gap: 13px;
      padding: 10px 20px;
    }

    .appbar strong {
      font-size: 19px;
      font-weight: 800;
      letter-spacing: -0.5px;
    }

    .back {
      font-size: 27px;
      line-height: 1;
    }

    .avatar {
      display: grid;
      flex: 0 0 auto;
      place-items: center;
      width: 42px;
      height: 42px;
      border-radius: 50%;
      background: var(--ink);
      color: white;
      font-size: 14px;
      font-weight: 800;
    }

    .avatar.green {
      background: var(--accent);
    }

    .content {
      flex: 1;
      display: flex;
      flex-direction: column;
      gap: 16px;
      padding: 12px 20px 20px;
    }

    .content > * {
      min-width: 0;
    }

    .spacer {
      flex: 1;
    }

    .grow-center {
      flex: 1;
      display: flex;
      flex-direction: column;
      justify-content: center;
      padding-bottom: 5px;
    }

    h3 {
      font-size: 29px;
      font-weight: 850;
      line-height: 1.15;
      letter-spacing: -1.1px;
      margin: 0;
    }

    h4 {
      font-size: 18px;
      font-weight: 800;
      line-height: 1.3;
      margin: 0;
    }

    p {
      margin: 0;
    }

    .small {
      font-size: 13px;
      color: var(--muted);
    }

    .muted {
      color: var(--muted);
    }

    .accent {
      color: var(--accent);
    }

    .danger {
      color: var(--danger);
    }

    .center {
      text-align: center;
    }

    .strong {
      font-weight: 750;
    }

    .row {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
    }

    .stack {
      display: flex;
      flex-direction: column;
      gap: 6px;
    }

    .person {
      display: flex;
      align-items: center;
      gap: 12px;
    }

    .person > div:last-child {
      flex: 1;
      min-width: 0;
    }

    .person-name {
      font-size: 17px;
      font-weight: 800;
      overflow-wrap: anywhere;
    }

    .greeting {
      font-size: 13px;
      color: var(--muted);
    }

    .plate {
      border: 1.5px solid var(--ink);
      border-radius: 6px;
      padding: 6px 8px;
      font-family: var(--mono);
      font-size: 13px;
      font-weight: 750;
      white-space: nowrap;
    }

    .button {
      display: flex;
      align-items: center;
      justify-content: center;
      width: 100%;
      min-height: 54px;
      padding: 12px 16px;
      border: 1px solid var(--accent);
      border-radius: 12px;
      background: var(--accent);
      color: #FFFFFF;
      font-family: inherit;
      font-size: 16px;
      font-weight: 750;
      text-align: center;
      line-height: 1.3;
    }

    .button.outline {
      background: var(--paper);
      border-color: var(--ink);
      color: var(--ink);
    }

    .button.text {
      background: transparent;
      border-color: transparent;
      color: var(--accent);
      min-height: 46px;
    }

    .button.cancel {
      background: transparent;
      border-color: transparent;
      color: var(--danger);
      min-height: 46px;
    }

    .button.compact {
      min-height: 44px;
      padding: 10px 12px;
      font-size: 14px;
    }

    .actions {
      display: flex;
      flex-direction: column;
      gap: 10px;
    }

    .action-pair {
      display: grid;
      grid-template-columns: 1fr 1fr;
      gap: 8px;
    }

    .ticket {
      position: relative;
      overflow: hidden;
      border: 1px solid var(--line);
      border-radius: 18px;
      background: var(--paper);
    }

    .ticket-section {
      padding: 18px;
    }

    .ticket-section + .ticket-section {
      border-top: 1px solid var(--line);
    }

    .perforation {
      position: relative;
      border-top: 1.5px dashed #C5D0C9;
      margin: 0 1px;
    }

    .perforation::before,
    .perforation::after {
      position: absolute;
      top: -9px;
      width: 17px;
      height: 17px;
      content: "";
      border-radius: 50%;
      border: 1px solid var(--line);
      background: var(--surface);
    }

    .perforation::before {
      left: -11px;
    }

    .perforation::after {
      right: -11px;
    }

    .ticket-date {
      font-weight: 750;
      font-size: 14px;
    }

    .role {
      font-size: 12px;
      color: var(--muted);
      border: 1px solid var(--line);
      border-radius: 6px;
      padding: 3px 7px;
    }

    .time {
      font-family: var(--mono);
      font-size: 36px;
      font-weight: 800;
      letter-spacing: -2px;
      line-height: 1.2;
      font-variant-numeric: tabular-nums;
    }

    .time.medium {
      font-size: 26px;
      letter-spacing: -1.2px;
    }

    .time-block {
      margin-top: 16px;
      margin-bottom: 20px;
    }

    .time-label {
      font-size: 13px;
      color: var(--muted);
      margin-bottom: 3px;
    }

    .amount {
      font-family: var(--mono);
      font-size: 19px;
      font-weight: 800;
      white-space: nowrap;
      letter-spacing: -0.5px;
    }

    .route {
      position: relative;
      display: grid;
      gap: 17px;
    }

    .route::before {
      content: "";
      position: absolute;
      top: 10px;
      bottom: 12px;
      left: 5px;
      width: 2px;
      background: var(--accent);
    }

    .stop {
      position: relative;
      padding-left: 24px;
      min-width: 0;
      overflow-wrap: anywhere;
    }

    .stop::before {
      content: "";
      position: absolute;
      left: 0;
      top: 6px;
      width: 8px;
      height: 8px;
      background: var(--paper);
      border: 2px solid var(--accent);
      border-radius: 50%;
    }

    .stop:last-child::before {
      background: var(--accent);
    }

    .stop strong {
      display: block;
      font-size: 16px;
      font-weight: 750;
    }

    .stop small {
      display: block;
      margin-top: 2px;
      color: var(--muted);
      font-size: 13px;
    }

    .status {
      display: flex;
      align-items: center;
      gap: 9px;
      color: var(--accent);
      font-weight: 800;
      font-size: 17px;
    }

    .check {
      display: grid;
      place-items: center;
      width: 23px;
      height: 23px;
      color: white;
      background: var(--accent);
      border-radius: 50%;
      font-size: 14px;
      font-weight: 800;
    }

    .field-group {
      background: var(--paper);
      border: 1px solid var(--line);
      border-radius: 16px;
      overflow: hidden;
    }

    .field {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      min-height: 65px;
      padding: 13px 15px;
    }

    .field + .field {
      border-top: 1px solid var(--line);
    }

    .field > div:first-child {
      min-width: 0;
    }

    .field-label {
      display: block;
      font-size: 12px;
      color: var(--muted);
      margin-bottom: 3px;
    }

    .field-value {
      display: block;
      font-size: 16px;
      font-weight: 700;
      overflow-wrap: anywhere;
    }

    .field-arrow {
      font-size: 22px;
      font-weight: 400;
      color: var(--muted);
    }

    .field-pair {
      display: grid;
      grid-template-columns: 1fr 1fr;
    }

    .field-pair .field + .field {
      border-top: 0;
      border-left: 1px solid var(--line);
    }

    .counter {
      display: flex;
      align-items: center;
      gap: 17px;
      font-weight: 750;
    }

    .counter span {
      display: grid;
      place-items: center;
      width: 35px;
      height: 35px;
      border: 1px solid var(--line);
      border-radius: 9px;
      color: var(--accent);
      font-size: 21px;
    }

    .detail {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      font-size: 14px;
    }

    .detail + .detail {
      margin-top: 12px;
    }

    .detail > :first-child {
      color: var(--muted);
    }

    .note {
      padding: 14px 15px;
      background: var(--soft-green);
      border-radius: 12px;
      color: var(--accent);
      font-size: 14px;
    }

    .warning {
      padding: 15px;
      background: var(--soft-red);
      border: 1px solid #EAC9C5;
      border-radius: 12px;
    }

    .warning strong {
      display: block;
      color: var(--danger);
      font-size: 16px;
      margin-bottom: 4px;
    }

    .waiting-symbol {
      display: flex;
      align-items: center;
      gap: 8px;
      margin-bottom: 23px;
    }

    .waiting-symbol i {
      display: block;
      width: 11px;
      height: 11px;
      border: 2px solid var(--accent);
      border-radius: 50%;
    }

    .waiting-symbol i:first-child {
      background: var(--accent);
    }

    .waiting-symbol i:nth-child(2) {
      background: #95B6A6;
    }

    .empty-symbol {
      display: grid;
      place-items: center;
      margin: 0 auto 23px;
      width: 76px;
      height: 76px;
      background: var(--paper);
      border: 1px solid var(--line);
      border-radius: 22px;
    }

    .empty-route {
      width: 42px;
      height: 24px;
      position: relative;
      border-bottom: 2px solid var(--accent);
      transform: rotate(-25deg);
    }

    .empty-route::before,
    .empty-route::after {
      content: "";
      position: absolute;
      bottom: -5px;
      width: 8px;
      height: 8px;
      border: 2px solid var(--accent);
      border-radius: 50%;
      background: var(--paper);
    }

    .empty-route::before {
      left: -4px;
    }

    .empty-route::after {
      right: -4px;
      background: var(--accent);
    }

    .bottom-nav {
      margin-top: auto;
      display: grid;
      grid-template-columns: 1fr 1.5fr 1fr;
      background: var(--paper);
      border-top: 1px solid var(--line);
      padding: 15px 8px 18px;
      color: var(--muted);
      font-size: 13px;
      font-weight: 600;
      text-align: center;
    }

    .bottom-nav .selected {
      color: var(--accent);
      font-weight: 850;
    }

    .home-indicator {
      width: 116px;
      height: 4px;
      border-radius: 4px;
      background: var(--ink);
      margin: 8px auto 10px;
    }

    .metadata {
      margin-top: 14px;
      color: #405048;
      font-size: 13px;
      line-height: 1.6;
    }

    .metadata p + p {
      margin-top: 5px;
    }

    code {
      font-family: var(--mono);
      font-size: 12px;
      overflow-wrap: anywhere;
    }

    .metadata code {
      color: var(--ink);
    }

    .separator {
      height: 1px;
      background: var(--line);
      margin: 4px 0;
    }

    .old-data {
      border-color: #D7C5BA;
    }

    .old-data .status {
      color: var(--muted);
    }

    @media (max-width: 437px) {
      main {
        padding-left: 12px;
        padding-right: 12px;
      }

      .phone {
        margin: auto;
      }
    }

    @media (max-width: 350px) {
      .content {
        padding-left: 14px;
        padding-right: 14px;
      }

      .ticket-section {
        padding: 14px;
      }

      .time {
        font-size: 31px;
      }

      .row {
        flex-wrap: wrap;
      }
    }

    @media print {
      body {
        background: white;
      }

      .example {
        break-after: page;
      }

      .phone {
        box-shadow: none;
      }

      main {
        padding-top: 0;
      }
    }
  </style>
</head>

<body>
  <main>
    <header>
      <div class="brand">
        <span class="brand-mark">C</span>
        Carpool
      </div>
      <h1>Προγραμματισμένη διαδρομή</h1>
      <p>Δέκα οθόνες για οδηγό και επιβάτη.</p>
    </header>

    <!-- Home without an active booking -->
    <section class="example">
      <h2>Αρχική χωρίς κράτηση</h2>

      <article class="phone">
        <div class="statusbar">
          <span>21:00</span>
          <span class="signal">▮▮▮ 5G <i class="battery"></i></span>
        </div>

        <div class="appbar">
          <div class="avatar">ΓΠ</div>
          <div>
            <div class="greeting">Καλησπέρα,</div>
            <strong>Γιώργο</strong>
          </div>
        </div>

        <div class="content">
          <div class="grow-center">
            <h3>Πού πηγαίνεις;</h3>
            <p class="muted" style="margin-top: 10px;">
              Κανόνισε την επόμενη διαδρομή σου.
            </p>

            <div class="actions" style="margin-top: 30px;">
              <button class="button" type="button">Θέλω θέση</button>
              <button class="button outline" type="button">Έχω θέση</button>
            </div>
          </div>

          <div class="spacer"></div>
        </div>

        <nav class="bottom-nav">
          <span class="selected">Αρχική</span>
          <span>Διαδρομές μου</span>
          <span>Προφίλ</span>
        </nav>

        <div class="home-indicator"></div>
      </article>

      <div class="metadata">
        <p><strong>Widget</strong> <code>HomeScreen</code></p>
        <p><code>app_flutter/lib/ui/home_screen.dart</code></p>
        <p><strong>API</strong> <code>GET /v1/home</code></p>
        <p>Επιτυχής απάντηση χωρίς ενεργή διαδρομή ή αίτημα.</p>
      </div>
    </section>

    <!-- Home with a confirmed booking -->
    <section class="example">
      <h2>Αρχική με κράτηση</h2>

      <article class="phone">
        <div class="statusbar">
          <span>21:00</span>
          <span class="signal">▮▮▮ 5G <i class="battery"></i></span>
        </div>

        <div class="appbar">
          <div class="avatar">ΓΠ</div>
          <div>
            <div class="greeting">Καλησπέρα,</div>
            <strong>Γιώργο</strong>
          </div>
        </div>

        <div class="content">
          <div class="status">
            <span class="check">✓</span>
            Έχεις θέση
          </div>

          <div class="ticket">
            <div class="ticket-section">
              <div class="row">
                <span class="ticket-date">Αύριο · Δευ 14 Δεκ</span>
                <span class="role">Επιβάτης</span>
              </div>

              <div class="time-block">
                <div class="time-label">Παραλαβή περίπου</div>
                <div class="time">07:35</div>
              </div>

              <div class="route">
                <div class="stop">
                  <strong>Αλεξανδρούπολη</strong>
                  <small>Λιμάνι</small>
                </div>
                <div class="stop">
                  <strong>Κομοτηνή</strong>
                  <small>Κέντρο</small>
                </div>
              </div>
            </div>

            <div class="perforation"></div>

            <div class="ticket-section">
              <div class="person">
                <div class="avatar green">ΜΚ</div>
                <div>
                  <div class="small">Οδηγός</div>
                  <div class="person-name">Μαρία</div>
                  <div class="small">Toyota Yaris · Λευκό</div>
                </div>
              </div>

              <div class="row" style="margin-top: 18px;">
                <span class="muted">Συνεισφορά</span>
                <span class="amount">2,37 €</span>
              </div>
            </div>
          </div>

          <div class="actions">
            <button class="button" type="button">Δες το σημείο</button>
            <div class="action-pair">
              <button class="button text" type="button">Μήνυμα</button>
              <button class="button cancel" type="button">Ακύρωση</button>
            </div>
          </div>

          <div class="spacer"></div>
        </div>

        <nav class="bottom-nav">
          <span class="selected">Αρχική</span>
          <span>Διαδρομές μου</span>
          <span>Προφίλ</span>
        </nav>

        <div class="home-indicator"></div>
      </article>

      <div class="metadata">
        <p><strong>Widget</strong> <code>HomeScreen + TripTicket</code></p>
        <p><code>app_flutter/lib/ui/home_screen.dart</code></p>
        <p><code>app_flutter/lib/ui/trip_ticket.dart</code></p>
        <p><strong>API</strong> <code>GET /v1/home</code></p>
        <p>Το σημείο ανοίγει την εξουσιοδοτημένη λεπτομέρεια διαδρομής.</p>
      </div>
    </section>

    <!-- Driver step one -->
    <section class="example">
      <h2>Οδηγός 1/3 · Προσφορά</h2>

      <article class="phone">
        <div class="statusbar">
          <span>20:40</span>
          <span class="signal">▮▮▮ 5G <i class="battery"></i></span>
        </div>

        <div class="appbar">
          <span class="back">←</span>
          <strong>Έχω θέση</strong>
        </div>

        <div class="content">
          <h3>Πού θα πας;</h3>

          <div class="field-group">
            <div class="field">
              <div>
                <span class="field-label">Από</span>
                <span class="field-value">Αλεξανδρούπολη</span>
              </div>
              <span class="field-arrow">›</span>
            </div>

            <div class="field">
              <div>
                <span class="field-label">Προς</span>
                <span class="field-value">Κομοτηνή</span>
              </div>
              <span class="field-arrow">›</span>
            </div>
          </div>

          <div class="field-group">
            <div class="field">
              <div>
                <span class="field-label">Ημέρα</span>
                <span class="field-value">Αύριο · Δευ 14 Δεκ</span>
              </div>
              <span class="field-arrow">›</span>
            </div>

            <div class="field-pair">
              <div class="field">
                <div>
                  <span class="field-label">Αναχώρηση από</span>
                  <span class="field-value">07:30</span>
                </div>
                <span class="field-arrow">›</span>
              </div>

              <div class="field">
                <div>
                  <span class="field-label">Έως</span>
                  <span class="field-value">07:40</span>
                </div>
                <span class="field-arrow">›</span>
              </div>
            </div>
          </div>

          <div class="field-group">
            <div class="field">
              <span class="strong">Διαθέσιμες θέσεις</span>
              <div class="counter">
                <span>−</span>
                <b>1</b>
                <span>+</span>
              </div>
            </div>
          </div>

          <div class="row">
            <div>
              <div class="small">Αυτοκίνητο</div>
              <div class="strong">Toyota Yaris · Λευκό</div>
            </div>
            <span class="accent strong">Αλλαγή</span>
          </div>

          <div class="spacer"></div>

          <button class="button" type="button">Πρόσφερε θέση</button>
        </div>

        <div class="home-indicator"></div>
      </article>

      <div class="metadata">
        <p><strong>Widget</strong> <code>PublishScreen + JourneyFields</code></p>
        <p><code>app_flutter/lib/ui/publish_screen.dart</code></p>
        <p><code>app_flutter/lib/ui/journey_fields.dart</code></p>
        <p><strong>Δεδομένα</strong> <code>GET /v1/me</code>, <code>GET /v1/places</code></p>
        <p><strong>Προεπισκόπηση</strong> <code>POST /v1/routes/preview</code></p>
        <p><strong>Υποβολή</strong> <code>POST /v1/routes</code></p>
      </div>
    </section>

    <!-- Driver step two -->
    <section class="example">
      <h2>Οδηγός 2/3 · Αίτημα επιβάτη</h2>

      <article class="phone">
        <div class="statusbar">
          <span>21:00</span>
          <span class="signal">▮▮▮ 5G <i class="battery"></i></span>
        </div>

        <div class="appbar">
          <span class="back">←</span>
          <strong>Νέο αίτημα</strong>
        </div>

        <div class="content">
          <div class="person">
            <div class="avatar">ΓΠ</div>
            <div>
              <div class="person-name">Γιώργος</div>
              <div class="small">Ζητά 1 θέση</div>
            </div>
          </div>

          <h3>Μπορείς να τον πάρεις;</h3>

          <div class="ticket">
            <div class="ticket-section">
              <div class="ticket-date">Αύριο · Δευ 14 Δεκ</div>

              <div class="time-block">
                <div class="time-label">Αναχώρηση οδηγού</div>
                <div class="time medium">07:30</div>
              </div>

              <div class="route">
                <div class="stop">
                  <strong>Αλεξανδρούπολη</strong>
                  <small>Λιμάνι · Παραλαβή</small>
                </div>
                <div class="stop">
                  <strong>Κομοτηνή</strong>
                  <small>Κέντρο · Αποβίβαση</small>
                </div>
              </div>
            </div>

            <div class="perforation"></div>

            <div class="ticket-section">
              <div class="detail">
                <span>Επιπλέον χρόνος</span>
                <strong>2 λεπτά</strong>
              </div>
              <div class="detail">
                <span>Συνεισφορά</span>
                <strong>2,37 €</strong>
              </div>
            </div>
          </div>

          <p class="note">Απάντησε μέχρι τις <strong>21:25</strong>.</p>

          <div class="spacer"></div>

          <div class="actions">
            <button class="button" type="button">Δέχομαι</button>
            <button class="button text" type="button">Δεν μπορώ</button>
          </div>
        </div>

        <div class="home-indicator"></div>
      </article>

      <div class="metadata">
        <p><strong>Widget</strong> <code>AskScreen</code></p>
        <p><code>app_flutter/lib/ui/ask_screen.dart</code></p>
        <p><strong>API</strong> <code>GET /v1/asks/{id}</code></p>
        <p><strong>Απάντηση</strong> <code>POST /v1/asks/{id}/accept</code> ή <code>POST /v1/asks/{id}/decline</code></p>
      </div>
    </section>

    <!-- Driver step three -->
    <section class="example">
      <h2>Οδηγός 3/3 · Συμφωνημένη διαδρομή</h2>

      <article class="phone">
        <div class="statusbar">
          <span>21:02</span>
          <span class="signal">▮▮▮ 5G <i class="battery"></i></span>
        </div>

        <div class="appbar">
          <span class="back">←</span>
          <strong>Η διαδρομή σου</strong>
        </div>

        <div class="content">
          <div class="status">
            <span class="check">✓</span>
            Συμφωνήσατε
          </div>

          <h3>Έχεις 1 επιβάτη</h3>

          <div class="ticket">
            <div class="ticket-section">
              <div class="row">
                <span class="ticket-date">Αύριο · Δευ 14 Δεκ</span>
                <span class="role">Οδηγός</span>
              </div>

              <div class="time-block">
                <div class="time-label">Αναχώρηση</div>
                <div class="time medium">07:30–07:40</div>
              </div>

              <div class="person">
                <div class="avatar">ΓΠ</div>
                <div>
                  <div class="person-name">Γιώργος</div>
                  <div class="small">1 θέση · 2,37 €</div>
                </div>
              </div>
            </div>

            <div class="perforation"></div>

            <div class="ticket-section">
              <div class="route">
                <div class="stop">
                  <strong>Αλεξανδρούπολη · Λιμάνι</strong>
                  <small>Παραλαβή περίπου στις 07:35</small>
                </div>
                <div class="stop">
                  <strong>Κομοτηνή · Κέντρο</strong>
                  <small>Αποβίβαση επιβάτη</small>
                </div>
              </div>
            </div>
          </div>

          <div class="actions">
            <button class="button" type="button">Δες το σημείο</button>
            <button class="button outline" type="button">Μήνυμα στον Γιώργο</button>
            <button class="button cancel" type="button">Ακύρωση διαδρομής</button>
          </div>

          <div class="spacer"></div>
        </div>

        <div class="home-indicator"></div>
      </article>

      <div class="metadata">
        <p><strong>Widget</strong> <code>TripScreen + TripTicket</code></p>
        <p><code>app_flutter/lib/ui/trip_screen.dart</code></p>
        <p><strong>API</strong> <code>GET /v1/trips/{id}</code></p>
        <p><strong>Στάσεις</strong> <code>stops[].point</code>, <code>stops[].at</code></p>
        <p><strong>Ολοκλήρωση</strong> <code>POST /v1/trips/{id}/confirm</code></p>
      </div>
    </section>

    <!-- Passenger step one -->
    <section class="example">
      <h2>Επιβάτης 1/3 · Αναζήτηση</h2>

      <article class="phone">
        <div class="statusbar">
          <span>20:55</span>
          <span class="signal">▮▮▮ 5G <i class="battery"></i></span>
        </div>

        <div class="appbar">
          <span class="back">←</span>
          <strong>Θέλω θέση</strong>
        </div>

        <div class="content">
          <h3>Πού θέλεις να πας;</h3>

          <div class="field-group">
            <div class="field">
              <div>
                <span class="field-label">Από</span>
                <span class="field-value">Αλεξανδρούπολη · Λιμάνι</span>
              </div>
              <span class="field-arrow">›</span>
            </div>

            <div class="field">
              <div>
                <span class="field-label">Προς</span>
                <span class="field-value">Κομοτηνή · Κέντρο</span>
              </div>
              <span class="field-arrow">›</span>
            </div>
          </div>

          <div class="field-group">
            <div class="field">
              <div>
                <span class="field-label">Ημέρα</span>
                <span class="field-value">Αύριο · Δευ 14 Δεκ</span>
              </div>
              <span class="field-arrow">›</span>
            </div>

            <div class="field-pair">
              <div class="field">
                <div>
                  <span class="field-label">Αναχώρηση από</span>
                  <span class="field-value">07:15</span>
                </div>
                <span class="field-arrow">›</span>
              </div>

              <div class="field">
                <div>
                  <span class="field-label">Έως</span>
                  <span class="field-value">07:45</span>
                </div>
                <span class="field-arrow">›</span>
              </div>
            </div>
          </div>

          <div class="field-group">
            <div class="field">
              <span class="strong">Θέσεις</span>
              <div class="counter">
                <span>−</span>
                <b>1</b>
                <span>+</span>
              </div>
            </div>
          </div>

          <p class="small">
            Θα αναζητήσουμε οδηγό που αναχωρεί μέσα σε αυτό το διάστημα.
          </p>

          <div class="spacer"></div>

          <button class="button" type="button">Ζήτησε θέση</button>
        </div>

        <div class="home-indicator"></div>
      </article>

      <div class="metadata">
        <p><strong>Widget</strong> <code>SearchScreen + JourneyFields</code></p>
        <p><code>app_flutter/lib/ui/search_screen.dart</code></p>
        <p><code>app_flutter/lib/ui/journey_fields.dart</code></p>
        <p><strong>Αναζήτηση σημείου</strong> <code>GET /v1/places</code></p>
        <p><strong>Υποβολή</strong> <code>POST /v1/requests</code></p>
      </div>
    </section>

    <!-- Passenger step two -->
    <section class="example">
      <h2>Επιβάτης 2/3 · Αναμονή</h2>

      <article class="phone">
        <div class="statusbar">
          <span>21:00</span>
          <span class="signal">▮▮▮ 5G <i class="battery"></i></span>
        </div>

        <div class="appbar">
          <span class="back">←</span>
          <strong>Το αίτημά σου</strong>
        </div>

        <div class="content">
          <div style="padding-top: 20px;">
            <div class="waiting-symbol" aria-hidden="true">
              <i></i><i></i><i></i>
            </div>
            <h3>Περιμένεις απάντηση</h3>
            <p class="muted" style="margin-top: 12px;">
              Ζητήσαμε θέση από έναν οδηγό.
              Θα σε ειδοποιήσουμε μόλις απαντήσει.
            </p>
          </div>

          <div class="ticket">
            <div class="ticket-section">
              <div class="ticket-date">Αύριο · Δευ 14 Δεκ</div>

              <div class="time-block">
                <div class="time-label">Παράθυρο αναχώρησης</div>
                <div class="time medium">07:15–07:45</div>
              </div>

              <div class="route">
                <div class="stop">
                  <strong>Αλεξανδρούπολη</strong>
                  <small>Λιμάνι</small>
                </div>
                <div class="stop">
                  <strong>Κομοτηνή</strong>
                  <small>Κέντρο</small>
                </div>
              </div>
            </div>

            <div class="perforation"></div>

            <div class="ticket-section">
              <div class="detail">
                <span>Προθεσμία οδηγού</span>
                <strong>21:25</strong>
              </div>
            </div>
          </div>

          <p class="small">
            Αν δεν απαντήσει, συνεχίζουμε την αναζήτηση.
          </p>

          <div class="spacer"></div>

          <div class="actions">
            <button class="button" type="button">Εντάξει</button>
            <button class="button cancel" type="button">Ακύρωση αιτήματος</button>
          </div>
        </div>

        <div class="home-indicator"></div>
      </article>

      <div class="metadata">
        <p><strong>Widget</strong> <code>RequestScreen</code></p>
        <p><code>app_flutter/lib/ui/request_screen.dart</code></p>
        <p><strong>API</strong> <code>GET /v1/requests/{id}</code></p>
        <p><strong>Ακύρωση</strong> <code>DELETE /v1/requests/{id}</code></p>
        <p>Στην κατάσταση <code>open</code> εμφανίζεται «Ψάχνουμε θέση».</p>
      </div>
    </section>

    <!-- Passenger step three -->
    <section class="example">
      <h2>Επιβάτης 3/3 · Επιβεβαίωση</h2>

      <article class="phone">
        <div class="statusbar">
          <span>21:02</span>
          <span class="signal">▮▮▮ 5G <i class="battery"></i></span>
        </div>

        <div class="appbar">
          <span class="back">←</span>
          <strong>Η κράτησή σου</strong>
        </div>

        <div class="content">
          <div class="status">
            <span class="check">✓</span>
            Επιβεβαιώθηκε
          </div>

          <h3>Έχεις θέση</h3>

          <div class="ticket">
            <div class="ticket-section">
              <div class="row">
                <span class="ticket-date">Αύριο · Δευ 14 Δεκ</span>
                <span class="role">1 θέση</span>
              </div>

              <div class="time-block">
                <div class="time-label">Παραλαβή περίπου</div>
                <div class="time">07:35</div>
              </div>

              <div class="route">
                <div class="stop">
                  <strong>Αλεξανδρούπολη · Λιμάνι</strong>
                  <small>Σημείο συνάντησης</small>
                </div>
                <div class="stop">
                  <strong>Κομοτηνή · Κέντρο</strong>
                  <small>Προορισμός</small>
                </div>
              </div>
            </div>

            <div class="perforation"></div>

            <div class="ticket-section">
              <div class="row">
                <div class="person">
                  <div class="avatar green">ΜΚ</div>
                  <div>
                    <div class="person-name">Μαρία</div>
                    <div class="small">Λευκό Toyota Yaris</div>
                  </div>
                </div>
                <span class="plate">ΑΒΓ 1234</span>
              </div>

              <div class="row" style="margin-top: 18px;">
                <span class="muted">Συνεισφορά</span>
                <span class="amount">2,37 €</span>
              </div>
            </div>
          </div>

          <div class="actions">
            <button class="button" type="button">Δες το σημείο</button>
            <div class="action-pair">
              <button class="button text" type="button">Μήνυμα</button>
              <button class="button cancel" type="button">Δεν θα έρθω</button>
            </div>
          </div>

          <div class="spacer"></div>
        </div>

        <div class="home-indicator"></div>
      </article>

      <div class="metadata">
        <p><strong>Widget</strong> <code>TripScreen + TripTicket</code></p>
        <p><code>app_flutter/lib/ui/trip_screen.dart</code></p>
        <p><strong>API</strong> <code>GET /v1/trips/{id}</code></p>
        <p><strong>Ακύρωση</strong> <code>DELETE /v1/bookings/{id}</code></p>
        <p><strong>Μηνύματα</strong> <code>GET /v1/trips/{id}/messages</code></p>
      </div>
    </section>

    <!-- Network failure with the previous snapshot -->
    <section class="example">
      <h2>Σφάλμα δικτύου · Διατήρηση κράτησης</h2>

      <article class="phone">
        <div class="statusbar">
          <span>21:08</span>
          <span class="signal">Χωρίς δίκτυο <i class="battery"></i></span>
        </div>

        <div class="appbar">
          <div class="avatar">ΓΠ</div>
          <div>
            <div class="greeting">Καλησπέρα,</div>
            <strong>Γιώργο</strong>
          </div>
        </div>

        <div class="content">
          <div class="warning">
            <strong>Δεν ενημερώθηκε</strong>
            <p>Εμφανίζουμε την τελευταία πληροφορία που λάβαμε στις 21:02.</p>
          </div>

          <div class="ticket old-data">
            <div class="ticket-section">
              <div class="status">Τελευταία επιβεβαίωση θέσης</div>

              <div class="time-block">
                <div class="time-label">Αύριο · Παραλαβή περίπου</div>
                <div class="time">07:35</div>
              </div>

              <div class="route">
                <div class="stop">
                  <strong>Αλεξανδρούπολη</strong>
                  <small>Λιμάνι</small>
                </div>
                <div class="stop">
                  <strong>Κομοτηνή</strong>
                  <small>Κέντρο</small>
                </div>
              </div>
            </div>

            <div class="perforation"></div>

            <div class="ticket-section">
              <div class="person">
                <div class="avatar green">ΜΚ</div>
                <div>
                  <div class="person-name">Μαρία</div>
                  <div class="small">Toyota Yaris · Λευκό</div>
                </div>
              </div>
            </div>
          </div>

          <button class="button" type="button">Δοκίμασε ξανά</button>

          <p class="small center">
            Χρειάζεται σύνδεση για να ελέγξουμε αν άλλαξε η κράτηση.
          </p>

          <div class="spacer"></div>
        </div>

        <nav class="bottom-nav">
          <span class="selected">Αρχική</span>
          <span>Διαδρομές μου</span>
          <span>Προφίλ</span>
        </nav>

        <div class="home-indicator"></div>
      </article>

      <div class="metadata">
        <p><strong>Widget</strong> <code>HomeScreen + TripTicket</code></p>
        <p><code>app_flutter/lib/ui/home_screen.dart</code></p>
        <p><strong>API</strong> αποτυχημένο <code>GET /v1/home</code></p>
        <p>Η κάρτα προέρχεται από το τελευταίο επιτυχημένο <code>HomeSnapshot</code> της ίδιας συνεδρίας.</p>
      </div>
    </section>

    <!-- Empty result after request expiry -->
    <section class="example">
      <h2>Κενή κατάσταση · Έληξε η αναζήτηση</h2>

      <article class="phone">
        <div class="statusbar">
          <span>07:46</span>
          <span class="signal">▮▮▮ 5G <i class="battery"></i></span>
        </div>

        <div class="appbar">
          <span class="back">←</span>
          <strong>Το αίτημά σου</strong>
        </div>

        <div class="content">
          <div class="grow-center center">
            <div class="empty-symbol" aria-hidden="true">
              <div class="empty-route"></div>
            </div>

            <h3>Δεν βρέθηκε θέση</h3>

            <p class="muted" style="margin-top: 12px;">
              Η αναζήτηση έληξε στις 07:45.
              Μπορείς να δοκιμάσεις άλλη ώρα ή ημέρα.
            </p>
          </div>

          <div class="ticket">
            <div class="ticket-section">
              <div class="row">
                <span class="ticket-date">Σήμερα · Δευ 14 Δεκ</span>
                <span class="role">Έληξε</span>
              </div>

              <div class="time-block">
                <div class="time medium">07:15–07:45</div>
              </div>

              <div class="route">
                <div class="stop">
                  <strong>Αλεξανδρούπολη · Λιμάνι</strong>
                </div>
                <div class="stop">
                  <strong>Κομοτηνή · Κέντρο</strong>
                </div>
              </div>
            </div>
          </div>

          <div class="spacer"></div>

          <div class="actions">
            <button class="button" type="button">Νέα αναζήτηση</button>
            <button class="button text" type="button">Πίσω στην αρχική</button>
          </div>
        </div>

        <div class="home-indicator"></div>
      </article>

      <div class="metadata">
        <p><strong>Widget</strong> <code>RequestScreen</code></p>
        <p><code>app_flutter/lib/ui/request_screen.dart</code></p>
        <p><strong>API</strong> <code>GET /v1/requests/{id}</code></p>
        <p>Επιτυχής ανάγνωση με <code>status = "expired"</code>.</p>
        <p>Η νέα αναζήτηση προσυμπληρώνει τα σημεία και ζητά νέα ημερομηνία ή ώρα.</p>
      </div>
    </section>
  </main>
</body>
</html>
```