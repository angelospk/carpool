import 'package:http/http.dart' as http;

import '../config.dart';
import '../data/api.dart';

/// What to tell somebody when a call failed. The server refuses with a code,
/// and the code is what decides the sentence: a generic "κάτι πήγε στραβά"
/// for a missing invite code would leave the person with nothing to do.
String failureText(Object error) {
  if (error is ApiException) {
    switch (error.code) {
      case 'allies_only_needs_ally':
        return 'Πρώτα πες ότι είσαι σύμμαχος, στο «Ταξιδεύω έτσι».';
      case 'gender_conflicts_with_booking':
        return 'Έχεις θέση σε αμάξι μόνο για γυναίκες. Ακύρωσέ την πρώτα.';
      case 'code_not_usable':
        return 'Αυτός ο κωδικός δεν ανοίγει καμία ομάδα.';
      case 'too_many_attempts':
        return 'Πολλοί λάθος κωδικοί. Δοκίμασε αύριο.';
      case 'too_many_groups':
        return 'Είσαι ήδη σε όσες ομάδες χωράει ένας άνθρωπος.';
      case 'invalid_code':
        return 'Λάθος ή ληγμένος κωδικός';
      case 'bad_code':
        return 'Λάθος ή ληγμένος κωδικός.';
      case 'account_suspended':
        return 'Ο λογαριασμός σου δεν μπορεί να χρησιμοποιηθεί. Γράψε μας αν νομίζεις ότι είναι λάθος.';
      case 'rate_limited':
        return 'Πολλές προσπάθειες. Δοκίμασε σε λίγο.';
      case 'report_rate_limited':
        return 'Έχεις στείλει πολλές αναφορές σήμερα. Αυτές που έστειλες εξετάζονται.';
      case 'invalid_token':
        return 'Πέρασε η ώρα. Ζήτα νέο κωδικό και ξεκίνα ξανά.';
      case 'unknown_place':
        return 'Δεν βρήκα αυτόν τον οικισμό. Διάλεξε έναν από τη λίστα.';
      case 'underage':
        return 'Η εφαρμογή είναι για ενήλικες. Πρέπει να είσαι 18 ετών.';
      case 'invalid_iris':
        return 'Το IRIS θέλει ένα ελληνικό κινητό (69…).';
      case 'invalid_revolut':
        return 'Έλεγξε το Revolut tag σου.';
      case 'invalid_price':
        return 'Η τιμή πρέπει να είναι από 0,50 € έως 200 €.';
      case 'invalid_budget':
        return 'Έλεγξε το ποσό.';
      case 'invalid_birth_date':
        return 'Η ημερομηνία γέννησης δεν είναι σωστή.';
      case 'invalid_identity':
        return 'Η σύνδεση δεν έγινε. Δοκίμασε ξανά.';
      case 'identity_in_use':
        return 'Αυτός ο λογαριασμός Google ή Apple χρησιμοποιείται ήδη.';
      case 'signup_closed':
        return 'Νέος λογαριασμός ανοίγει μόνο με Google ή Apple.';
      case 'invalid_name':
        return 'Αυτό το όνομα δεν μπορεί να χρησιμοποιηθεί.';
      case 'invite_required':
        return 'Χρειάζεται κωδικός πρόσκλησης. Θα τον βρεις στη σελίδα της διαδρομής που σου έστειλαν.';
      case 'invite_invalid':
        return 'Αυτός ο κωδικός πρόσκλησης δεν ισχύει ή τελείωσε.';
      case 'already_matched':
        return 'Ένας οδηγός ανέλαβε τη διαδρομή σου.';
      case 'invalid_request':
        return 'Έλεγξε τα στοιχεία και δοκίμασε ξανά.';
      case 'unauthorized':
        return 'Η σύνδεση έληξε. Μπες ξανά.';
      case 'outside_window':
        return 'Είναι νωρίς για αναχώρηση. Ξεκίνα μέσα στην ώρα που δήλωσες.';
      case 'bad_departure':
        return 'Η αναχώρηση πρέπει να είναι μέσα στο επόμενο τέταρτο.';
      case 'drive_departed':
      case 'trip_departed':
      case 'departed':
        return 'Η διαδρομή έχει ήδη ξεκινήσει';
      case 'trip_not_running':
        return 'Αυτή η διαδρομή ακυρώθηκε.';
      case 'not_departed':
        return 'Θα μπορείς μόλις ξεκινήσει η διαδρομή';
      case 'ask_expired':
        return 'Η ερώτηση έληξε.';
      case 'ask_closed':
        return 'Η ερώτηση έκλεισε: την απάντησες ή την πήρε άλλος οδηγός.';
      case 'not_found':
        return 'Δεν βρέθηκε. Ίσως ακυρώθηκε.';
      case 'no_seats':
        return 'Δεν υπάρχουν ελεύθερες θέσεις';
      case 'party_cap':
        return 'Το αυτοκίνητο έχει ήδη δύο παρέες επιβατών. Ψάχνουμε άλλον οδηγό γι\' αυτόν τον επιβάτη.';
      case 'itinerary_changed':
        return 'Η διαδρομή άλλαξε και αυτός ο επιβάτης δεν χωράει πια. Ψάχνουμε άλλον οδηγό γι\' αυτόν.';
      case 'no_luggage_room':
        return 'Δεν υπάρχει χώρος για τις αποσκευές του. Ψάχνουμε άλλον οδηγό γι\' αυτόν.';
      case 'not_yours':
        return 'Το αίτημα απαντήθηκε ήδη';
      case 'nothing_to_repeat':
        return 'Δεν υπάρχει επόμενη διαδρομή με ελεύθερη θέση';
      case 'outside_country':
        return 'Το σημείο είναι εκτός Ελλάδας.';
      case 'outside_service_area':
        return 'Δεν μπορώ να βρω δρόμο ως εκεί ακόμα.';
      case 'duplicate_route':
        return 'Έχεις ήδη δημοσιεύσει αυτή τη διαδρομή.';
      case 'routing_failed':
        return 'Δεν βρήκα δρόμο. Δοκίμασε ξανά σε λίγο.';
      case 'position_not_shared':
        return 'Δεν μοιράζεται πού είναι.';
      case 'passengers_only':
        return 'Μόνο ο επιβάτης μοιράζεται τη διαδρομή.';
      default:
        return 'Κάτι πήγε στραβά';
    }
  }
  if (error is http.ClientException) {
    return 'Δεν βρίσκω τον server στο $apiUrl. Τρέχει, και είσαι στο ίδιο δίκτυο;';
  }
  return 'Κάτι πήγε στραβά';
}
