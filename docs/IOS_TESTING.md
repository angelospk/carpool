# Έλεγχος iOS

Η εφαρμογή απαιτεί iOS 15.5 ή νεότερο.

## Simulator σε Mac

```sh
cd app_flutter
flutter pub get
flutter run -d ios --dart-define=API_URL=https://carpool.haroldpoi.dev
```

Αν δεν υπάρχει ανοικτός simulator, άνοιξε πρώτα το Xcode και επίλεξε έναν iPhone
στο **Window > Devices and Simulators**.

## iPhone με USB

1. Σύνδεσε το iPhone στον Mac και πάτησε **Trust** στο iPhone.
2. Άνοιξε `app_flutter/ios/Runner.xcworkspace` στο Xcode.
3. Στο **Signing & Capabilities** επίλεξε το προσωπικό Apple ID ή τον Developer
   Team σου. Χρησιμοποίησε το bundle ID `gr.carpool.app.flutter`.
4. Επίλεξε το iPhone ως scheme και πάτησε **Run**. Για προσωπικό Apple ID,
   ενεργοποίησε το **Developer Mode** στο iPhone, αν το ζητήσει το Xcode.
5. Αν το iPhone μπλοκάρει την εφαρμογή, πήγαινε στις **Settings > General > VPN
   & Device Management**, επίλεξε το developer profile και πάτησε **Trust**.

Από το terminal μπορείς να εκκινήσεις μετά τη ρύθμιση signing:

```sh
cd app_flutter
flutter devices
flutter run -d <iphone-id> --dart-define=API_URL=https://carpool.haroldpoi.dev
```

## Push notifications

Για push σε iOS χρειάζονται το αρχείο Firebase και APNs credentials.

1. Κατέβασε το `GoogleService-Info.plist` από το Firebase project και βάλε το
   στο `app_flutter/ios/Runner/`.
2. Στο Firebase Console πρόσθεσε APNs Authentication Key ή πιστοποιητικό για
   το ίδιο Apple Team και Bundle ID. Έλεγξε και τη ρύθμιση APNs στο Expo, αν η
   εφαρμογή χρησιμοποιεί Expo push tokens.
3. Για το GitHub Actions, κωδικοποίησε το αρχείο και αποθήκευσε το αποτέλεσμα
   ως secret με όνομα `GOOGLE_SERVICE_INFO_PLIST_B64`:

```sh
base64 -i app_flutter/ios/Runner/GoogleService-Info.plist | pbcopy
# Κάνε paste την τιμή στο GitHub repository Settings > Secrets and variables > Actions
```

Το workflow εγκαθιστά το αρχείο μόνο όταν το secret δεν είναι κενό.

## Έλεγχος στη συσκευή

- Άνοιξε τον χάρτη και έλεγξε ότι τα tiles και η θέση φορτώνουν.
- Δώσε άδεια τοποθεσίας. Έλεγξε το μπλε location pill όταν χρησιμοποιείς τη
  θέση και όταν οδηγείς μετά το «Φεύγω».
- Έλεγξε cold και warm deep link:

```sh
xcrun simctl openurl booted carpool://r/<token>
```

- Άνοιξε το share sheet από μια διαδρομή και επέστρεψε στην εφαρμογή.
- Κάνε swipe από την αριστερή άκρη για back navigation.
- Στείλε δοκιμαστικό push όταν έχει εγκατασταθεί το Firebase αρχείο και έχει
  δοθεί άδεια ειδοποιήσεων.
