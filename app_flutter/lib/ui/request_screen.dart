import 'dart:async';

import 'package:flutter/material.dart';

import '../core/athens_time.dart';
import '../data/api.dart';
import '../data/models.dart';
import '../platform/drive_tracker.dart';
import 'app_scope.dart';
import 'messages.dart';
import 'trip_screen.dart';

/// The receipt for a seat somebody asked for, kept alive while drivers are
/// asked one at a time.
class RequestScreen extends StatefulWidget {
  const RequestScreen({super.key, required this.api, required this.requestId});

  final Api api;
  final String requestId;

  @override
  State<RequestScreen> createState() => _RequestScreenState();
}

class _RequestScreenState extends State<RequestScreen> with WidgetsBindingObserver {
  Timer? _poll;

  RequestStatus? _status;

  bool _failed = false;
  bool _reading = false;
  bool _opened = false;
  String? _outcome;

  /// The app is in the foreground.
  bool _resumed = true;

  /// This screen is the one on top: no other route covers it.
  bool _onTop = true;

  /// Only a screen the person can see reads, and opens another one.
  bool get _live => _resumed && _onTop;

  /// Nothing more to read, and nothing left to open.
  bool get _done {
    final status = _status;
    return status != null && status.isFinal && (!status.isMatched || _opened);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    _startPolling();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Runs again when a route is pushed over this one, and when it is popped.
    final onTop = ModalRoute.of(context)?.isCurrent ?? true;
    final returned = onTop && !_onTop;
    _onTop = onTop;
    // The answer may have come while another screen was on top.
    if (returned && _resumed && !_done) {
      _refresh();
      if (_poll == null) _startPolling();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasResumed = _resumed;
    _resumed = state == AppLifecycleState.resumed;
    switch (state) {
      case AppLifecycleState.resumed:
        // Read at once: the answer may have come while the phone was away.
        if (!wasResumed && !_done) _refresh();
        if (_poll == null && !_done) _startPolling();
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _stopPolling();
      case AppLifecycleState.inactive:
        break;
    }
  }

  // Every fifteen seconds: the count of drivers asked climbs while somebody
  // sits here, and a driver accepting is what closes the request.
  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 15), (_) => _refresh());
  }

  void _stopPolling() {
    _poll?.cancel();
    _poll = null;
  }

  /// Asks the server for the exact state of this request. Nothing is guessed
  /// from other lists: a matched request names its own trip.
  ///
  /// It does not read while the screen is covered or the app is away, and an
  /// answer that arrives then is kept but opens nothing: coming back reads
  /// again and opens the trip the server names.
  Future<void> _refresh() async {
    if (_reading || !_live) return;
    _reading = true;
    try {
      final status = await widget.api.requestStatus(widget.requestId);
      if (!mounted) return;
      setState(() {
        _status = status;
        _failed = false;
      });
      // A match seen while covered is not done until its trip opens.
      if (_done) _stopPolling();
      final trip = status.occurrenceId;
      if (status.isMatched && trip != null && !_opened && _live) {
        _opened = true;
        _openTrip(trip);
      }
    } catch (_) {
      if (!mounted) return;
      // A failed poll keeps whatever the screen already shows. Only a first
      // read that fails says the request could not be read.
      if (_status == null) setState(() => _failed = true);
    } finally {
      _reading = false;
    }
  }

  Future<void> _cancel() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ακύρωση αιτήματος'),
        content: const Text('Σταματάμε να ψάχνουμε οδηγό για αυτή τη διαδρομή.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Κράτα το'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Ακύρωση'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.api.cancelRequest(widget.requestId);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      // A driver accepting mid-press is ordinary rather than rare, and then the
      // seat is held in their name: the button must not offer to cancel again.
      setState(() => _outcome = failureText(error));
      _refresh();
    }
  }

  Future<void> _openTrip(String id) async {
    final scope = AppScope.maybeOf(context);
    if (scope != null) {
      scope.openRoute('/trip/$id');
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => TripScreen(
        api: widget.api,
        tripId: id,
        onStartDrive: (trip) => DriveTracker.start(widget.api, trip.id),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = _status;
    final waiting = status != null && !status.isFinal;
    return Scaffold(
      appBar: AppBar(title: const Text('Το αίτημά σου')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (status == null && !_failed)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (status == null)
                Text('Δεν φόρτωσε το αίτημά σου.', style: TextStyle(color: theme.colorScheme.error))
              else ...[
                Text(
                  '${status.originLabel} → ${status.destinationLabel}',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  '${athensDay(status.windowStart)} · '
                  '${athensHm(status.windowStart)}–${athensHm(status.windowEnd)}'
                  ' · ${status.seats} ${status.seats == 1 ? "θέση" : "θέσεις"}',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    if (waiting)
                      Container(
                        width: 10,
                        height: 10,
                        margin: const EdgeInsets.only(right: 8),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    Expanded(
                      child: Text(_stateText(status), style: theme.textTheme.titleSmall),
                    ),
                  ],
                ),
                if (waiting) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Μπορείς να κλείσεις την εφαρμογή. Θα σου έρθει ειδοποίηση μόλις '
                    'κάποιος οδηγός δεχτεί.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
              if (_outcome != null) ...[
                const SizedBox(height: 12),
                Text(_outcome!, style: TextStyle(color: theme.colorScheme.error)),
              ],
              const SizedBox(height: 24),
              if (waiting)
                OutlinedButton(
                  onPressed: _cancel,
                  child: const Text('Ακύρωση αιτήματος'),
                ),
              if (status != null && status.isMatched && status.occurrenceId != null) ...[
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => _openTrip(status.occurrenceId!),
                  child: const Text('Άνοιξε τη διαδρομή'),
                ),
              ],
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Πίσω στην αρχική'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _stateText(RequestStatus status) => switch (status.status) {
        'asking' => 'Ρωτάμε οδηγό…',
        'matched' => 'Ένας οδηγός ανέλαβε τη διαδρομή σου.',
        'completed' => 'Η διαδρομή ολοκληρώθηκε.',
        'cancelled' => 'Το αίτημα ακυρώθηκε.',
        'expired' => 'Το αίτημα έληξε χωρίς οδηγό.',
        _ => 'Περιμένουμε οδηγό στον δρόμο σου',
      };
}
