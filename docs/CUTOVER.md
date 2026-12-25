# Cutover: το Flutter αντικαθιστά το Expo

Ισχύει με το merge στο master. Ως τότε δεν αλλάζει τίποτα στον server.

## Όποιος έχει την παλιά εφαρμογή

- Δεν σβήνει και συνεχίζει να δουλεύει: κανένα endpoint του API δεν αφαιρέθηκε.
  Δεν παίρνει πια ενημερώσεις.
- Η νέα έχει άλλο `applicationId` (`gr.carpool.app.flutter`, η παλιά
  `gr.carpool.app`). Εγκαθίσταται **δίπλα** της, όχι πάνω της, παρότι έχουν το
  ίδιο κλειδί υπογραφής. Συνδέεται ξανά με τον ίδιο αριθμό και βρίσκει τα ίδια
  δεδομένα. Την παλιά τη σβήνει με το χέρι.
- Όσο μένουν και οι δύο: διπλές ειδοποιήσεις, και τα `carpool://` links ρωτούν
  ποια εφαρμογή να τα ανοίξει.
- Το web app στο `/app` φεύγει. `/app/r/<token>` → `/r/<token>`, όλα τα άλλα
  `/app...` → `/`.
- **iPhone: μένει χωρίς εφαρμογή.** Ως τώρα δούλευε από τον browser. Το Flutter
  iOS χτίζεται μόνο ανυπόγραφο.

**Γιατί δεν κρατάμε το `gr.carpool.app`:** η νέα θα έμπαινε πάνω στην παλιά
(μία εφαρμογή, κανένα χειροκίνητο σβήσιμο), αλλά θέλει νέο Firebase app, νέο
`assetlinks.json`, αλλαγή σε όσα κινητά έχουν ήδη το Flutter, και σύνδεση ξανά
έτσι κι αλλιώς (άλλη αποθήκη token). Με λίγους χρήστες δεν αξίζει.

## Πριν από το merge (με αυτή τη σειρά)

1. Tag στο τελευταίο master με το Expo:
   ```bash
   git fetch origin
   git tag -a expo-final origin/master -m "Last master with the Expo app"
   git push origin expo-final
   ```
2. Κράτα το τελευταίο Expo APK. Το VM κρατά μόνο τα 3 νεότερα:
   ```bash
   curl -fL -o ~/.config/carpool/carpool-expo-final.apk https://carpool.haroldpoi.dev/get
   ```
3. Secrets: όλα υπάρχουν ήδη (`ANDROID_KEYSTORE_*`, `VPS_*`, `EAS_PROJECT_ID`,
   `GOOGLE_SERVICES_JSON_B64`). Νέα ρύθμιση δεν χρειάζεται. Οι μεταβλητές
   `EXPO_PUBLIC_MAP_*` και το `WEB_DIR` δεν διαβάζονται πια.
4. Αν θέλεις push: στο expo.dev ανέβασε FCM key και για το
   `gr.carpool.app.flutter` (`docs/PUSH.md`, βήμα 3).
5. Έλεγξε το `/opt/carpool/.env`: η σύνδεση Google/Apple είναι ακόμη mock και
   με `DEV_MODE=true` χωρίς `DEV_OTP_LOG_ONLY` ο server τη δέχεται από
   οποιονδήποτε (`docs/REAL_SERVICES.md`).

## Μετά το merge

1. Περίμενε να περάσουν τα `deploy-api` και `flutter-apk`.
2. `https://carpool.haroldpoi.dev/get` → εγκατάσταση, σύνδεση με παλιό αριθμό.
3. Ένα παλιό `/app/r/<token>` ανοίγει τη σελίδα της διαδρομής.

Αν αποτύχει το βήμα «Publish to the VM», το `/get` δίνει ακόμη το Expo APK.

## Rollback

- **Μόνο το APK.** Στο VM, ανέβασε το κρατημένο αρχείο στη θέση του
  `/opt/carpool/apk/carpool.apk` και σταμάτα τις δημοσιεύσεις με
  `gh workflow disable flutter-apk`. Όποιος έχει ακόμη την παλιά, απλώς τη
  χρησιμοποιεί.
  ```bash
  scp ~/.config/carpool/carpool-expo-final.apk laptop:/tmp/
  ssh laptop 'scp /tmp/carpool-expo-final.apk oracle-vm:/tmp/'
  ssh laptop "ssh oracle-vm 'sudo install -m 644 /tmp/carpool-expo-final.apk /opt/carpool/apk/carpool-1.apk && sudo ln -sfn carpool-1.apk /opt/carpool/apk/carpool.apk'"
  ```
- **Web app και Expo CI.** `git revert` των commits του cutover (όχι όλου του
  PR: ο νέος server και τα migrations μένουν). Τα βρίσκεις με
  `git log --oneline --grep '^Cutover'`. Αν το PR μπει με squash, αυτό δεν
  γίνεται: κάνε **merge commit**.
- Μην γυρίσεις στην παλιά εικόνα του API (`API_TAG`): δεν έχει δοκιμαστεί πάνω
  στο νέο σχήμα της βάσης.
