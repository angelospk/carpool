# Αξιολόγηση δρομολόγησης Carpool

Ημερομηνία έρευνας 29 Δεκεμβρίου 2026

Περιοχή δοκιμής Έβρος και διάδρομος Αλεξανδρούπολη–Ροδόπη–Ξάνθη

Κόστος APIs στις δοκιμές €0

## Εκτελεστική σύνοψη

**Πρόταση για το πρωί**

1. Κράτησε το υπάρχον self-hosted OSRM με τοπικό extract για τον Έβρο.
2. Κράτησε τον embedded κατάλογο οικισμών και τα OSM meeting points.
3. Μην προσθέσεις ακόμη Valhalla, GraphHopper, OR-Tools, VROOM, Nominatim ή Photon στο live path.
4. Βάλε πρώτα `/table` ως γρήγορο φίλτρο για insertion και μετά κάνε μία πλήρη `/route` επιβεβαίωση.
5. Δοκίμασε Valhalla μόνο αν η εθνική κάλυψη ή το δυναμικό costing γίνει πραγματική ανάγκη.

Το OSRM είναι ήδη ενσωματωμένο και μικρό. Σε τοπικό container με το υπάρχον Greece extract απάντησε σε 12 από 12 routes. Η διάμεση HTTP καθυστέρηση ανά διαδρομή ήταν 4,06–4,34 ms. Το benchmark insertion έδειξε 8 calls με διάμεσο 49,2 ms. Ένα `/table` call ήταν 15,4 ms. Το table βρήκε την ίδια καλύτερη σειρά σε 1 fixture × 30 επαναλήψεις, αλλά η διάρκεια της σειράς διέφερε κατά 387 s επειδή το `/route` και το `/table` χειρίζονται διαφορετικά τις στροφές στα stops. Άρα το table είναι φίλτρο, όχι τελική απόφαση.

Ο κατάλογος τόπων έχει 12.442 οικισμούς, 2.900 meeting points και σημεία για 2.533 οικισμούς. 13 από 13 ελληνικά, Greeklish και typo queries είχαν τον σωστό οικισμό πρώτο. Η διάμεση αναζήτηση ήταν περίπου 1,8–4,0 ms και το p95 περίπου 1,9–6,5 ms.

Τα δημόσια OSRM και Valhalla endpoints είναι χρήσιμα για σύγκριση. Δεν είναι κατάλληλα για την εφαρμογή. Το δημόσιο OSRM είχε διάμεσο 233–318 ms και το δημόσιο Valhalla 283–314 ms στο ίδιο δείγμα. Οι χρόνοι αυτοί περιέχουν δίκτυο και φόρτο του endpoint.

## Τι μετρήθηκε

### Τοπικό OSRM και insertion

Το local benchmark χρησιμοποίησε το ήδη τρέχον `carpool-dev-osrm-1` στο root checkout. Το worktree δεν περιέχει extract και δεν άλλαξε. Το sample έχει τέσσερις διαδρομές και τρεις επαναλήψεις ανά διαδρομή.

| Διαδρομή | OK | Απόσταση | Χρόνος | p50 latency |
|---|---:|---:|---:|---:|
| Αλεξανδρούπολη → Κομοτηνή | 3/3 | 57,882 km | 45,57 min | 4,09 ms |
| Αλεξανδρούπολη → Ορεστιάδα | 3/3 | 114,493 km | 89,11 min | 4,13 ms |
| Αλεξανδρούπολη → Ξάνθη | 3/3 | 102,782 km | 75,62 min | 4,06 ms |
| Αλεξανδρούπολη → Καβάλα | 3/3 | 148,912 km | 107,49 min | 4,34 ms |

Το insertion fixture έχει έναν υπάρχοντα επιβάτη και έναν νέο. Η τωρινή αναζήτηση δοκιμάζει έξι έγκυρες σειρές. Με τα `steps=true`, `geometry=polyline6` και `radiuses=20000` που χρησιμοποιεί ο client του repo, πήραμε τα εξής.

