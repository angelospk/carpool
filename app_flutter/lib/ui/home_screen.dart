import 'package:flutter/material.dart' hide Ink;

import '../core/athens_time.dart';
import '../core/format.dart';
import '../data/api.dart';
import '../data/models.dart';
import 'chat_screen.dart';
import 'glyphs.dart';
import 'journeys_screen.dart';
import 'map/carpool_map.dart';
import 'map/map_spec.dart';
import 'meeting_point_screen.dart';
import 'messages.dart';
import 'profile_screen.dart';
import 'scenes.dart';
import 'search_screen.dart';
import 'theme.dart';
import 'trip_ticket.dart';

/// What the person opens the app to: their next trip, whatever waits for
/// them, and the two roles. One read of `GET /v1/home` fills it.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.api,
    this.mapBuilder = carpoolMap,
    this.onOpenTrip,
    this.onOpenAsk,
    this.onOpenRequest,
    this.onSearch,
    this.onPublish,
    this.onSignOut,
    this.routeObserver,
  });

  final Api api;

  /// The map of «Δες το σημείο»; nothing on this screen draws one by itself.
  final MapBuilder mapBuilder;
  final void Function(String id)? onOpenTrip;
  final void Function(String id)? onOpenAsk;
  final void Function(String id)? onOpenRequest;
  final VoidCallback? onSearch;
  final VoidCallback? onPublish;

  /// What «Αποσύνδεση» on the profile tab does.
  final Future<void> Function()? onSignOut;

  /// Tells the screen when a pushed screen closes, so it reads again.
  final RouteObserver<ModalRoute<void>>? routeObserver;

  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> with RouteAware {
  /// The last good answer, kept in memory only: never on the disk, and gone
  /// with the session it belongs to.
  HomeSnapshot? _snapshot;

  /// When [_snapshot] came.
  DateTime? _updatedAt;

  /// The session [_snapshot] was read under.
  int? _session;

  bool _loading = true;

  /// The last read failed. With a snapshot, the screen keeps it and says how
  /// old it is; without one, it says so and offers to try again.
  bool _failed = false;

  bool _busy = false;
  bool _subscribed = false;
  int _tab = 0;

  /// The tabs stay alive while switching. A pushed screen closing or a change
  /// made here marks them stale; the next visit reads them again in place.
  int _journeysTick = 0;
  int _profileTick = 0;
  bool _journeysStale = false;
  bool _profileStale = false;
  Widget? _journeysTab;
  Widget? _profileTab;

  /// Counts reloads, so an answer to an older one is dropped.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_subscribed) return;
    final observer = widget.routeObserver;
    if (observer == null) return;
    final route = ModalRoute.of<void>(context);
    if (route == null) return;
    observer.subscribe(this, route);
    _subscribed = true;
  }

  @override
  void dispose() {
    if (_subscribed) widget.routeObserver?.unsubscribe(this);
    super.dispose();
  }

  /// A screen on top of this one closed: what it changed may be here too.
  @override
  void didPopNext() {
    _journeysStale = true;
    _profileStale = true;
    if (_tab == 0) {
      refresh();
      return;
    }
    setState(() {
      if (_tab == 1) {
        _journeysStale = false;
        _journeysTick++;
        _journeysTab = _journeysWidget();
      } else {
        _profileStale = false;
        _profileTick++;
        _profileTab = _profileWidget();
      }
    });
  }

  /// Reads the home screen again.
  Future<void> refresh() => _load();

  Future<void> _load() async {
    final generation = ++_generation;
    final session = widget.api.session;
    if (_session != session) {
      // Another account, or none: nothing read for the one before may show.
      _snapshot = null;
      _updatedAt = null;
      _session = session;
    }
    if (mounted && !_loading) setState(() => _loading = true);
    try {
      final snapshot = await widget.api.home();
      if (!mounted ||
          generation != _generation ||
          session != widget.api.session) {
        return;
      }
      setState(() {
        _snapshot = snapshot;
        _updatedAt = clock();
        _failed = false;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        if (session != widget.api.session) {
          _snapshot = null;
          _updatedAt = null;
        }
        _failed = true;
        _loading = false;
      });
    }
  }

  void _selectTab(int tab) {
    if (tab == _tab) return;
    setState(() {
      _tab = tab;
      if (tab == 1 && (_journeysTab == null || _journeysStale)) {
        final refresh = _journeysTab != null;
        _journeysStale = false;
        if (refresh) _journeysTick++;
        _journeysTab = _journeysWidget();
      }
      if (tab == 2 && (_profileTab == null || _profileStale)) {
        final refresh = _profileTab != null;
        _profileStale = false;
        if (refresh) _profileTick++;
        _profileTab = _profileWidget();
      }
    });
    if (tab == 0) _load();
  }

  Widget _journeysWidget() => JourneysScreen(
    key: const ValueKey('journeys'),
    api: widget.api,
    onOpenTrip: widget.onOpenTrip,
    onOpenRequest: widget.onOpenRequest,
    refreshTick: _journeysTick,
  );

  Widget _profileWidget() => ProfileScreen(
    key: const ValueKey('profile'),
    api: widget.api,
    onSignOut: widget.onSignOut,
    refreshTick: _profileTick,
  );

  Future<void> _push(Widget screen) =>
      Navigator.of(context)
          .push<void>(MaterialPageRoute<void>(builder: (_) => screen));

  void _openPoint(HomeTrip trip) => _push(
    MeetingPointScreen(
      api: widget.api,
      tripId: trip.id,
      mapBuilder: widget.mapBuilder,
    ),
  );

  void _openChat(HomeTrip trip) => _push(
    ChatScreen(api: widget.api, tripId: trip.id, myId: _snapshot?.userId),
  );

  void _say(String text) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(text)));
  }

  /// «Ακύρωση»: the passenger leaves the seat, the driver calls the trip off.
  /// Either way it asks first.
  Future<void> _cancel(HomeTrip trip) async {
    final passenger = trip.role == TripRole.passenger;
    final count = trip.passengerCount;
    final bookingId = trip.bookingId;
    if (passenger && bookingId == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text(
          passenger
              ? 'Η θέση σου επιστρέφει και ο/η ${trip.driverName ?? 'οδηγός'} θα ειδοποιηθεί.'
              : count == 0
              ? 'Η διαδρομή αυτή δεν θα γίνει.'
              : count == 1
              ? 'Η διαδρομή δεν θα γίνει. Θα ειδοποιηθεί 1 επιβάτης.'
              : 'Η διαδρομή δεν θα γίνει. Θα ειδοποιηθούν $count επιβάτες.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Άκυρο'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Ink.red),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(passenger ? 'Δεν θα έρθω' : 'Ακύρωση διαδρομής'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted || _busy) return;
    _journeysStale = true;
    _profileStale = true;
    setState(() => _busy = true);
    try {
      if (passenger) {
        await widget.api.cancelBooking(bookingId!);
      } else {
        await widget.api.cancelTrip(trip.id);
      }
      if (!mounted) return;
      _say(passenger ? 'Η κράτηση ακυρώθηκε' : 'Η διαδρομή ακυρώθηκε');
    } catch (e) {
      if (!mounted) return;
      _say(failureText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          SafeArea(
            bottom: false,
            child: RefreshIndicator(
              onRefresh: _load,
              color: Ink.night,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
                children: _home(),
              ),
            ),
          ),
          _journeysTab ?? const SizedBox.shrink(),
          _profileTab ?? const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: _NavBar(selected: _tab, onSelected: _selectTab),
    );
  }

  List<Widget> _home() {
    final snapshot = _snapshot;
    final rows = <Widget>[_TopBar(snapshot: snapshot, onBell: _bell(snapshot))];
    if (snapshot == null) {
      rows.add(const SizedBox(height: 40));
      if (_loading && !_failed) {
        rows.add(const Center(child: CircularProgressIndicator()));
      } else {
        rows.add(_FirstFailure(onRetry: _loading ? null : _load));
      }
      return rows;
    }

    final updated = _updatedAt;
    final stale = _failed && updated != null ? sinceText(updated) : null;
    final trip = snapshot.nextTrip;

    if (stale != null && trip == null) {
      rows.add(const SizedBox(height: 12));
      rows.add(StaleBanner(since: stale, onRetry: _loading ? null : _load));
    }

    if (snapshot.isEmpty) {
      rows.addAll([
        const SizedBox(height: 24),
        const Text(
          'Πού πάμε αύριο;',
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.8,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 14),
        _RoleTiles(onSearch: widget.onSearch, onPublish: widget.onPublish),
        if (snapshot.isEmpty && snapshot.recentRoutes.isEmpty) ...[
          const SizedBox(height: 14),
          const ClipRRect(
            borderRadius: BorderRadius.all(Radius.circular(Ink.radiusTile)),
            child: RoadScene(mood: SceneMood.night, car: true),
          ),
        ],
        ..._recentRoutesSection(snapshot.recentRoutes),
      ]);
      return rows;
    }

    for (final action in snapshot.pendingActions) {
      rows.add(const SizedBox(height: 12));
      rows.add(
        _AskCard(
          action: action,
          onAnswer: widget.onOpenAsk == null
              ? null
              : () => widget.onOpenAsk!(action.askId),
        ),
      );
    }

    if (trip != null) {
      rows.add(const SizedBox(height: 12));
      rows.addAll(_tripCard(trip, stale));
    }

    final request = snapshot.openRequest;
    if (request != null) {
      rows.add(const SizedBox(height: 14));
      rows.add(_requestTicket(request));
    }

    rows.addAll([
      const SizedBox(height: 22),
      const _Label('ΚΙ ΑΛΛΗ ΔΙΑΔΡΟΜΗ;'),
      const SizedBox(height: 8),
      _RoleButtons(onSearch: widget.onSearch, onPublish: widget.onPublish),
      ..._recentRoutesSection(snapshot.recentRoutes),
    ]);
    return rows;
  }

  List<Widget> _recentRoutesSection(List<RecentRoute> routes) {
    if (routes.isEmpty) return const [];
    return [
      const SizedBox(height: 22),
      const _Label('ΣΥΧΝΕΣ ΔΙΑΔΡΟΜΕΣ'),
      const SizedBox(height: 8),
      for (final route in routes)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: Ink.paper,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Ink.line),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _searchRecent(route),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${route.originLabel} → ${route.destinationLabel}',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            route.driverName,
                            style: const TextStyle(
                              color: Ink.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _busy ? null : () => _againRecent(route),
                      style: FilledButton.styleFrom(
                        backgroundColor: Ink.amberSoft,
                        foregroundColor: Ink.night,
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        textStyle: const TextStyle(
                          fontFamily: Ink.sans,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: const IconLabel(
                        icon: Icon(Icons.repeat_rounded, size: 15),
                        label: 'Ξανά',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
    ];
  }

  void _searchRecent(RecentRoute route) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SearchScreen(
          api: widget.api,
          initialOrigin: route.originPlace,
          initialDestination: route.destinationPlace,
        ),
      ),
    );
  }

  Future<void> _againRecent(RecentRoute route) async {
    if (_busy) return;
    _journeysStale = true;
    _profileStale = true;
    setState(() => _busy = true);
    try {
      final result = await widget.api.again(route.bookingId);
      if (!mounted) return;
      _say(
        result.asking
            ? 'Ζητήθηκε από τον οδηγό'
            : 'Δεν υπάρχει επόμενη διαδρομή με ελεύθερη θέση',
      );
    } catch (e) {
      if (!mounted) return;
      _say(failureText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _load();
  }

  VoidCallback? _bell(HomeSnapshot? snapshot) {
    final open = widget.onOpenAsk;
    if (snapshot == null || snapshot.pendingActions.isEmpty || open == null) {
      return null;
    }
    return () => open(snapshot.pendingActions.first.askId);
  }

  List<Widget> _tripCard(HomeTrip trip, String? stale) {
    final state = tripStateOf(trip.status);
    final passenger = trip.role == TripRole.passenger;
    final role = passenger ? TicketRole.passenger : TicketRole.driver;
    final matched = state == TripState.matched;
    final pickup = trip.pickupAt ?? trip.departEarliest;
    final until = untilText(pickup);
    final what = trip.pickupAt != null ? 'παραλαβή' : 'αναχώρηση';
    final (fromName, fromArea) = splitLabel(trip.pickupLabel ?? '');
    final (toName, toArea) = splitLabel(trip.destinationLabel ?? '');
    final cancellable =
        state == TripState.open || state == TripState.asking || matched;

    TicketParty? party;
    if (passenger && trip.driverName != null) {
      final car = [
        trip.carModel,
        trip.carColor,
      ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
      party = TicketParty(
        name: trip.driverName!,
        car: car.isEmpty ? null : car,
      );
    } else if (!passenger && trip.passengerCount > 0) {
      final n = trip.passengerCount;
      party = TicketParty(
        name: n == 1 ? '1 επιβάτης' : '$n επιβάτες',
        initials: '$n',
        car: trip.seatsFree == 0
            ? 'Γεμάτο'
            : (trip.seatsFree == 1
                  ? '1 θέση ελεύθερη'
                  : '${trip.seatsFree} θέσεις ελεύθερες'),
      );
    }

    return [
      TripTicket(
        role: role,
        state: state,
        dayText: dayLine(pickup),
        timeText: athensHm(pickup),
        timeCaption: until == null ? what : '$what · $until',
        fromName: fromName.isEmpty ? 'Αφετηρία' : fromName,
        fromArea: fromArea,
        toName: toName.isEmpty ? 'Προορισμός' : toName,
        toArea: toArea,
        party: party,
        amountText: passenger && trip.priceEur != null
            ? eur(trip.priceEur!)
            : null,
        amountCaption: passenger && trip.priceEur != null ? 'συνεισφορά' : null,
        staleSince: stale,
        onRetry: _loading ? null : _load,
        onAction: matched
            ? () => _openPoint(trip)
            : (widget.onOpenTrip == null
                  ? null
                  : () => widget.onOpenTrip!(trip.id)),
      ),
      if (stale != null && matched) ...[
        const SizedBox(height: 10),
        _Note(
          icon: Icons.verified_user_outlined,
          text: passenger
              ? 'Η θέση σου δεν χάθηκε. Δείχνουμε ό,τι ξέραμε τελευταία μέχρι να επανέλθει το δίκτυο.'
              : 'Η διαδρομή σου δεν χάθηκε. Δείχνουμε ό,τι ξέραμε τελευταία μέχρι να επανέλθει το δίκτυο.',
        ),
      ],
      if (cancellable) ...[
        const SizedBox(height: 10),
        Row(
          children: [
            if (matched) ...[
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _openChat(trip),
                  child: const IconLabel(
                    icon: Icon(Icons.chat_bubble_outline_rounded, size: 17),
                    label: 'Μήνυμα',
                  ),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: Ink.red),
                onPressed: _busy ? null : () => _cancel(trip),
                child: const IconLabel(
                  icon: Icon(Icons.close_rounded, size: 17),
                  label: 'Ακύρωση',
                ),
              ),
            ),
          ],
        ),
      ],
    ];
  }

  Widget _requestTicket(RequestStatus request) {
    final state = request.status == 'asking'
        ? TripState.asking
        : TripState.open;
    final (fromName, fromArea) = splitLabel(request.originLabel);
    final (toName, toArea) = splitLabel(request.destinationLabel);
    final expires = request.askExpiresAt;
    return TripTicket(
      role: TicketRole.passenger,
      state: state,
      dayText: dayLine(request.windowStart),
      timeText:
          '${athensHm(request.windowStart)}–${athensHm(request.windowEnd)}',
      timeCaption: expires != null && state == TripState.asking
          ? 'απάντηση έως ${athensHm(expires)}'
          : 'αναχώρηση μεταξύ',
      fromName: fromName,
      fromArea: fromArea,
      toName: toName,
      toArea: toArea,
      onAction: widget.onOpenRequest == null
          ? null
          : () => widget.onOpenRequest!(request.id),
    );
  }
}

/// The trip state the server named, as the ticket draws it.
TripState tripStateOf(String status) => TripState.values.firstWhere(
  (s) => s.name == status,
  orElse: () => TripState.open,
);

/// 'Αλεξανδρούπολη · Λιμάνι' as the place ('Λιμάνι') and its area.
(String, String?) splitLabel(String label) {
  final parts = label.split(' · ').where((p) => p.trim().isNotEmpty).toList();
  if (parts.length < 2) return (label, null);
  return (parts.last, parts.sublist(0, parts.length - 1).join(' · '));
}

/// The first word of a name, for a greeting.
String firstName(String name) => name
    .trim()
    .split(RegExp(r'\s+'))
    .firstWhere((w) => w.isNotEmpty, orElse: () => '');

class _TopBar extends StatelessWidget {
  const _TopBar({required this.snapshot, required this.onBell});

  final HomeSnapshot? snapshot;
  final VoidCallback? onBell;

  @override
  Widget build(BuildContext context) {
    final name = snapshot?.userName ?? '';
    final pending = snapshot?.pendingActions.isNotEmpty ?? false;
    final greeting = athensNow().hour < 12 ? 'Καλημέρα,' : 'Καλησπέρα,';
    return Row(
      children: [
        if (name.isNotEmpty) ...[
          Avatar(initials: TicketParty(name: name).shownInitials),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                greeting,
                style: const TextStyle(color: Ink.muted, fontSize: 11.5),
              ),
              if (name.isNotEmpty)
                Text(
                  firstName(name),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
        ),
        Tooltip(
          message: 'Ειδοποιήσεις',
          child: Material(
            color: Ink.paper,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: Ink.line),
            ),
            child: InkWell(
              key: const Key('bell'),
              onTap: onBell,
              borderRadius: BorderRadius.circular(12),
              child: SizedBox.square(
                dimension: 40,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    const Icon(
                      Icons.notifications_none_rounded,
                      size: 19,
                      color: Ink.night,
                    ),
                    if (pending)
                      Positioned(
                        top: 9,
                        right: 10,
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: Ink.amber,
                            shape: BoxShape.circle,
                            border: Border.all(color: Ink.paper, width: 1.5),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The first read failed and there is nothing earlier to show.
class _FirstFailure extends StatelessWidget {
  const _FirstFailure({required this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const Icon(Icons.wifi_off_rounded, color: Ink.amberIcon, size: 30),
        const SizedBox(height: 10),
        const Text(
          'Δεν ενημερώθηκε',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        const Text(
          'Δεν φτάσαμε στον server. Οι κρατήσεις σου δεν χάθηκαν.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Ink.muted, fontSize: 13, height: 1.45),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: onRetry,
          child: const IconLabel(
            icon: Icon(Icons.refresh_rounded, size: 20, color: Ink.amber),
            label: 'Δοκίμασε ξανά',
          ),
        ),
      ],
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      color: Ink.muted,
      fontSize: 11.5,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.4,
    ),
  );
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: Ink.green),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: Ink.muted,
                fontSize: 12,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// «Θέλω θέση» and «Έχω θέση», as the two big tiles of an empty day.
class _RoleTiles extends StatelessWidget {
  const _RoleTiles({required this.onSearch, required this.onPublish});

  final VoidCallback? onSearch;
  final VoidCallback? onPublish;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _RoleTile(
              amber: true,
              icon: const SeatGlyph(size: 30, color: Ink.night),
              watermark: const SeatGlyph(size: 120, color: Color(0x1C0F1B2D)),
              title: 'Θέλω θέση',
              subtitle: 'Βρες οδηγό',
              onTap: onSearch,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _RoleTile(
              amber: false,
              icon: const WheelGlyph(size: 30),
              watermark: const WheelGlyph(size: 120, color: Color(0x1FF5A524)),
              title: 'Έχω θέση',
              subtitle: 'Πάρε κάποιον μαζί',
              onTap: onPublish,
            ),
          ),
        ],
      ),
    );
  }
}

class _RoleTile extends StatelessWidget {
  const _RoleTile({
    required this.amber,
    required this.icon,
    required this.watermark,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final bool amber;
  final Widget icon;

  /// The same glyph, large and faint, cut off in the bottom right corner.
  final Widget watermark;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fg = amber ? Ink.night : Colors.white;
    return Material(
      color: amber ? Ink.amber : Ink.night,
      borderRadius: BorderRadius.circular(Ink.radiusTile),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            Positioned(
              right: -26,
              bottom: -30,
              child: IgnorePointer(child: ExcludeSemantics(child: watermark)),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 150),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: amber
                            ? const Color(0x59FFFFFF)
                            : const Color(0x1AFFFFFF),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: icon,
                    ),
                    const SizedBox(height: 16),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            color: fg,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          subtitle,
                          style: TextStyle(
                            color: fg.withValues(alpha: 0.75),
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The two roles again, small, under a trip: crisp paper buttons, so they
/// read as ready rather than as the main action.
class _RoleButtons extends StatelessWidget {
  const _RoleButtons({required this.onSearch, required this.onPublish});

  final VoidCallback? onSearch;
  final VoidCallback? onPublish;

  static final ButtonStyle _style = OutlinedButton.styleFrom(
    backgroundColor: Ink.paper,
    foregroundColor: Ink.ink,
    side: const BorderSide(color: Ink.line),
    minimumSize: const Size(0, 46),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Ink.radiusControl),
    ),
    textStyle: const TextStyle(
      fontFamily: Ink.sans,
      fontSize: 13.5,
      fontWeight: FontWeight.w700,
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: onSearch,
            style: _style,
            child: const IconLabel(
              icon: SeatGlyph(size: 18, filled: true),
              label: 'Θέλω θέση',
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton(
            onPressed: onPublish,
            style: _style,
            child: const IconLabel(
              icon: WheelGlyph(size: 18),
              label: 'Έχω θέση',
            ),
          ),
        ),
      ],
    );
  }
}

/// A passenger asking the driver for a seat: one card, one answer.
class _AskCard extends StatelessWidget {
  const _AskCard({required this.action, required this.onAnswer});

  final HomeAction action;
  final VoidCallback? onAnswer;

  @override
  Widget build(BuildContext context) {
    final seats = action.seats == 1 ? '1 θέση' : '${action.seats} θέσεις';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Ink.amberSoft,
        borderRadius: BorderRadius.circular(Ink.radiusCard),
        border: Border.all(color: const Color(0xFFF5D9A6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Avatar(
                initials: TicketParty(name: action.passengerName).shownInitials,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${action.passengerName} ζητά θέση',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '$seats · απάντηση έως ${athensHm(action.expiresAt)}',
                      style: const TextStyle(
                        color: Ink.amberInk,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: onAnswer,
            child: IconLabel(
              icon: const Icon(
                Icons.mark_chat_unread_outlined,
                size: 20,
                color: Ink.amber,
              ),
              label: tripActionText(TicketRole.driver, TripState.asking),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavBar extends StatelessWidget {
  const _NavBar({required this.selected, required this.onSelected});

  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return NavigationBarTheme(
      data: NavigationBarThemeData(
        backgroundColor: Ink.paper,
        indicatorColor: Ink.amberSoft,
        surfaceTintColor: Colors.transparent,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: Ink.sans,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: states.contains(WidgetState.selected)
                ? Ink.night
                : Ink.muted,
          ),
        ),
      ),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Ink.line)),
        ),
        child: NavigationBar(
          height: 64,
          selectedIndex: selected,
          onDestinationSelected: onSelected,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined, color: Ink.muted),
              selectedIcon: Icon(Icons.home_rounded, color: Ink.night),
              label: 'Αρχική',
            ),
            NavigationDestination(
              icon: RouteGlyph(color: Ink.muted),
              selectedIcon: RouteGlyph(color: Ink.night, filled: true),
              label: 'Διαδρομές μου',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline_rounded, color: Ink.muted),
              selectedIcon: Icon(Icons.person_rounded, color: Ink.night),
              label: 'Προφίλ',
            ),
          ],
        ),
      ),
    );
  }
}
