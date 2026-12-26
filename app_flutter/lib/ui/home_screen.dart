import 'dart:async';

import 'package:flutter/material.dart' hide Ink;

import '../core/athens_time.dart';
import '../core/format.dart';
import '../data/api.dart';
import '../data/models.dart';
import '../data/trip_cache.dart';
import '../platform/position.dart';
import 'chat_screen.dart';
import 'contact/safety_prompt.dart';
import 'drive_screen.dart';
import 'journeys_screen.dart';
import 'map/carpool_map.dart';
import 'map/map_spec.dart';
import 'meeting_point_screen.dart';
import 'messages.dart';
import 'news/news_screen.dart';
import 'profile_screen.dart';
import 'radar/radar_screen.dart';
import 'road/drawings.dart';
import 'road/tokens.dart';
import 'road/widgets.dart';
import 'search_screen.dart';
import 'theme.dart';
import 'trip_ticket.dart';
import 'voice/voice_bar.dart';
import 'voice/voice_service.dart';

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
    this.locate = knownPosition,
    this.onPublishTo,
  });

  final Api api;

  /// The map of «Δες το σημείο»; nothing on this screen draws one by itself.
  final MapBuilder mapBuilder;
  final void Function(String id)? onOpenTrip;
  final void Function(String id)? onOpenAsk;
  final void Function(String id)? onOpenRequest;
  final VoidCallback? onSearch;
  final VoidCallback? onPublish;

  /// «Έχω θέση» with a sign picked. Without it, [onPublish] opens a blank form.
  final void Function(Place destination)? onPublishTo;

  /// Where the phone is, for the signs. Never prompts.
  final Future<({double lat, double lon})?> Function() locate;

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

  /// The signs, when the phone may say where it is.
  List<PopularPlace> _places = const [];

  /// «Έχω θέση» rather than «Θέλω θέση» on the sheet.
  bool _driving = false;
  bool _subscribed = false;
  int _tab = 0;

  /// The tabs stay alive while switching. A pushed screen closing or a change
  /// made here marks them stale; the next visit reads them again in place.
  int _journeysTick = 0;
  int _profileTick = 0;
  bool _journeysStale = false;
  bool _profileStale = false;
  int _radarTick = 0;
  Widget? _radarTab;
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
      } else if (_tab == 2) {
        _radarTick++;
        _radarTab = _radarWidget();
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
      _places = const [];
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
      _loadPlaces(generation, session);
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

  /// The signs are decoration with a purpose: a failure just leaves them out.
  Future<void> _loadPlaces(int generation, int session) async {
    try {
      final at = await widget.locate();
      final places = at == null
          ? const <PopularPlace>[]
          : await widget.api.popularPlaces(at.lat, at.lon);
      if (!mounted || generation != _generation || session != widget.api.session) {
        return;
      }
      setState(() => _places = places);
    } catch (_) {}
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
      if (tab == 2) {
        if (_radarTab != null) _radarTick++;
        _radarTab = _radarWidget();
      }
      if (tab == 3 && (_profileTab == null || _profileStale)) {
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

  Widget _radarWidget() => RadarScreen(
    key: const ValueKey('radar'),
    api: widget.api,
    onRequested: widget.onOpenRequest,
    refreshTick: _radarTick,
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
        unawaited(TripCache.shared.remove(trip.id));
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
          RefreshIndicator(
            onRefresh: _load,
            child: ListView(padding: EdgeInsets.zero, children: _home()),
          ),
          _journeysTab ?? const SizedBox.shrink(),
          _radarTab ?? const SizedBox.shrink(),
          _profileTab ?? const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: RoadTabBar(
        tabs: const [
          RoadTab('House', 'Αρχική'),
          RoadTab('Route', 'Διαδρομές'),
          RoadTab('Radar', 'Ραντάρ'),
          RoadTab('UserRound', 'Εγώ'),
        ],
        selected: _tab,
        onSelected: _selectTab,
        onMic: VoiceScope.of(context) == null
            ? null
            : () => openVoice(context, widget.api, listen: true),
      ),
    );
  }

  /// The dusk, what sits on it, and the sheet under it.
  List<Widget> _home() {
    final snapshot = _snapshot;
    final updated = _updatedAt;
    final stale = _failed && updated != null ? sinceText(updated) : null;
    final trip = snapshot?.nextTrip;
    final quiet = snapshot != null && snapshot.isEmpty;

    final sheet = <Widget>[];
    if (snapshot == null) {
      sheet.add(const SizedBox(height: 24));
      if (_loading && !_failed) {
        sheet.add(const Center(child: CircularProgressIndicator()));
      } else {
        sheet.add(_FirstFailure(onRetry: _loading ? null : _load));
      }
    } else {
      if (stale != null && trip == null) {
        sheet.addAll([
          StaleBanner(since: stale, onRetry: _loading ? null : _load),
          const SizedBox(height: 12),
        ]);
      }
      for (final action in snapshot.pendingActions) {
        sheet.addAll([
          _AskCard(
            action: action,
            onAnswer: widget.onOpenAsk == null
                ? null
                : () => widget.onOpenAsk!(action.askId),
          ),
          const SizedBox(height: 12),
        ]);
      }
      if (trip != null) {
        sheet.addAll(_tripCard(trip, stale));
        if (tripStateOf(trip.status) == TripState.matched) {
          sheet.add(SafetyPrompt(
            key: ValueKey('safety-${trip.id}'),
            api: widget.api,
            tripId: trip.id,
            departs: trip.departEarliest,
            myName: snapshot.userName,
            version: snapshot,
          ));
        }
      }
      final request = snapshot.openRequest;
      if (request != null) {
        sheet.addAll([const SizedBox(height: 12), _requestCard(request)]);
      }
      if (quiet) {
        sheet.addAll([
          _RoleSwitch(
            driving: _driving,
            onChanged: (v) => setState(() => _driving = v),
          ),
          const SizedBox(height: 12),
          _WhereTo(onTap: () => _start(null)),
        ]);
      } else {
        sheet.addAll([
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: RoadButton('Θέλω θέση',
                    icon: 'Hand',
                    kind: RoadButtonKind.quiet,
                    onPressed: widget.onSearch),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: RoadButton('Έχω θέση',
                    icon: 'Car',
                    kind: RoadButtonKind.quiet,
                    onPressed: widget.onPublish),
              ),
            ],
          ),
        ]);
      }
      sheet.addAll(_recentRoutesSection(snapshot.recentRoutes));
    }

    return [
      _Hero(
        signs: quiet ? _places : const [],
        onSign: (p) => _start(p),
        onBell: snapshot == null ? null : _openNews,
        pending: snapshot?.pendingActions.isNotEmpty ?? false,
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: sheet,
        ),
      ),
    ];
  }

  /// A sign or «Πού πας;»: a search, or an offer when «Έχω θέση» is picked.
  void _start(PopularPlace? sign) {
    if (_driving) {
      final publishTo = widget.onPublishTo;
      if (sign != null && publishTo != null) {
        publishTo(sign.place);
      } else {
        widget.onPublish?.call();
      }
      return;
    }
    if (sign == null) {
      widget.onSearch?.call();
      return;
    }
    _push(SearchScreen(
      api: widget.api,
      onRequested: widget.onOpenRequest,
      initialDestination: sign.place,
    ));
  }

  List<Widget> _recentRoutesSection(List<RecentRoute> routes) {
    if (routes.isEmpty) return const [];
    return [
      const SizedBox(height: 16),
      for (final route in routes)
        RoadRow(
          icon: 'Repeat',
          title: '${route.originLabel} → ${route.destinationLabel}',
          sub: route.driverName,
          onTap: () => _searchRecent(route),
          trailing: TextButton(
            onPressed: _busy ? null : () => _againRecent(route),
            child: const Text('Ξανά'),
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

  void _openNews() => _push(
    NewsScreen(
      api: widget.api,
      onOpenAsk: widget.onOpenAsk,
      onOpenTrip: widget.onOpenTrip,
      onOpenMe: () {
        Navigator.of(context).pop();
        _selectTab(3);
      },
    ),
  );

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

    String? who;
    String? car;
    if (passenger && trip.driverName != null) {
      who = trip.driverName;
      car = [trip.carModel, trip.carColor]
          .whereType<String>()
          .where((s) => s.isNotEmpty)
          .join(' · ');
    } else if (!passenger && trip.passengerCount > 0) {
      final n = trip.passengerCount;
      who = n == 1 ? '1 επιβάτης' : '$n επιβάτες';
      car = trip.seatsFree == 0
          ? 'Γεμάτο'
          : (trip.seatsFree == 1
              ? '1 θέση ελεύθερη'
              : '${trip.seatsFree} θέσεις ελεύθερες');
    }

    final open = matched
        ? () => _openPoint(trip)
        : (widget.onOpenTrip == null ? null : () => widget.onOpenTrip!(trip.id));

    return [
      if (stale != null) ...[
        StaleBanner(since: stale, onRetry: _loading ? null : _load),
        const SizedBox(height: 10),
      ],
      _TripCard(
        status: tripStatusText(role, state),
        day: dayLine(pickup),
        time: athensHm(pickup),
        caption: until == null ? what : '$what · $until',
        toName: toName.isEmpty ? 'Προορισμός' : toName,
        toArea: toArea,
        fromName: fromName.isEmpty ? 'Αφετηρία' : fromName,
        fromArea: fromArea,
        who: who,
        car: car == null || car.isEmpty ? null : car,
        amount: passenger && trip.priceEur != null ? eur(trip.priceEur!) : null,
        action: tripActionText(role, state),
        onOpen: open,
      ),
      if (stale != null && matched) ...[
        const SizedBox(height: 10),
        _Note(
          text: passenger
              ? 'Η θέση σου δεν χάθηκε. Δείχνουμε ό,τι ξέραμε τελευταία μέχρι να επανέλθει το δίκτυο.'
              : 'Η διαδρομή σου δεν χάθηκε. Δείχνουμε ό,τι ξέραμε τελευταία μέχρι να επανέλθει το δίκτυο.',
        ),
      ],
      if (cancellable) ...[
        const SizedBox(height: 10),
        if (matched) ...[
          RoadButton('Μήνυμα',
              icon: 'MessageCircle',
              kind: RoadButtonKind.quiet,
              onPressed: () => _openChat(trip)),
          const SizedBox(height: 6),
        ],
        if (!passenger) ...[
          RoadButton('Οδηγώ',
              icon: 'Car',
              kind: RoadButtonKind.quiet,
              onPressed: () => _push(DriveScreen(
                    api: widget.api,
                    tripId: trip.id,
                    destination: toName.isEmpty ? 'Προορισμός' : toName,
                    departs: trip.departEarliest,
                  ))),
          const SizedBox(height: 6),
        ],
        TextButton(
          onPressed: _busy ? null : () => _cancel(trip),
          style: TextButton.styleFrom(
              foregroundColor: Road.of(context).bad,
              minimumSize: const Size.fromHeight(48)),
          child: const Text('Ακύρωση'),
        ),
      ],
    ];
  }

  Widget _requestCard(RequestStatus request) {
    final state =
        request.status == 'asking' ? TripState.asking : TripState.open;
    final (fromName, fromArea) = splitLabel(request.originLabel);
    final (toName, toArea) = splitLabel(request.destinationLabel);
    final expires = request.askExpiresAt;
    return _TripCard(
      status: tripStatusText(TicketRole.passenger, state),
      day: dayLine(request.windowStart),
      time:
          '${athensHm(request.windowStart)}–${athensHm(request.windowEnd)}',
      caption: expires != null && state == TripState.asking
          ? 'απάντηση έως ${athensHm(expires)}'
          : 'αναχώρηση μεταξύ',
      toName: toName,
      toArea: toArea,
      fromName: fromName,
      fromArea: fromArea,
      action: tripActionText(TicketRole.passenger, state),
      onOpen: widget.onOpenRequest == null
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

/// The dusk at the top: signs to places people go from here, and the bell.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.signs,
    required this.onSign,
    required this.onBell,
    required this.pending,
  });

  final List<PopularPlace> signs;
  final ValueChanged<PopularPlace> onSign;
  final VoidCallback? onBell;
  final bool pending;

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: signs.isEmpty ? 140 : 220),
      child: Stack(
        children: [
          const Positioned.fill(child: RoadSky()),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: signs.isEmpty
                        ? const SizedBox.shrink()
                        : DecoratedBox(
                            position: DecorationPosition.foreground,
                            decoration: BoxDecoration(
                              border: Border.all(color: Colors.white, width: 3),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (final p in signs)
                                    RoadSign(
                                      square: true,
                                      place: p.label,
                                      right: '${p.km}',
                                      rightSub: p.ridesLastMonth == null
                                          ? null
                                          : '${p.ridesLastMonth} ταξίδια/μήνα',
                                      onTap: () => onSign(p),
                                    ),
                                ],
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(width: 12),
                  Badge(
                    isLabelVisible: pending,
                    backgroundColor: Road.yellow,
                    child: IconButton.filled(
                      key: const Key('bell'),
                      tooltip: 'Ειδοποιήσεις',
                      onPressed: onBell,
                      style: IconButton.styleFrom(
                        backgroundColor: r.raise,
                        disabledBackgroundColor: r.raise,
                      ),
                      icon: RoadIcon('Bell', color: r.ink),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoleSwitch extends StatelessWidget {
  const _RoleSwitch({required this.driving, required this.onChanged});

  final bool driving;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    Widget half(String icon, String label, bool value) {
      final on = driving == value;
      final color = on ? r.link : r.text2;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: Material(
            color: on ? r.raise : Colors.transparent,
            elevation: on ? 1 : 0,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => onChanged(value),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    RoadIcon(icon, size: 20, color: color),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(label,
                          style: TextStyle(
                              color: color,
                              fontSize: 17,
                              fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
          color: r.fill, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          half('Hand', 'Θέλω θέση', false),
          half('Car', 'Έχω θέση', true),
        ],
      ),
    );
  }
}

class _WhereTo extends StatelessWidget {
  const _WhereTo({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    return Material(
      color: r.bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: r.blue, width: 2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: Row(
            children: [
              const Expanded(
                child: Text('Πού πας;',
                    style:
                        TextStyle(fontSize: 30, fontWeight: FontWeight.w700)),
              ),
              RoadIcon('ArrowRight', size: 26, color: r.link),
            ],
          ),
        ),
      ),
    );
  }
}

/// The next trip, or the request still out: the destination's sign, the time,
/// who, and the one thing to do.
class _TripCard extends StatelessWidget {
  const _TripCard({
    required this.status,
    required this.day,
    required this.time,
    required this.caption,
    required this.toName,
    required this.fromName,
    required this.action,
    required this.onOpen,
    this.toArea,
    this.fromArea,
    this.who,
    this.car,
    this.amount,
  });

  final String status;
  final String day;
  final String time;
  final String caption;
  final String toName;
  final String? toArea;
  final String fromName;
  final String? fromArea;
  final String? who;
  final String? car;
  final String? amount;
  final String action;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    Widget muted(String text) =>
        Text(text, style: TextStyle(color: r.text2, fontSize: 15));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            border: Border.all(color: r.blue, width: 2),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RoadSign(square: true, place: toArea ?? toName),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(status,
                        style: const TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w700)),
                    muted(day),
                    const SizedBox(height: 8),
                    Text(time,
                        style: const TextStyle(
                            fontFamily: Road.condensed,
                            fontSize: 52,
                            height: 1,
                            fontWeight: FontWeight.w700)),
                    muted(caption),
                    const SizedBox(height: 8),
                    Text(fromName,
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w600)),
                    if (fromArea != null) muted(fromArea!),
                    if (toArea != null) muted('Προς $toName'),
                    if (who != null) ...[
                      Divider(height: 24, color: r.line),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(who!,
                                    style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w600)),
                                if (car != null) muted(car!),
                              ],
                            ),
                          ),
                          if (amount != null)
                            Text(amount!,
                                style: const TextStyle(
                                    fontFamily: Road.condensed,
                                    fontSize: 26,
                                    fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        RoadButton(action, onPressed: onOpen),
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
    final r = Road.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RoadIcon('WifiOff', size: 30, color: r.text2),
        const SizedBox(height: 10),
        const Text('Δεν ενημερώθηκε',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('Δεν φτάσαμε στον server. Οι κρατήσεις σου δεν χάθηκαν.',
            textAlign: TextAlign.center,
            style: TextStyle(color: r.text2, fontSize: 15)),
        const SizedBox(height: 16),
        RoadButton('Δοκίμασε ξανά', onPressed: onRetry),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Text(text,
      style: TextStyle(color: Road.of(context).text2, fontSize: 14));
}

/// A passenger asking the driver for a seat: one card, one answer.
class _AskCard extends StatelessWidget {
  const _AskCard({required this.action, required this.onAnswer});

  final HomeAction action;
  final VoidCallback? onAnswer;

  @override
  Widget build(BuildContext context) {
    final r = Road.of(context);
    final seats = action.seats == 1 ? '1 θέση' : '${action.seats} θέσεις';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: r.blue, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${action.passengerName} ζητά θέση',
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          Text('$seats · απάντηση έως ${athensHm(action.expiresAt)}',
              style: TextStyle(color: r.text2, fontSize: 15)),
          const SizedBox(height: 12),
          RoadButton(tripActionText(TicketRole.driver, TripState.asking),
              onPressed: onAnswer),
        ],
      ),
    );
  }
}