| Μέθοδος | Calls | p50 | p95 |
|---|---:|---:|---:|
| Τωρινή σειρά `/route` | 8 | 49,2 ms | 58,1 ms |
| Ένα `/table` για προ-φίλτρο | 1 | 15,4 ms | 18,7 ms |

Το ίδιο καλύτερο insertion βγήκε σε 1 fixture × 30 επαναλήψεις. Αυτό μετρά σταθερότητα στο συγκεκριμένο fixture και όχι γενική ακρίβεια κατάταξης. Η απόλυτη διάρκεια του καλύτερου insertion απείχε 387,4 s από το άθροισμα του table. Με `continue_straight=false` η διαφορά έγινε 0 s στο ίδιο fixture. Αυτό θέλει απόφαση προϊόντος και έλεγχο σε πραγματικά stops. Δεν αλλάχθηκε ο default κανόνας.

### Εξωτερική σύγκριση OSRM και Valhalla

Το script έκανε δύο επαναλήψεις ανά διαδρομή. Το public endpoint δεν είναι ground truth. Η σύγκριση δείχνει μόνο διαφορά εκδόσεων OSM, profile και engine.

| Engine | Επιτυχία | p50 latency | Κομοτηνή | Ορεστιάδα | Ξάνθη |
|---|---:|---:|---:|---:|---:|
| OSRM public | 8/8 | 233–318 ms | 57,882 km / 45,85 min | 114,491 km / 89,26 min | 102,782 km / 75,73 min |
| Valhalla public | 8/8 | 283–314 ms | 57,903 km / 44,31 min | 114,568 km / 91,44 min | 102,748 km / 70,28 min |

Η γραμμή Αλεξανδρούπολη → Καβάλα αποκάλυψε ασυμφωνία στο ήδη γραμμένο repo baseline. Το baseline γράφει 104,2 km. Και τα δύο public engines μέτρησαν περίπου 149 km. Δεν διόρθωσα το baseline χωρίς ανεξάρτητο ελεγμένο route. Το report το κρατά ως finding.

### Geocoding και meeting points

Το `scripts/benchmark-places.go` μέτρησε το embedded API. Δεν έγινε κλήση σε public geocoder.

| Μέτρηση | Αποτέλεσμα |
|---|---:|
| Οικισμοί | 12.442 |
| Meeting points | 2.900 |
| Οικισμοί με τουλάχιστον ένα point | 2.533 |
| Queries με σωστό αποτέλεσμα | 13/13 |
| Διάμεση αναζήτηση | 1,8–4,0 ms |
| p95 ανά query | 1,9–6,5 ms |

Τα queries περιλάμβαναν τόνους, κεφαλαία, Greeklish, λάθη πληκτρολόγησης, κόμμα με περιοχή και πόλεις εκτός Έβρου.

## Πίνακας επιλογών

| Επιλογή | Τι λύνει | Μετρημένο κόστος ή όφελος | Καταλληλότητα τώρα |
|---|---|---|---|
| OSRM MLD, self-hosted | Road route, table, snap, geometry | 4,06–4,34 ms local p50. Το repo έχει παλιότερη μέτρηση 32–39 MiB RSS για Evros και 1,15 GiB για όλη την Ελλάδα | **Ναι, κύρια επιλογή** |
| Valhalla, self-hosted | Route με runtime costing, pedestrian, traffic overlays | Δεν μετρήθηκε self-hosted. Public p50 283–314 ms. Θέλει tiles και νέο integration | **Μόνο challenger** |
| GraphHopper, self-hosted | Route, custom models, Java server | Το public API απάντησε 401 χωρίς key. Δεν μετρήθηκε self-hosted. JVM αυξάνει το operational βάρος | **Όχι τώρα** |
| OR-Tools | Optimization με matrix, capacities, time windows, pickup-delivery | Δεν κάνει road routing. Θέλει matrix και κώδικα μοντέλου | **Όχι τώρα** |
| VROOM | Optimization με JSON jobs, shipments, capacities, time windows | Δεν αντικαθιστά το routing. Χρήσιμο όταν υπάρχουν πολλοί οδηγοί και πολλά stops | **Όχι τώρα** |
| Embedded `internal/places` | Οικισμοί, Greeklish, typos, municipality ranking | 12.442 rows, 13/13 επιτυχία, λίγα ms | **Ναι, κράτησέ το** |
| OSM meeting points | Bus, train, fuel, parking, ports | 2.900 points, 2.533 οικισμοί με point | **Ναι, με moderation** |
| Nominatim ή Photon | Street address search και reverse geocoding | Δεν μετρήθηκε. Public Nominatim έχει όριο 1 request/s και απαγορεύει client autocomplete | **Μόνο αν ζητηθούν διευθύνσεις** |

## Traffic και ρεαλισμός ETA

Κανένα δωρεάν feed που βρήκα δεν δίνει πυκνές live ταχύτητες για τον Έβρο. Το OSRM και το Valhalla χρησιμοποιούν κυρίως στατικά OSM speeds. Αυτό κάνει το ETA χρήσιμο ως προγραμματισμό, όχι ως υπόσχεση άφιξης.

Υπάρχουν δημόσια δεδομένα για Θεσσαλονίκη από το National Access Point και αισθητήρες Attiki Odos. Είναι χρήσιμα για μελλοντικό πείραμα. Δεν καλύπτουν τον Έβρο. Για να μπουν σε OSRM ή Valhalla χρειάζεται αντιστοίχιση sensor ή link ID με OSM edges και δικός μας update worker.

## Πώς να μαζέψουμε και να ταιριάξουμε key locations

1. Κατέβασε το ίδιο Geofabrik OSM PBF που τροφοδοτεί το router.
2. Πάρε settlements, bus stations, train stations, ports, fuel και public parking από nodes, ways και relations.
3. Κράτησε `osm_type`, `osm_id`, `name`, `name:en`, `kind`, `lon`, `lat`, `source_timestamp`, `access` και `moderation_status`.
4. Για way ή relation υπολόγισε candidate point. Κάνε OSRM `/nearest` πάνω στο τοπικό router. Κράτησε το point μόνο αν η απόσταση από δρόμο είναι κάτω από 50–100 m. Κράτησε και το αρχικό point για audit.
5. Δώσε προτεραιότητα σε ΚΤΕΛ, station, fuel και δημόσιο parking. Απόρριψε private, customers, bus platforms και ανώνυμα σημεία.
6. Στο runtime ταύτισε το `place_id` με το embedded index. Χρησιμοποίησε `ST_DWithin` για τον gross έλεγχο και ordered projection για το route. Μην κάνεις public geocoding σε κάθε keystroke.
7. Βάλε moderator queue για διόρθωση label, hide και add. Κράτησε OSM attribution και ιστορικό αλλαγών.

## Τι να κάνει ο Angelos σε τρία βήματα

1. Κλείδωσε OSRM Evros ως την επιλογή του pilot και κράτησε το extract εκτός VPS.
2. Μέτρα 50–100 πραγματικές διαδρομές με χρόνο από το αυτοκίνητο. Κατέγραψε error ETA, false match και pickup που δεν είναι ασφαλές.
3. Αν ζητηθεί εθνική κάλυψη ή πεζή πρόσβαση, τρέξε δεύτερο bake-off OSRM versus Valhalla με ίδιο PBF και όριο RAM. Μην αλλάξεις engine πριν περάσει αυτό το test.

## Ρίσκα και κενά

- Το worktree δεν είχε OSM PBF, άρα δεν έγινε self-hosted build Valhalla ή GraphHopper.
- Δεν υπάρχει ανεξάρτητο ground truth για ETA στον Έβρο. Τα public routes δείχνουν engine drift, όχι πραγματική κίνηση.
- Το route baseline για Καβάλα φαίνεται λάθος ή αναφέρεται σε άλλη destination point.
- Τα docs έχουν παλιές και νέες αναφορές για Evros clip και whole-Greece router. Πριν από εθνική κυκλοφορία πρέπει να μείνει μία αλήθεια.
- Το table pre-filter μπορεί να δώσει λάθος απόλυτο χρόνο όταν υπάρχουν U-turns. Η τελική booking απόφαση πρέπει να ξανακάνει `/route`.
- Το OSM meeting-point harvest παίρνει σήμερα μόνο nodes. Αυτό χάνει way-mapped fuel stations και stations.
- Live traffic για τον Έβρο παραμένει κενό. Η αλλαγή engine δεν το λύνει.

## Reproducibility

```bash
# Public comparison. Uses one request at a time with a 1.1 s pause.
python3 scripts/routing-benchmark.py --repeats 2 --pause 1.1

# Existing local OSRM sidecar. The worktree itself does not contain the PBF.
python3 scripts/routing-benchmark.py \
  --engines osrm --osrm-url http://127.0.0.1:5000 \
  --repeats 3 --pause 0.1 \
  --out-dir docs/routing-benchmarks/local-osrm

# Current insertion fan-out versus one table call.
python3 scripts/matching-benchmark.py \
  --osrm-url http://127.0.0.1:5000 --repeats 30

# Repeat after allowing turns around at stops.
python3 scripts/matching-benchmark.py \
  --osrm-url http://127.0.0.1:5000 --continue-straight false \
  --repeats 30 --out docs/routing-benchmarks/matching-results-continue-false.json

# Embedded geocoding and POI coverage.
go run ./scripts/benchmark-places.go \
  -out docs/routing-benchmarks/places-results.json -repeats 200
```

Τα scripts και τα outputs είναι στο `docs/routing-benchmarks/`.

## Πηγές

- OSRM repository και releases
  <https://github.com/Project-OSRM/osrm-backend>
  <https://github.com/Project-OSRM/osrm-backend/releases>
- Valhalla API και traffic
  <https://github.com/valhalla/valhalla>
  <https://valhalla.github.io/valhalla/concepts/historical-traffic/>
- GraphHopper repository
  <https://github.com/graphhopper/graphhopper>
- OR-Tools routing, capacity και pickup-delivery
  <https://developers.google.com/optimization/routing>
  <https://developers.google.com/optimization/routing/pickup_delivery>
- VROOM API
  <https://github.com/VROOM-Project/vroom>
  <https://github.com/VROOM-Project/vroom/blob/master/docs/API.md>
- Nominatim usage policy
  <https://operations.osmfoundation.org/policies/nominatim/>
- Photon
  <https://photon.komoot.io/>
  <https://github.com/komoot/photon>
- Overpass guidance
  <https://dev.overpass-api.de/overpass-doc/en/preface/commons.html>
- OSMF attribution and licence
  <https://wiki.osmfoundation.org/wiki/Licence/Licence_and_Legal_FAQ>
- Geofabrik extracts
  <https://download.geofabrik.de/>
- Greek National Access Point speed dataset
  <https://data.gov.gr/dataset/data-nap-gov-gr-vehicle-speed-of-the-road-network-of-thessaloniki>

## Συμπέρασμα

Για το pilot ο Έβρος έχει ήδη αρκετή τεχνολογία. Το μεγαλύτερο κέρδος δεν είναι νέο engine. Είναι καλύτερο insertion pre-filter, καθαρό coverage boundary, περισσότερα car-accessible meeting points και πραγματικός έλεγχος ETA με οδηγούς.

Το probe του public GraphHopper είναι καταγεγραμμένο στο `docs/routing-benchmarks/graphhopper-public-probe.json`. Επέστρεψε HTTP 401 χωρίς key. Δεν ζητήθηκε ούτε χρησιμοποιήθηκε key.
