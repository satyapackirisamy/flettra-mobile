import 'dart:async';
import '../theme/flettra_colors.dart';
import '../theme/app_typography.dart';

import 'package:dio/dio.dart' show CancelToken, DioException, DioExceptionType;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../services/api_hazards.dart';
import '../services/api_service.dart';
import '../services/api_signals.dart';
import '../services/auth_service.dart';
import '../services/live_ride_session.dart';
import '../services/live_socket.dart';
import '../services/nearby_poi_service.dart';
import '../services/offline_outbox.dart';
import '../services/offline_rides.dart';
import '../services/ride_hazards.dart';
import '../services/ride_talk.dart';
import '../services/signal_feed.dart';
import '../services/signal_speech.dart';
import '../widgets/avatar.dart';
import '../widgets/live/film_map.dart';
import '../widgets/live/hazard_card.dart';
import '../widgets/live/hazard_pins.dart';
import '../widgets/live/hazard_report_sheet.dart';
import '../widgets/live/live_banners.dart';
import '../widgets/live/live_map_view.dart';
import '../widgets/live/live_ride_panel.dart';
import '../widgets/live/map_look_sheet.dart';
import '../widgets/live/pin_glide.dart';
import '../widgets/live/poi_pin.dart';
import '../widgets/live/ride_chat_page.dart';
import '../widgets/live/signal_banner.dart';
import '../widgets/live/signal_sheet.dart';
import '../widgets/live/sos_sheet.dart';
import '../widgets/live/talk_ring_pin.dart';
import '../widgets/offline/offline_notices.dart';
import '../widgets/ride_talk/ride_talk_pill.dart';
import '../widgets/ride_talk/talking_ring.dart';
import '../utils/car_ride.dart';
import '../utils/lagging_riders.dart';
import '../utils/live_route.dart';
import '../utils/ride_schedule.dart';
import '../utils/ride_talk_models.dart';
import '../utils/road_hazard.dart';
import '../utils/signal_models.dart';
import '../utils/snackbar_helper.dart';
import '../utils/user_display.dart';
import '../utils/map_view_pref.dart';
import '../theme/app_spacing.dart';
import '../widgets/motion.dart';
import '../services/usage_data.dart';

/// The group's live map: everyone's position on the ride, places nearby, the
/// rider's own sharing switch, SOS, and a word when someone drops back.
///
/// Positions come from [LiveRideSession], which keeps running after this
/// screen closes; the screen holds the session on its ride while open, even
/// when the ride is paused. Opening it asks for location permission once, as
/// it always has; nothing else here asks unless the rider taps.
class GroupLiveMapScreen extends StatefulWidget {
  final String rideId;

  /// The ride as the ride page has it. Without it the screen loads it.
  final Map<String, dynamic>? ride;
  final List<Map<String, dynamic>> participants;
  final String? currentUserId;
  final String? destinationName;
  final String? originName;

  /// Centre on this rider once their position is known, as from an SOS.
  final String? focusUserId;

  /// For tests; the app's session otherwise.
  final LiveRideSession? session;

  /// For tests; the real SOS calls otherwise.
  final SosActions? sosActions;

  /// For tests; the session's road hazard calls otherwise.
  final HazardApi? hazardApi;

  /// For tests; the app's ride talk otherwise.
  final RideTalk? talk;

  /// For tests; the real quick signal calls otherwise.
  final SignalApi? signalApi;

  /// For tests; the app's own reading aloud otherwise.
  final SignalSpeech? signalSpeech;

  /// For tests; the phone's clock otherwise. The quick signals keep time by
  /// it: a banner's minute, and "2 min ago".
  final DateTime Function()? signalClock;

  const GroupLiveMapScreen({
    super.key,
    required this.rideId,
    this.ride,
    this.participants = const [],
    this.currentUserId,
    this.destinationName,
    this.originName,
    this.focusUserId,
    this.session,
    this.sosActions,
    this.hazardApi,
    this.talk,
    this.signalApi,
    this.signalSpeech,
    this.signalClock,
  });

  /// Off in widget tests, where Google's map cannot be drawn: a plain
  /// stand-in takes its place.
  @visibleForTesting
  static bool showGoogleMap = true;

  /// The phone's last known position for the place chips. Replaceable in
  /// tests; never asks for permission.
  @visibleForTesting
  static Future<LivePoint?> Function() lastKnownPosition = _readLastKnown;

  static Future<LivePoint?> _readLastKnown() async {
    try {
      final access = await const GeolocatorLocationSource().access();
      if (access != LiveLocationAccess.granted) return null;
      final p = await Geolocator.getLastKnownPosition();
      return p == null ? null : (lat: p.latitude, lng: p.longitude);
    } catch (_) {
      return null;
    }
  }

  /// The maps that are open now, for [isOnTop].
  static final Set<_GroupLiveMapScreenState> _open = {};

  /// A tap on [hazardId]'s marker, for widget tests: Google's map, and so
  /// its markers, cannot be drawn there.
  @visibleForTesting
  static void debugTapHazard(String hazardId) {
    for (final s in _open.toList()) {
      if (s.mounted) s._selectHazard(hazardId);
    }
  }

  /// A `rideSignal` or `rideSignalAck` as the ride's live room would send
  /// it, for widget tests: there is no socket there.
  @visibleForTesting
  static void debugReceiveSignal(String event, dynamic data) {
    for (final s in _open.toList()) {
      if (!s.mounted) continue;
      event == 'rideSignalAck'
          ? s._signals?.receiveAck(data)
          : s._signals?.receive(data);
    }
  }

  /// True when a full map of [rideId] is the page in front, so a tap on the
  /// lock-screen tracker does not open a second one over it.
  static bool isOnTop(String rideId) => _open.any((s) =>
      s.mounted &&
      s.widget.rideId == rideId &&
      (ModalRoute.of(s.context)?.isCurrent ?? false));

  @override
  State<GroupLiveMapScreen> createState() => _GroupLiveMapScreenState();
}

class _GroupLiveMapScreenState extends State<GroupLiveMapScreen>
    with TickerProviderStateMixin {
  GoogleMapController? _mapController;
  late final LiveRideSession _session = widget.session ?? LiveRideSession.instance;

  Map<String, dynamic>? _ride;
  String? _myId;
  bool _holding = false;

  // ── Member tracking ────────────────────────────────────────────────────────
  /// Each rider and their pin bitmap. Where a pin is drawn comes from
  /// [_glider], which slides it to each new fix without a new bitmap.
  List<(LiveMapMarker, BitmapDescriptor)> _memberPins = const [];
  late final PinGlider _glider = PinGlider(vsync: this);

  /// Initials at once, each rider's photo in their place once it loads.
  late final LiveRiderPins _riderPins = LiveRiderPins(onPhoto: () {
    if (!mounted) return;
    _markerKey = '';
    _rebuildMarkers();
  });
  int _markerGen = 0;
  String _markerKey = '';

  // ── Ride talk on the map ───────────────────────────────────────────────────
  /// Who is on air comes from here, and from nowhere else (see
  /// [RideTalk.onAir]).
  late final RideTalk _talk = widget.talk ?? RideTalk.instance;

  /// The rings round the pins of riders who are on air, with their tags.
  /// Markers of their own under and over the pins: a pin's bitmap is not
  /// drawn again when its rider talks.
  List<TalkRingPin> _talkPins = const [];
  String _talkKey = '';
  int _talkGen = 0;

  /// Steps the halo through its kept frames while a ring is showing.
  late final TalkRingPulse _talkPulse = TalkRingPulse(vsync: this);
  String? _selectedMemberId;
  bool _mapReady = false;
  bool _framedOnce = false;
  String? _focusPending;

  /// Rereads the "not moving" and age figures while the screen is open.
  Timer? _tick;

  /// The bottom panel's height, so the map keeps its controls and Google's
  /// attribution above it.
  final GlobalKey _panelKey = GlobalKey();
  double _panelHeight = 240;

  /// How the map is drawn: the dark map, Google's light one, or satellite
  /// imagery with road and place names over it. Remembered between visits,
  /// and shared with the app's other maps.
  MapLook get _look => mapLook.value;

  /// The zoom the road ahead's dots were last sized for (see
  /// [filmAheadPattern]).
  double _dotsZoom = 5;

  /// Where the route starts and ends, labelled, on the dark map.
  Set<Marker> _placeMarkers = const {};
  String _placeKey = '';

  // ── POI overlay ───────────────────────────────────────────────────────────
  String? _activeCategoryKey;
  List<PoiResult> _pois = [];
  bool _poisLoading = false;

  /// The search could not be made, or there was nowhere to search from: the
  /// line to show instead of results. Not the same as "nothing nearby".
  String? _poisError;

  /// How far the last search looked, for "No fuel stations within 10 km".
  int _poisRadiusM = NearbyPoiService.nearbyRadiusM;

  /// "Near the start point, Bengaluru" when the search fell back to where
  /// the ride starts.
  String? _poisOriginNote;
  Set<Marker> _poiMarkers = {};
  PoiResult? _nextOnRoute;
  CancelToken? _poiCancelToken;

  // ── Road hazards ──────────────────────────────────────────────────────────

  /// The hazards of a ride the map only shows. A ride it runs has the
  /// session's, which go on hearing of new ones after the map closes.
  RideHazards? _ownHazards;
  late final HazardPinFader _hazardFader = HazardPinFader(vsync: this);
  HazardPinSet? _hazardPins;
  String _hazardPinsKey = '';
  String? _selectedHazardId;

  /// Placing a report's pin by hand: the map moves under a pin fixed at its
  /// centre. Holds what the rider had filled in, to come back to.
  HazardDraft? _placing;

  /// Where the map is looking, as Google last said. With the bottom padding
  /// this is the middle of the map above the panel: where the pin stands.
  LatLng _cameraTarget = const LatLng(20.5937, 78.9629);
  double _cameraZoom = 5;

  /// A pin placed from further out than this could be a street away.
  static const double _placeZoom = 13;

  static const Set<String> _over = {'completed', 'cancelled', 'canceled', 'deleted'};

  /// Hazards are for the people on a ride that has not ended: they see
  /// them, report them and answer them.
  bool get _hazardsOn => _ride != null && _isMember && !_over.contains(_status);

  RideHazards? get _hazardStore =>
      !_hazardsOn ? null : (_mine ? _session.hazards : _ownHazards);

  bool get _zoomedIn =>
      !GroupLiveMapScreen.showGoogleMap || _cameraZoom >= _placeZoom;

  /// A read-only map (a ride not started yet, or paused) reads the ride's
  /// hazards itself.
  void _ensureOwnHazards() {
    if (_mine || !_hazardsOn || _ownHazards != null) return;
    _ownHazards = RideHazards(
        rideId: widget.rideId, api: widget.hazardApi ?? _session.hazardApi)
      ..addListener(_onHazards);
    unawaited(_ownHazards!.refresh());
  }

  void _onHazards() {
    if (!mounted) return;
    setState(() {});
    _syncHazards();
  }

  /// Hands the markers what the map should show now: new reports fade in,
  /// cleared ones and ones that ran out fade away. An open card closes with
  /// its report.
  void _syncHazards() {
    if (!mounted) return;
    final store = _hazardStore;
    _hazardFader.sync(store?.active ?? const <RoadHazard>[],
        reduced: prefersReducedMotion(context));
    final selected = _selectedHazardId;
    if (selected != null && store?.byId(selected) == null) {
      setState(() => _selectedHazardId = null);
    }
    unawaited(_loadHazardPins());
  }

  Future<void> _loadHazardPins() async {
    if (!GroupLiveMapScreen.showGoogleMap || !mounted) return;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final look = _look;
    final key = '${Theme.of(context).brightness.name}|${look.name}|$ratio';
    if (key == _hazardPinsKey) return;
    _hazardPinsKey = key;
    final pins = await HazardPinSet.load(mapColorsFor(context, look),
        pixelRatio: ratio);
    if (!mounted || key != _hazardPinsKey) return;
    setState(() => _hazardPins = pins);
  }

  /// The hazard markers as they are drawn this frame.
  Set<Marker> _hazardMarkersNow() {
    final pins = _hazardPins;
    if (pins == null) return const {};
    return {
      for (final d in _hazardFader.drawn)
        Marker(
          markerId: MarkerId('hazard_${d.hazard.id}'),
          position: LatLng(d.hazard.lat, d.hazard.lng),
          icon: pins.of(d.hazard, selected: d.hazard.id == _selectedHazardId),
          alpha: d.alpha,
          // Above the riders, and clear of my own avatar when it would hide
          // under it: a report made where I stand is right under me.
          anchor: hazardPinAnchor(
              lat: d.hazard.lat,
              lng: d.hazard.lng,
              me: _mine ? _session.myPosition : null,
              zoom: _cameraZoom,
              selected: d.hazard.id == _selectedHazardId),
          zIndexInt: d.hazard.id == _selectedHazardId
              ? hazardMarkerSelectedZ
              : hazardMarkerZ,
          consumeTapEvents: true,
          onTap: d.leaving ? null : () => _selectHazard(d.hazard.id),
        ),
    };
  }

  /// Which hazard markers are moved off my avatar at this zoom.
  String _nudgedHazards() {
    if (!_mine) return '';
    final me = _session.myPosition;
    return [
      for (final d in _hazardFader.drawn)
        if (hazardPinAnchor(
                lat: d.hazard.lat,
                lng: d.hazard.lng,
                me: me,
                zoom: _cameraZoom) !=
            const Offset(0.5, 0.5))
          d.hazard.id,
    ].join(',');
  }

  /// A tap on a hazard's marker opens its card, and a second tap closes it.
  /// [show], from the heads-up banner, always opens it and moves the map
  /// there.
  void _selectHazard(String id, {bool show = false}) {
    final h = _hazardStore?.byId(id);
    if (h == null || _placing != null) return;
    setState(() {
      _selectedHazardId = (_selectedHazardId == id && !show) ? null : id;
      _selectedMemberId = null;
    });
    if (show) {
      _mapController?.animateCamera(
          CameraUpdate.newLatLngZoom(LatLng(h.lat, h.lng), 14));
    }
  }

  Future<void> _voteHazard(String id, HazardVote vote) async {
    final store = _hazardStore;
    if (store == null) return;
    final out = await store.vote(id, vote);
    if (mounted) _sayHazard(out);
  }

  Future<void> _removeHazard(String id) async {
    final store = _hazardStore;
    if (store == null) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Remove this report?'),
        content: const Text("It comes off every rider's map."),
        // As every confirmation that takes something away (Delete ride,
        // Leave circle, Sign out): two quiet buttons on one line, the safe
        // one plain and the one that removes in the danger colour.
        actions: [
          TextButton(
              key: const Key('hazard-remove-keep'),
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Keep')),
          TextButton(
              key: const Key('hazard-remove-confirm'),
              onPressed: () => Navigator.pop(dialog, true),
              style: TextButton.styleFrom(foregroundColor: context.c.bad),
              child: const Text('Remove')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final out = await store.remove(id);
    if (mounted) _sayHazard(out);
  }

  void _sayHazard(HazardOutcome out) {
    final message = out.message;
    switch (out.result) {
      case HazardResult.done:
        break;
      case HazardResult.cleared:
        Haptic.success();
        if (message != null) showSuccess(context, message);
      case HazardResult.gone:
        if (message != null) showSuccess(context, message);
      case HazardResult.failed:
        if (message != null) {
          Haptic.warning();
          showError(context, message);
        }
    }
  }

  /// The "Report" button, and the way back from placing the pin. Reports
  /// from my shared position when that is fresh, else from a pin placed by
  /// hand. Never asks for location.
  Future<void> _openReport([HazardDraft draft = const HazardDraft()]) async {
    final store = _hazardStore;
    if (store == null) return;
    setState(() {
      _selectedHazardId = null;
      _selectedMemberId = null;
    });
    final result = await showHazardReportSheet(
      context,
      draft: draft,
      position: () => _mine ? _session.currentPosition() : null,
      onReport: ({required kind, required lat, required lng, note}) =>
          store.report(kind: kind, lat: lat, lng: lng, note: note),
    );
    if (!mounted || result == null) return;
    final place = result.placePin;
    if (place != null) {
      _startPlacing(place);
      return;
    }
    final merged = result.reported?.merged ?? false;
    final waiting = result.reported?.hazard.id
            .startsWith(OfflineOutbox.waitingPrefix) ??
        false;
    showSuccess(
        context,
        waiting
            ? "Saved on your phone. It goes out when you're back online."
            : merged
                ? 'Already reported nearby. Your confirmation was added.'
                : 'Reported. Riders on this road can see it now.');
    _syncHazards();
  }

  void _startPlacing(HazardDraft draft) {
    setState(() => _placing = draft);
    // Start close enough to tell one road from the next: at the spot picked
    // before, else where I am, when either is known.
    final me = _mine ? _session.myPosition : null;
    final from = draft.spot ?? me;
    if (from != null && (draft.spot != null || _cameraZoom < _placeZoom)) {
      _mapController?.animateCamera(
          CameraUpdate.newLatLngZoom(LatLng(from.lat, from.lng), 15));
    }
  }

  void _usePlacedSpot() {
    final draft = _placing;
    if (draft == null || !_zoomedIn) return;
    final spot = (lat: _cameraTarget.latitude, lng: _cameraTarget.longitude);
    if (!hazardInIndia(spot.lat, spot.lng)) {
      showError(context, 'Hazard reports are for roads in India.');
      return;
    }
    setState(() => _placing = null);
    _openReport(draft.withSpot(spot));
  }

  /// Back from placing the pin, to the sheet as it was.
  void _cancelPlacing() {
    final draft = _placing;
    if (draft == null) return;
    setState(() => _placing = null);
    _openReport(draft);
  }


  // ── Quick signals ─────────────────────────────────────────────────────────

  /// "Fuel stop", "Regroup" and the rest, for the people on a ride that is
  /// on the road: moving, or paused on the way. Null otherwise.
  RideSignalFeed? _signals;
  late final SignalSpeech _speech = widget.signalSpeech ?? SignalSpeech.instance;

  static const Set<String> _onTheRoad = {'ongoing', 'paused'};

  /// Not on a one-car trip: everyone is in the same cabin.
  bool get _signalsOn =>
      _ride != null &&
      _isMember &&
      _onTheRoad.contains(_status) &&
      ridesWithSignals(_ride);

  /// A car trip: the map is the route and its hazards. Nobody's position
  /// is read, sent or shown.
  bool get _routeOnly => _ride != null && !ridesWithLivePositions(_ride);

  /// Brings the signals up when the ride is on the road, and puts them away
  /// when it is not.
  void _syncSignals() {
    if (!mounted) return;
    final feed = _signals;
    if (_signalsOn && feed == null) {
      _signals = RideSignalFeed(
        rideId: widget.rideId,
        api: widget.signalApi,
        clock: widget.signalClock,
        position: () => _mine ? _session.myPosition : null,
        onFresh: _saySignal,
      )..addListener(_onSignals);
      unawaited(_signals!.refresh());
      setState(() {});
    } else if (!_signalsOn && feed != null) {
      _signals = null;
      feed
        ..removeListener(_onSignals)
        ..dispose();
      setState(() {});
    }
  }

  void _onSignals() {
    if (mounted) setState(() {});
  }

  /// "Arjun says fuel stop", once. A screen reader announces the banner
  /// itself, so the phone's voice stays out of its way.
  void _saySignal(RideSignal signal) {
    if (!mounted) return;
    unawaited(_speech.sayOnce(
      signal.id,
      signal.kind.spoken(signal.senderName),
      screenReader: MediaQuery.accessibleNavigationOf(context),
    ));
  }

  /// Where the sender is now, else where they sent it from.
  LivePoint? _signalPoint(RideSignal signal) =>
      _members[signal.senderId]?.point ?? signal.position;

  /// "Show on map" on a signal.
  void _showSignal(RideSignal signal) {
    final at = _signalPoint(signal);
    if (at == null) return;
    _mapController
        ?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(at.lat, at.lng), 15));
    if (_members.containsKey(signal.senderId)) {
      setState(() => _selectedMemberId = signal.senderId);
    }
  }

  void _openSignals() {
    final feed = _signals;
    if (feed == null) return;
    showSignalSheet(context, feed: feed, speech: widget.signalSpeech);
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  /// The map runs the live ride: I am on it and it is moving. Anything else
  /// is read-only: no GPS, no sharing switch, no SOS.
  bool get _mine => _holding && _session.rideId == widget.rideId;

  /// The route of a ride the map only shows, decoded once.
  RouteLine? _ownRoute;
  String? _ownPolyline;

  RouteLine? get _route {
    if (_mine) return _session.route;
    final encoded = _ride?['routePolyline']?.toString();
    if (encoded != _ownPolyline) {
      _ownPolyline = encoded;
      _ownRoute = RouteLine.decode(encoded);
    }
    return _ownRoute;
  }

  /// Hears the ride's status changes while the map is open, so it turns
  /// read-only the moment the host pauses and live again on resume.
  LiveSocket? _statusSocket;
  bool _rereading = false;

  /// The live room cannot be reached: what the map shows of other riders
  /// is where they were, not where they are.
  bool get _noSignal =>
      _session.sharing == LiveSharing.offline ||
      OfflineRides.instance.serving.value != null;

  /// A position older than this is shown with its age when there is no signal.
  static const Duration _staleAfter = Duration(minutes: 2);

  void _onOffline() {
    if (mounted) setState(() {});
  }

  Map<String, LiveMember> get _members =>
      _mine ? _session.members : const <String, LiveMember>{};

  List<Map<String, dynamic>> get _participants {
    final fromRide = LiveRideSession.participantsOf(_ride);
    return fromRide.isNotEmpty ? fromRide : widget.participants;
  }


  Color _colorFor(String userId) => liveColorFor(
      context.c,
      userId,
      [for (final p in _participants) '${p['id']}', ..._members.keys],
      isMe: userId == _myId);

  String _participantName(Map<String, dynamic> p) => userName(p);

  String _firstName(String userId) =>
      _session.nameOf(userId).split(RegExp(r'\s+')).first;

  String _formatDist(double km) =>
      km < 1 ? '${(km * 1000).toStringAsFixed(0)} m' : '${km.toStringAsFixed(1)} km';

  bool get _isMember =>
      _myId != null && _participants.any((p) => '${p['id']}' == _myId);

  /// The newest status known: what the session last heard, else the ride.
  String get _status =>
      _session.statusOf(widget.rideId) ??
      '${_ride?['status'] ?? ''}'.toLowerCase();

  /// SOS is for the people on a ride that is moving.
  bool get _canSos => _mine && _isMember;

  // ── Riders on the map ─────────────────────────────────────────────────────

  Set<String> get _alerts => {
        for (final l in _lagging) l.userId,
        if (_mine)
          for (final s in _session.sos)
            if (s.userId != _myId) s.userId,
      };

  List<LaggingRider> get _lagging => _mine ? _session.lagging() : const [];

  Future<void> _rebuildMarkers() async {
    if (!mounted) return;
    final markers = LiveMapView.markersOf(
      context,
      _session,
      alerts: _alerts,
      onTap: (id) => setState(
          () => _selectedMemberId = _selectedMemberId == id ? null : id),
    );
    final key = [
      for (final m in markers)
        '${m.id}:${m.lat.toStringAsFixed(5)},${m.lng.toStringAsFixed(5)}:${m.alert}:${m.photoUrl}',
      Theme.of(context).brightness.name,
      _look.name,
    ].join('|');
    if (_mine && key == _markerKey) return;
    _markerKey = key;
    final gen = ++_markerGen;
    final shown = _mine ? markers : const <LiveMapMarker>[];
    _glider.retarget(
      {for (final m in shown) m.id: (lat: m.lat, lng: m.lng)},
      reduced: prefersReducedMotion(context),
    );
    final c = context.c;
    final film = _look == MapLook.dark;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final out = <(LiveMapMarker, BitmapDescriptor)>[];
    for (final m in shown) {
      final icon =
          await _riderPins.pinFor(m, c: c, pixelRatio: ratio, film: film);
      if (!mounted || gen != _markerGen) return;
      out.add((m, icon));
    }
    if (!mounted || gen != _markerGen) return;
    setState(() => _memberPins = out);
    // A pin that came, went, or changed size takes its ring with it.
    unawaited(_syncTalkPins());
    if (!_framedOnce && _members.isNotEmpty) {
      _framedOnce = true;
      _fitCamera();
    }
    _focusIfPending();
  }

  /// The riders' pins where they are drawn this frame.
  Set<Marker> _memberMarkersNow() => {
        for (final (m, icon) in _memberPins)
          Marker(
            markerId: MarkerId(m.id),
            position: () {
              final p = _glider.positionOf(m.id, (lat: m.lat, lng: m.lng));
              return LatLng(p.lat, p.lng);
            }(),
            icon: icon,
            anchor: const Offset(0.5, 0.5),
            zIndexInt: m.isMe ? 99 : (m.alert ? 50 : 1),
            onTap: m.onTap,
          ),
      };

  /// Ride talk said something changed. Only the rings follow it from here;
  /// the pill and the riders strip listen for themselves.
  void _onTalk() {
    if (mounted) unawaited(_syncTalkPins());
  }

  /// Puts the talking ring round the pins of the riders who are on air, and
  /// takes it off the moment they are not.
  ///
  /// The ring alone goes up first, since it is one small picture; the halo's
  /// frames follow and the beat starts. Under reduced motion it stays the
  /// ring alone.
  Future<void> _syncTalkPins() async {
    if (!mounted || !GroupLiveMapScreen.showGoogleMap) return;
    final air = _talk.onAirFor(widget.rideId);
    final pins = [for (final (m, _) in _memberPins) m];
    final c = context.c;
    final film = _look == MapLook.dark;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final beat = !prefersReducedMotion(context);
    final key = talkRingKey(pins, air,
        c: c, pixelRatio: ratio, film: film, beat: beat);
    if (key == _talkKey) return;
    _talkKey = key;
    final gen = ++_talkGen;
    // Off at once for anyone who has stopped, before anything is loaded.
    final still = [
      for (final p in _talkPins)
        if (air.rings(p.marker.id)) p,
    ];
    if (still.length != _talkPins.length) setState(() => _talkPins = still);
    if (key.isEmpty) {
      _talkPulse.run(false);
      return;
    }
    final steady = await loadTalkRingPins(pins, air,
        c: c, pixelRatio: ratio, film: film, beat: false);
    if (!mounted || gen != _talkGen) return;
    setState(() => _talkPins = steady);
    if (!beat) {
      _talkPulse.run(false);
      return;
    }
    final beating = await loadTalkRingPins(pins, air,
        c: c, pixelRatio: ratio, film: film, beat: true);
    if (!mounted || gen != _talkGen) return;
    setState(() => _talkPins = beating);
    _talkPulse.run(true);
  }

  /// The rings and tags where their pins are drawn this frame.
  Set<Marker> _talkMarkersNow() => _talkPins.isEmpty
      ? const {}
      : talkRingMarkers(
          _talkPins,
          frame: _talkPulse.frame,
          at: (m) {
            final p = _glider.positionOf(m.id, (lat: m.lat, lng: m.lng));
            return LatLng(p.lat, p.lng);
          },
        );

  void _onSession() {
    if (!mounted) return;
    setState(() {});
    _rebuildMarkers();
    _followStatus();
    _syncHazards();
    _syncSignals();
  }

  /// Live while the ride moves and I am on it; read-only otherwise. Runs on
  /// open, and whenever a new status is heard.
  bool _following = false;

  void _followStatus() {
    final ride = _ride;
    // Holding and letting go tell the session's listeners, this one among
    // them: no second round from inside the first.
    if (ride == null || _following) return;
    _following = true;
    try {
      _applyStatus(ride);
    } finally {
      _following = false;
    }
  }

  void _applyStatus(Map<String, dynamic> ride) {
    final live = _session.canHold(ride, myId: _myId);
    if (live && !_holding) {
      _holding = _session.hold(ride, myId: _myId);
      if (_holding) {
        // As the map always has on open: the system prompt only when
        // location is undecided.
        unawaited(_session.askFromMap());
      }
      setState(() {});
    } else if (!live && _holding) {
      // The session already stopped the GPS; let go of this map's hold.
      _holding = false;
      _session.release(widget.rideId);
      setState(() {});
    }
    _ensureOwnHazards();
    _syncSignals();
  }

  /// Reads the ride again, in the background: a ride handed in may be old.
  Future<void> _reread() async {
    if (_rereading) return;
    _rereading = true;
    try {
      final res = await ApiService().getRideDetails(widget.rideId);
      if (!mounted || res.data is! Map) return;
      final fresh = Map<String, dynamic>.from(res.data as Map);
      final status = '${fresh['status'] ?? ''}';
      setState(() => _ride = {...fresh, 'id': fresh['id'] ?? widget.rideId});
      if (status.isNotEmpty) _session.noteStatus(widget.rideId, status);
      _followStatus();
      _syncHazards();
      _syncSignals();
    } catch (_) {
      // Offline: keep what the map has.
    } finally {
      _rereading = false;
    }
  }

  Future<void> _watchStatus() async {
    final live = await LiveSocket.open();
    if (live == null) return;
    if (!mounted) {
      live.close();
      return;
    }
    _statusSocket = live;
    var connectedBefore = false;
    live.socket.on('connect', (_) {
      live.socket.emit('joinRideLive', widget.rideId);
      // Back after a gap: hazards reported meanwhile were missed, and
      // signals sent meanwhile too.
      if (connectedBefore && mounted) {
        unawaited(_hazardStore?.refresh());
        unawaited(_signals?.refresh());
      }
      connectedBefore = true;
    });
    live.socket.on('roadHazard', (data) {
      if (mounted) _hazardStore?.receive(data);
    });
    live.socket.on('rideSignal', (data) {
      if (mounted) _signals?.receive(data);
    });
    live.socket.on('rideSignalAck', (data) {
      if (mounted) _signals?.receiveAck(data);
    });
    live.socket.on('rideStatus', (data) {
      if (!mounted || data is! Map) return;
      if ('${data['rideId'] ?? ''}' != widget.rideId) return;
      final status = '${data['status'] ?? ''}';
      if (status.isNotEmpty) _session.noteStatus(widget.rideId, status);
      _followStatus();
      unawaited(_reread());
    });
    live.leaveWhileAway(onBack: () {
      _reread();
      if (mounted) {
        unawaited(_hazardStore?.refresh());
        unawaited(_signals?.refresh());
      }
    });
    live.start();
  }

  void _focusIfPending() {
    final id = _focusPending;
    if (id == null || _mapController == null) return;
    final m = _members[id];
    if (m == null) return;
    _focusPending = null;
    _mapController!.animateCamera(CameraUpdate.newLatLngZoom(LatLng(m.lat, m.lng), 15));
    setState(() => _selectedMemberId = id);
  }

  /// "Show on map" on an SOS: where they sent it from, else where they are.
  void _showSos(LiveSos sos) {
    final ctrl = _mapController;
    if (ctrl == null) return;
    if (sos.hasPosition) {
      ctrl.animateCamera(CameraUpdate.newLatLngZoom(LatLng(sos.lat!, sos.lng!), 15));
      setState(() => _selectedMemberId = sos.userId);
    } else {
      _focusPending = sos.userId;
      _focusIfPending();
    }
  }

  /// Moves the camera to the device's own position.
  ///
  /// Called once when the map is created and again from the recentre control.
  /// Uses the last GPS fix if there is one, otherwise the position the server
  /// has for this user.
  Future<void> _centreOnMe({bool animate = true}) async {
    final ctrl = _mapController;
    if (ctrl == null) return;
    final me = _mine ? _session.myPosition : null;
    if (me == null) return;
    final update = CameraUpdate.newLatLngZoom(LatLng(me.lat, me.lng), 14);
    if (animate) {
      await ctrl.animateCamera(update);
    } else {
      await ctrl.moveCamera(update);
    }
  }

  /// With nobody to show, the route (or the ride's ends) fills the screen
  /// instead of the whole country.
  void _frameRide() {
    final ctrl = _mapController;
    if (ctrl == null || _framedOnce || _members.isNotEmpty) return;
    if (_mine && _session.myPosition != null) return;
    final pts = <LivePoint>[
      ...?_route?.points.map((p) => (lat: p.lat, lng: p.lng)),
    ];
    if (pts.isEmpty) {
      final ride = _ride;
      double? n(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
      for (final k in const ['origin', 'destination']) {
        final lat = n(ride?['${k}Lat']), lng = n(ride?['${k}Lng']);
        if (lat != null && lng != null) pts.add((lat: lat, lng: lng));
      }
    }
    if (pts.isEmpty) return;
    _framedOnce = true;
    if (pts.length == 1) {
      ctrl.moveCamera(CameraUpdate.newLatLngZoom(LatLng(pts[0].lat, pts[0].lng), 12));
      return;
    }
    double minLat = 90, maxLat = -90, minLng = 180, maxLng = -180;
    for (final p in pts) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lng < minLng) minLng = p.lng;
      if (p.lng > maxLng) maxLng = p.lng;
    }
    ctrl.moveCamera(CameraUpdate.newLatLngBounds(
      LatLngBounds(southwest: LatLng(minLat, minLng), northeast: LatLng(maxLat, maxLng)),
      48,
    ));
  }

  void _fitCamera() {
    final members = _members.values.toList();
    if (_mapController == null || members.isEmpty) return;
    if (members.length == 1) {
      _mapController!.animateCamera(CameraUpdate.newLatLngZoom(
          LatLng(members[0].lat, members[0].lng), 15));
      return;
    }
    double minLat = 90, maxLat = -90, minLng = 180, maxLng = -180;
    for (final m in members) {
      if (m.lat < minLat) minLat = m.lat;
      if (m.lat > maxLat) maxLat = m.lat;
      if (m.lng < minLng) minLng = m.lng;
      if (m.lng > maxLng) maxLng = m.lng;
    }
    _mapController!.animateCamera(CameraUpdate.newLatLngBounds(
      LatLngBounds(southwest: LatLng(minLat, minLng), northeast: LatLng(maxLat, maxLng)),
      80,
    ));
  }

  // ── POI search ────────────────────────────────────────────────────────────

  /// Where the ride starts, from the ride the map holds. Coordinates come as
  /// numbers, or as strings from older data.
  LivePoint? get _rideStart {
    final lat = poiCoord(_ride?['originLat']);
    final lng = poiCoord(_ride?['originLng']);
    if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) return null;
    return (lat: lat, lng: lng);
  }

  /// Where the ride ends: its saved position, else the end of its route. No
  /// geocoding.
  LivePoint? get _rideEnd {
    final ride = _ride;
    if (ride == null) return null;
    final end = rideDestinationOf(ride, line: _route);
    return end == null ? null : (lat: end.lat, lng: end.lng);
  }

  Future<void> _selectCategory(String key) async {
    // Toggle off
    if (_activeCategoryKey == key) {
      _poiCancelToken?.cancel();
      setState(() {
        _activeCategoryKey = null;
        _pois = [];
        _poiMarkers = {};
        _nextOnRoute = null;
        _poisError = null;
        _poisOriginNote = null;
        _poisLoading = false;
      });
      return;
    }

    _poiCancelToken?.cancel();
    _poiCancelToken = CancelToken();

    setState(() {
      _activeCategoryKey = key;
      _pois = [];
      _poiMarkers = {};
      _nextOnRoute = null;
      _poisLoading = true;
      _poisError = null;
      _poisOriginNote = null;
    });

    // Where to search from: my shared position, the phone's last known one
    // (only read, never asked for), the first rider sharing, the ride's
    // start. The read-only map has only the last two or three.
    final members = _members;
    String? note;
    var here = _mine ? _session.myPosition : null;
    here ??= await GroupLiveMapScreen.lastKnownPosition();
    if (!mounted || _activeCategoryKey != key) return;
    here ??= members.isNotEmpty ? members.values.first.point : null;
    if (here == null) {
      here = _rideStart;
      if (here != null) {
        final place = '${_ride?['origin'] ?? ''}'.trim();
        note = place.isEmpty ? 'Near the start point' : 'Near the start point, $place';
      }
    }

    if (here == null) {
      setState(() {
        _poisLoading = false;
        _poisError = 'Location unavailable. Enable location and try again.';
      });
      return;
    }

    try {
      // Fuel with somewhere to go: the next one ahead, else the nearest.
      final end = key == 'fuel' ? _rideEnd : null;
      final search = end != null
          ? await NearbyPoiService.searchOnRoute(
              currentLat: here.lat,
              currentLng: here.lng,
              destLat: end.lat,
              destLng: end.lng,
              categoryKey: key,
              cancelToken: _poiCancelToken,
            )
          : await NearbyPoiService.searchNearby(
              lat: here.lat,
              lng: here.lng,
              categoryKey: key,
              cancelToken: _poiCancelToken,
            );
      if (!mounted || _activeCategoryKey != key) return;

      if (search.unavailable) {
        setState(() {
          _poisLoading = false;
          _poisError = "Couldn't search right now. Tap to try again.";
        });
        return;
      }
      final results = search.places;
      _nextOnRoute = search.nextOnRoute;

      // Pins: only where there is a map to put them on.
      final cat = NearbyPoiService.categories[key]!;
      final Set<Marker> markers = {};
      if (GroupLiveMapScreen.showGoogleMap) {
        final ratio = MediaQuery.devicePixelRatioOf(context);
        for (final poi in results) {
          final isNext = poi.id == _nextOnRoute?.id;
          final icon = await poiPin(cat, highlight: isNext, pixelRatio: ratio);
          if (!mounted || _activeCategoryKey != key) return;
          markers.add(Marker(
            markerId: MarkerId('poi_${poi.id}'),
            position: LatLng(poi.lat, poi.lng),
            icon: icon,
            zIndexInt: isNext ? 50 : 10,
            infoWindow: InfoWindow(
              title: poi.name,
              snippet: poi.distanceKm != null ? _formatDist(poi.distanceKm!) : null,
            ),
            onTap: () {
              _mapController?.animateCamera(
                CameraUpdate.newLatLngZoom(LatLng(poi.lat, poi.lng), 16));
            },
          ));
        }
      }

      if (!mounted || _activeCategoryKey != key) return;
      setState(() {
        _pois = results;
        _poiMarkers = markers;
        _poisRadiusM = search.radiusM;
        _poisOriginNote = note;
        _poisLoading = false;
      });

      // Pan to show next on route or first result
      final focusPoi = _nextOnRoute ?? (results.isNotEmpty ? results.first : null);
      if (focusPoi != null) {
        _mapController?.animateCamera(
          CameraUpdate.newLatLngZoom(LatLng(focusPoi.lat, focusPoi.lng), 12));
      }
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) return;
      if (!mounted || _activeCategoryKey != key) return;
      setState(() {
        _poisLoading = false;
        _poisError = "Couldn't search right now. Tap to try again.";
      });
    }
  }

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  bool _loadFailed = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.liveMap);
    GroupLiveMapScreen._open.add(this);
    // Only one map at a time: the floating window stays away while this is up.
    _session.blockFloat(this);
    _session.addListener(_onSession);
    OfflineRides.instance.serving.addListener(_onOffline);
    _talk.addListener(_onTalk);
    _focusPending = widget.focusUserId;
    if (!GroupLiveMapScreen.showGoogleMap) _mapReady = true;
    _ride = widget.ride;
    _myId = widget.currentUserId ?? _session.myId;
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      setState(() {});
      // A report that ran out leaves the map without a word from the server.
      _syncHazards();
    });
    _lifecycle = AppLifecycleListener(onResume: _onResume);
    _start();
    mapLook.addListener(_onLook);
    loadMapLook();
  }

  /// The map's look changed, here or from what was saved: everything drawn
  /// on it is drawn again in that look's colours.
  void _onLook() {
    if (!mounted) return;
    setState(() {});
    _markerKey = '';
    _rebuildMarkers();
    unawaited(_loadHazardPins());
    unawaited(_syncPlaces());
  }

  /// The start and the end of the route, named, on the dark map only: the
  /// other looks carry Google's own place names.
  Future<void> _syncPlaces() async {
    if (!GroupLiveMapScreen.showGoogleMap || !mounted) return;
    final ride = _ride;
    final line = _route;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    double? n(Object? v) =>
        v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
    final spots = <FilmSpot>[];
    if (_look == MapLook.dark && ride != null) {
      for (final (key, place) in const [
        ('origin', FilmPlace.start),
        ('destination', FilmPlace.end),
      ]) {
        final onLine = line == null
            ? null
            : (place == FilmPlace.start ? line.points.first : line.end);
        final lat = n(ride['${key}Lat']) ?? onLine?.lat;
        final lng = n(ride['${key}Lng']) ?? onLine?.lng;
        if (lat == null || lng == null) continue;
        spots.add((
          id: key,
          place: place,
          name: rideText(ride, key) ?? '',
          lat: lat,
          lng: lng,
        ));
      }
    }
    final key = [
      for (final s in spots) '${s.id}:${s.name}:${s.lat},${s.lng}',
      ratio,
    ].join('|');
    if (key == _placeKey) return;
    _placeKey = key;
    final markers = await filmPlaceMarkers(spots,
        route: [
          if (line != null)
            for (final p in line.points) LatLng(p.lat, p.lng),
        ],
        pixelRatio: ratio);
    if (!mounted || key != _placeKey) return;
    setState(() => _placeMarkers = markers);
  }

  Future<void> _start() async {
    // Out of initState first: what follows reads the theme.
    await Future<void>.value();
    if (!mounted) return;
    var ride = widget.ride;
    if (ride == null) {
      try {
        final res = await ApiService().getRideDetails(widget.rideId);
        if (res.data is Map) ride = Map<String, dynamic>.from(res.data as Map);
      } catch (_) {}
      if (!mounted) return;
      if (ride == null) {
        setState(() => _loadFailed = true);
        return;
      }
    }
    ride = {...ride, 'id': ride['id'] ?? widget.rideId};
    var myId = _myId;
    if (myId == null) {
      try {
        myId = (await AuthService().getUser())['id']?.toString();
      } catch (_) {}
      if (!mounted) return;
    }
    setState(() {
      _ride = ride;
      _myId = myId;
    });
    // Only a moving ride I am on is run from here, by the newest status the
    // session has heard. Anything else, an old SOS notification for a
    // finished ride included, opens read-only and leaves the session's own
    // ride alone.
    // As it always has, the live map asks for location when it opens.
    _followStatus();
    _frameRide();
    // A ride handed in may be old: read it again, and follow it while open.
    if (widget.ride != null) unawaited(_reread());
    unawaited(_watchStatus());
    _rebuildMarkers();
    unawaited(_syncPlaces());
    _ensureOwnHazards();
    // The session's store lives on after a map closes: read it again on
    // every open, so a report someone made meanwhile shows up now.
    if (_mine) unawaited(_session.hazards?.refreshIfStale());
    _syncHazards();
  }

  /// Back to the front: reports made while the app was away are read again.
  /// The session does the same for its own; the short gap keeps it to one.
  void _onResume() {
    unawaited(_hazardStore?.refreshIfStale());
    unawaited(_signals?.refresh());
  }

  /// The layers button: dark map, light map or satellite.
  Future<void> _chooseLook() async {
    final picked = await pickMapLook(context, _look);
    if (picked == null || picked == _look) return;
    // Tells [_onLook], which redraws the map.
    await saveMapLook(picked);
  }

  @override
  void dispose() {
    mapLook.removeListener(_onLook);
    _talk.removeListener(_onTalk);
    _talkPulse.dispose();
    _riderPins.dispose();
    _glider.dispose();
    _hazardFader.dispose();
    _lifecycle.dispose();
    _ownHazards?.removeListener(_onHazards);
    _ownHazards?.dispose();
    _signals?.removeListener(_onSignals);
    _signals?.dispose();
    _tick?.cancel();
    GroupLiveMapScreen._open.remove(this);
    _session.removeListener(_onSession);
    OfflineRides.instance.serving.removeListener(_onOffline);
    _session.unblockFloat(this);
    // Closing the full map brings back a floating window closed earlier.
    _session.restoreFloat(widget.rideId);
    if (_holding) _session.release(widget.rideId);
    _statusSocket?.socket.emit('leaveRideLive', widget.rideId);
    _statusSocket?.close();
    _poiCancelToken?.cancel();
    _mapController?.dispose();
    super.dispose();
  }

  void _openChat() {
    final ride = _ride;
    if (ride == null) return;
    Navigator.push(
        context, fadeThroughRoute(RideChatPage(rideId: widget.rideId, ride: ride)));
  }

  void _openSos() {
    showSosSheet(
      context,
      rideId: widget.rideId,
      rideName: rideTitle(_ride ?? const {}, fallback: 'Ride'),
      position: () => _mine ? _session.myFix : null,
      actions: widget.sosActions,
    );
  }

  void _measurePanel() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Placing a pin: the map keeps its padding, so its middle stays put.
      if (!mounted || _placing != null) return;
      final h = _panelKey.currentContext?.size?.height;
      if (h != null && (h - _panelHeight).abs() > 1) {
        setState(() => _panelHeight = h);
      }
    });
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final route = _route;
    final sos = _mine ? _session.sos : const <LiveSos>[];
    final lagging = _laggingBanner();
    final hazards = _hazardStore;
    final placing = _placing != null;
    final openHazard = placing || _selectedHazardId == null
        ? null
        : hazards?.byId(_selectedHazardId!);
    // Only for a ride I am riding now: "ahead" needs my position.
    final hazardAhead =
        _mine && hazards != null && !placing ? _session.hazardAhead : null;
    final reduced = prefersReducedMotion(context);
    final signals = placing ? null : _signals;
    final signal = signals?.banner;
    _measurePanel();
    final look = _look;
    // On a live ride of mine the road behind me glows and the road ahead is
    // dotted. Without my position, the whole route is one line.
    final me = _mine ? _session.myPosition : null;
    final cut = route == null || me == null
        ? null
        : route.splitAt(route.progressKm(me.lat, me.lng));
    final routeLines = route == null
        ? const <Polyline>{}
        : routeLinesFor(
            look,
            points: [
              for (final p in cut?.behind ?? route.points) LatLng(p.lat, p.lng),
            ],
            ahead: [
              for (final p in cut?.ahead ?? const <LivePoint>[])
                LatLng(p.lat, p.lng),
            ],
            aheadPattern: me == null
                ? null
                : filmAheadPattern(
                    width: 5,
                    zoom: _dotsZoom,
                    lat: me.lat,
                    pixelRatio: MediaQuery.devicePixelRatioOf(context),
                  ),
            plain: c.route,
            width: 5,
          );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The clock and battery sit on the map: light on the dark ones.
      value: look == MapLook.light
          ? SystemUiOverlayStyle.dark
          : SystemUiOverlayStyle.light,
      child: Scaffold(
      body: Stack(
        children: [
          // ── Map ──────────────────────────────────────────────────────────
          if (!GroupLiveMapScreen.showGoogleMap)
            const SizedBox.expand(key: Key('full-map-stand-in'))
          else
          ListenableBuilder(
            // The talking ring's beat steps here too: a new picture for one
            // marker about fifteen times a second, and only while someone
            // is talking.
            listenable: Listenable.merge([_glider, _hazardFader, _talkPulse]),
            builder: (context, _) => GoogleMap(
              initialCameraPosition: const CameraPosition(
                  target: LatLng(20.5937, 78.9629), zoom: 5),
              markers: {
                ..._placeMarkers,
                ..._memberMarkersNow(),
                ..._talkMarkersNow(),
                ..._poiMarkers,
                ..._hazardMarkersNow(),
              },
              // Where the pin stands while a report's spot is being placed.
              onCameraMove: (pos) {
                _cameraTarget = pos.target;
                final was = _zoomedIn;
                final nudged = _nudgedHazards();
                _cameraZoom = pos.zoom;
                if (_placing != null && was != _zoomedIn && mounted) {
                  setState(() {});
                } else if (nudged != _nudgedHazards() && mounted) {
                  // A report moves off my avatar, or back onto its spot.
                  setState(() {});
                }
              },
              polylines: routeLines,
              // The dots of the road ahead are sized for the zoom: made
              // again once the map has settled on a new one.
              onCameraIdle: () {
                if (!mounted || (_cameraZoom - _dotsZoom).abs() < 0.2) return;
                setState(() => _dotsZoom = _cameraZoom);
              },
              onMapCreated: (ctrl) {
                _mapController = ctrl;
                if (mounted) setState(() => _mapReady = true);
                _markerKey = '';
                _rebuildMarkers();
                // The camera is parked over the middle of India until something
                // to look at arrives. Move to the device's own position as soon
                // as there is one, else to the route, so the first frame is not
                // the whole country.
                _centreOnMe(animate: false);
                _frameRide();
              },
              // Gestures are on by default, but stating them makes it explicit
              // that this map is meant to be driven, and rules the plugin out as
              // a cause if panning ever stops working again.
              zoomGesturesEnabled: true,
              scrollGesturesEnabled: true,
              rotateGesturesEnabled: true,
              tiltGesturesEnabled: false,
              // Only once location is allowed: the blue dot must never be the
              // thing that asks.
              myLocationEnabled: _mine && _session.sharing == LiveSharing.on,
              myLocationButtonEnabled: false,
              zoomControlsEnabled: false,
              mapToolbarEnabled: false,
              compassEnabled: true,
              // Keep the map out from under the bottom panel so Google's
              // attribution stays visible (a Maps ToS requirement) and the
              // "recentre" control is not covered.
              padding: EdgeInsets.only(bottom: _panelHeight + AppSpacing.sm),
              // Hybrid, not bare satellite: a rider still needs the road and
              // town names over the imagery.
              mapType:
                  look == MapLook.satellite ? MapType.hybrid : MapType.normal,
              style: mapStyleFor(look),
            ),
          ),

          // Until the platform view reports in, the area is a flat blank. A
          // blank map reads as a broken map, so say which it is.
          if (!_mapReady)
            Positioned.fill(
              child: ColoredBox(
                color: c.surfaceSunken,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_loadFailed)
                        Text("Couldn't load this ride.",
                            style: AppTypography.footnote.copyWith(color: c.ink2))
                      else
                        const BikeLoader(label: 'Loading map…'),
                    ],
                  ),
                ),
              ),
            ),

          // The pin a report's spot is placed with: fixed over the middle of
          // the map above the panel, where the camera looks.
          if (placing)
            Positioned.fill(
              child: IgnorePointer(
                child: Padding(
                  padding: EdgeInsets.only(bottom: _panelHeight + AppSpacing.sm),
                  child: const Center(child: HazardCentrePin()),
                ),
              ),
            ),

          // ── Top HUD and alerts ───────────────────────────────────────────
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, AppSpacing.xs, AppSpacing.md, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                        decoration: BoxDecoration(
                          color: c.surfaceRaised.withValues(alpha: 0.96),
                          borderRadius: AppRadius.pillR,
                          border: Border.all(color: c.rule),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          // A car trip has nobody sharing: it is the route.
                          if (_routeOnly)
                            Icon(Icons.route_outlined, size: 16, color: c.ink2)
                          else
                            const _PulseDot(),
                          const SizedBox(width: AppSpacing.xs),
                          Text(
                            _routeOnly
                                ? 'Route map'
                                : sharingLabel(_members.length, _riderCount),
                            key: const Key('live-hud-label'),
                            style: AppTypography.footnote.copyWith(
                                color: c.ink, fontWeight: FontWeight.w700),
                          ),
                        ]),
                      ),
                      const Spacer(),
                      Semantics(
                        button: true,
                        label: 'Close map',
                        excludeSemantics: true,
                        child: _mapButton(
                          icon: Icons.close_rounded,
                          onTap: () => Navigator.pop(context),
                        ),
                      ),
                    ],
                  ),
                  // Ride talk, for the riders of this ride: the way in, and
                  // who is talking.
                  // Not on a one-car trip, where everyone can simply talk.
                  if (_isMember && ridesWithSignals(_ride)) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: RideTalkPill(
                          rideId: widget.rideId, ride: _ride, talk: widget.talk),
                    ),
                  ],
                  // No signal, or what waited on the phone just went out.
                  if (_isMember)
                    const OfflineNotices(
                        padding: EdgeInsets.only(top: AppSpacing.xs)),
                  if (sos.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.xs),
                    LiveSosBanner(
                      sos: sos.first,
                      mine: sos.first.userId == _myId,
                      onShow: () => _showSos(sos.first),
                      onDismiss: () => _session.dismissSos(sos.first),
                    ),
                  ],
                  // A quick signal from someone on the ride. A newer one
                  // takes its place.
                  AnimatedSwitcher(
                    duration: reduced ? Duration.zero : AppDuration.base,
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SizeTransition(
                          sizeFactor: animation,
                          axisAlignment: -1,
                          child: child),
                    ),
                    child: signal == null
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            key: ValueKey('signal-${signal.id}'),
                            padding: const EdgeInsets.only(top: AppSpacing.xs),
                            child: SignalBanner(
                              signal: signal,
                              now: signals?.now,
                              where: signalWhere(
                                me: _mine ? _session.myPosition : null,
                                sender: _signalPoint(signal),
                                line: route,
                              ),
                              onGotIt: () => signals?.gotIt(signal.id),
                              onShow: _signalPoint(signal) == null
                                  ? null
                                  : () => _showSignal(signal),
                            ),
                          ),
                  ),
                  if (hazardAhead != null &&
                      hazardAhead.hazard.id != _selectedHazardId) ...[
                    const SizedBox(height: AppSpacing.xs),
                    LiveHazardBanner(
                      key: ValueKey('hazard-ahead-${hazardAhead.hazard.id}'),
                      title: hazardHeadsUp(hazardAhead),
                      detail: hazardAhead.hazard.note ??
                          '${hazardAhead.hazard.reporterName}, '
                              '${hazardAge(hazardAhead.hazard.createdAt, DateTime.now())}',
                      closed: hazardAhead.hazard.closesRoad,
                      onShow: () =>
                          _selectHazard(hazardAhead.hazard.id, show: true),
                      onDismiss: () => hazards?.dismiss(hazardAhead.hazard.id),
                    ),
                  ],
                  if (lagging != null) ...[
                    const SizedBox(height: AppSpacing.xs),
                    lagging,
                  ],
                  if (_nextOnRoute != null && _activeCategoryKey == 'fuel') ...[
                    const SizedBox(height: AppSpacing.xs),
                    _fuelBanner(),
                  ],
                ],
              ),
            ),
          ),

          // ── Map buttons and the bottom panel ─────────────────────────────
          // One column from the bottom up, so each piece sits on the one below
          // it.
          Positioned(
            bottom: 0, left: 0, right: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: AppSpacing.md),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_canSos) ...[
                          _SosButton(onTap: _openSos),
                          const SizedBox(height: AppSpacing.sm),
                        ],
                        Semantics(
                          button: true,
                          label: 'Map view',
                          value: mapLookName(look),
                          child: Tooltip(
                            message: 'Change the map view',
                            excludeFromSemantics: true,
                            child: _mapButton(
                              key: const Key('map-look-button'),
                              icon: Icons.layers_rounded,
                              onTap: _chooseLook,
                            ),
                          ),
                        ),
                        // There was no way back to your own position once you
                        // had panned away. Not on a car trip: the map never
                        // reads where this phone is.
                        if (!_routeOnly) ...[
                          const SizedBox(height: AppSpacing.xs),
                          Semantics(
                            button: true,
                            label: 'Centre on me',
                            child: _mapButton(
                              icon: Icons.my_location_rounded,
                              onTap: _centreOnMe,
                              iconColor: c.route,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if ((hazards != null || signals != null) && !placing) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                    child: Row(
                      children: [
                        if (signals != null) _SignalButton(onTap: _openSignals),
                        const Spacer(),
                        if (hazards != null) _ReportButton(onTap: _openReport),
                      ],
                    ),
                  ),
                ],
                // A hazard's card, over the panel while its marker is chosen.
                AnimatedSwitcher(
                  duration: reduced ? Duration.zero : AppDuration.base,
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                              begin: const Offset(0, 0.08), end: Offset.zero)
                          .animate(animation),
                      child: child,
                    ),
                  ),
                  child: openHazard == null
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          key: ValueKey('hazard-card-${openHazard.id}'),
                          padding: const EdgeInsets.fromLTRB(
                              AppSpacing.sm, AppSpacing.xs, AppSpacing.sm, 0),
                          child: HazardCard(
                            hazard: openHazard,
                            byline: hazardByline(openHazard,
                                me: _mine ? _session.myPosition : null,
                                line: route,
                                now: DateTime.now()),
                            busy: hazards?.busy(openHazard.id) ?? false,
                            onVote: (v) => _voteHazard(openHazard.id, v),
                            onRemove: () => _removeHazard(openHazard.id),
                            onClose: () =>
                                setState(() => _selectedHazardId = null),
                          ),
                        ),
                ),
                Container(
                  key: _panelKey,
                  margin: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: c.surfaceRaised.withValues(alpha: 0.97),
                    borderRadius: AppRadius.panelR,
                    border: Border.all(color: c.rule),
                    boxShadow: [
                      BoxShadow(
                          color: c.scrim.withValues(alpha: 0.22),
                          blurRadius: 24,
                          offset: const Offset(0, -AppElevation.raised)),
                    ],
                  ),
                  child: SafeArea(
                    top: false,
                    child: placing
                        ? _buildPlacingBar()
                        : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildShareRows(),
                        // ── Category chips ──────────────────────────────────
                        _buildCategoryChips(),
                        // ── Content: POI list OR member strip ───────────────
                        AnimatedSwitcher(
                          duration: AppDuration.base,
                          child: _activeCategoryKey != null
                              ? _buildPoiContent()
                              // Faces only where they say something: where
                              // riders are, or who is talking between cars.
                              : (_routeOnly && !ridesWithSignals(_ride))
                                  ? const SizedBox(
                                      key: ValueKey('no-members'),
                                      width: double.infinity,
                                      height: AppSpacing.sm)
                                  : _buildMemberStrip(),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ));
  }

  /// What the panel says while a report's pin is being placed: move the
  /// map, then use the spot or go back.
  Widget _buildPlacingBar() {
    final c = context.c;
    final ready = _zoomedIn;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Move the map to the spot',
              key: const Key('hazard-placing-title'),
              style: AppTypography.bodyStrong.copyWith(color: c.ink)),
          const SizedBox(height: 2),
          Text(
              ready
                  ? 'The pin marks where riders will see the hazard.'
                  : 'Zoom in closer to place the pin on the road.',
              style: AppTypography.footnote
                  .copyWith(color: ready ? c.ink2 : c.warn)),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: _PanelButton(
                  key: const Key('hazard-placing-back'),
                  label: 'Back',
                  onTap: _cancelPlacing,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: _PanelButton(
                  key: const Key('hazard-placing-use'),
                  label: 'Use this spot',
                  filled: true,
                  onTap: ready ? _usePlacedSpot : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Why the map is only showing, not sharing: null while it runs the ride
  /// (or is still loading it).
  String? get _readOnlyReason {
    if (_mine || _ride == null) return null;
    // Still loading who I am, or the session is starting up.
    if (_holding && _session.rideId == widget.rideId) return null;
    if (!_holding && _myId != null && !_isMember) {
      return 'Only riders on this ride share their location here';
    }
    return switch (_status) {
      'paused' => 'This ride is paused. Sharing comes back when it moves again.',
      'completed' || 'cancelled' || 'canceled' || 'deleted' => 'This ride has ended',
      'scheduled' || 'upcoming' || 'open' => "This ride hasn't started yet",
      _ => _holding ? null : 'Live location is off for this ride',
    };
  }

  int get _riderCount {
    final n = _participants.length;
    return n < _members.length ? _members.length : n;
  }

  /// "Rahul has fallen behind", or "You've fallen 8 km behind the group".
  Widget? _laggingBanner() {
    final lag = _lagging;
    if (lag.isEmpty) return null;
    final l = lag.first;
    final km = formatKm(l.kmBehind);
    final still = _session.stoppedFor(l.userId);
    final stopped = still >= notMovingAfter ? still.inMinutes : null;
    if (l.userId == _myId) {
      return LiveLaggingBanner(
        key: ValueKey('lagging-${l.userId}'),
        title: "You've fallen $km behind the group",
        detail: stopped == null ? null : 'Not moving for $stopped min',
        onDismiss: () => _session.dismissLagging(l.userId),
      );
    }
    return LiveLaggingBanner(
      key: ValueKey('lagging-${l.userId}'),
      title: '${_firstName(l.userId)} has fallen behind',
      detail: [
        '$km back',
        if (stopped != null) 'not moving for $stopped min',
      ].join(' · '),
      onMessage: _openChat,
      onDismiss: () => _session.dismissLagging(l.userId),
    );
  }

  Widget _fuelBanner() {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: c.brand,
        borderRadius: AppRadius.cardR,
      ),
      child: Row(children: [
        const Text('⛽', style: TextStyle(fontSize: 18)),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              'Next fuel: ${_nextOnRoute!.distanceKm != null ? _formatDist(_nextOnRoute!.distanceKm!) : "ahead"}',
              style: AppTypography.footnote
                  .copyWith(fontWeight: FontWeight.w800, color: c.onBrand),
            ),
            Text(
              _nextOnRoute!.name,
              style: AppTypography.caption
                  .copyWith(color: c.onBrand.withValues(alpha: 0.8)),
              maxLines: 1, overflow: TextOverflow.ellipsis,
            ),
          ]),
        ),
        Semantics(
          button: true,
          label: 'Go to the next fuel stop',
          excludeSemantics: true,
          child: Pressable(
            onTap: () => _mapController?.animateCamera(
                CameraUpdate.newLatLngZoom(LatLng(_nextOnRoute!.lat, _nextOnRoute!.lng), 15)),
            child: SizedBox(
              height: AppTouch.min,
              width: AppTouch.min,
              child: Center(
                child: Text('Go',
                    style: AppTypography.footnote
                        .copyWith(fontWeight: FontWeight.w800, color: c.onBrand)),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  /// Who is sharing, what is next, and the rider's own switch with an honest
  /// line about where it stands.
  Widget _buildShareRows() {
    final c = context.c;
    if (_routeOnly) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.route_outlined, size: 18, color: c.ink2),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                  'Route and road hazards. A car trip does not share '
                  "anyone's location.",
                  key: const Key('live-route-only'),
                  style: AppTypography.callout.copyWith(color: c.ink2)),
            ),
          ],
        ),
      );
    }
    final readOnly = _readOnlyReason;
    if (readOnly != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
        child: Row(
          children: [
            Icon(Icons.location_off_outlined, size: 18, color: c.ink2),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(readOnly,
                  key: const Key('live-read-only'),
                  style: AppTypography.callout.copyWith(color: c.ink2)),
            ),
          ],
        ),
      );
    }
    final sharing = _mine ? _session.sharing : LiveSharing.checking;
    final on = sharing == LiveSharing.on ||
        sharing == LiveSharing.checking ||
        sharing == LiveSharing.asleep;
    final others = _riderCount - 1 < 0 ? 0 : _riderCount - 1;
    final state = switch (sharing) {
      LiveSharing.on => others == 0
          ? 'Sharing your location'
          : 'Sharing with $others ${others == 1 ? 'rider' : 'riders'}',
      LiveSharing.checking => 'Checking your location',
      LiveSharing.asleep => "You've stopped. Sharing resumes when you move",
      LiveSharing.off ||
      LiveSharing.notUsed ||
      LiveSharing.noPermission ||
      LiveSharing.servicesOff =>
        'Your location is off',
      LiveSharing.offline => 'Not connected',
    };
    final why = switch (sharing) {
      LiveSharing.offline => "Your location goes out once you're back online.",
      LiveSharing.off => "Riders can't see you until you turn it back on.",
      LiveSharing.noPermission => "Flettra isn't allowed to use your location.",
      LiveSharing.servicesOff => 'Location is turned off on this phone.',
      _ => null,
    };
    final next = _mine ? _session.upNext : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.sm, AppSpacing.xs, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                    color: _members.isNotEmpty ? c.ok : c.ink3,
                    shape: BoxShape.circle),
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(sharingLabel(_members.length, _riderCount),
                  style: AppTypography.callout
                      .copyWith(color: c.ink, fontWeight: FontWeight.w700)),
              const Spacer(),
              if (next != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: AppSpacing.xs),
                  child: Text(
                    next.isStop
                        ? 'Next stop ${formatKm(next.km)}'
                        : '${formatKm(next.km)} to go',
                    style: AppTypography.footnote.copyWith(color: c.ink2),
                  ),
                ),
            ],
          ),
          MergeSemantics(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Share my location',
                          style: AppTypography.callout
                              .copyWith(color: c.ink, fontWeight: FontWeight.w600)),
                      Text(why == null ? state : '$state. $why',
                          key: const Key('live-sharing-state'),
                          style: AppTypography.footnote.copyWith(
                              color: on ? c.ink2 : c.warn)),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: on,
                  onChanged: _mine ? (v) => _session.setSharing(v) : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// A round button that floats over the map. [active] fills it dark, for a
  /// switch that is on.
  Widget _mapButton({
    Key? key,
    required IconData icon,
    required VoidCallback onTap,
    bool active = false,
    Color? iconColor,
  }) {
    final c = context.c;
    return Pressable(
      key: key,
      onTap: onTap,
      scale: 0.9,
      child: Container(
        width: AppTouch.min,
        height: AppTouch.min,
        decoration: BoxDecoration(
          color: active ? c.solid : c.surfaceRaised.withValues(alpha: 0.96),
          shape: BoxShape.circle,
          border: Border.all(color: active ? c.solid : c.rule),
          boxShadow: [
            BoxShadow(color: c.scrim.withValues(alpha: 0.18), blurRadius: 12),
          ],
        ),
        child: Icon(icon, size: 20, color: active ? c.onSolid : (iconColor ?? c.ink)),
      ),
    );
  }

  // ── Category chip strip ───────────────────────────────────────────────────

  Widget _buildCategoryChips() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: NearbyPoiService.categories.entries
              // A car has no use for a bike shop.
              .where((entry) => !(_routeOnly && entry.value.label == 'Bike Shop'))
              .map((entry) {
            final cat = entry.value;
            final isActive = _activeCategoryKey == cat.key;
            final isLoading = isActive && _poisLoading;
            final catColor = Color(cat.colorValue);
            const onCat = Color(PoiCategory.onColorValue);

            return Pressable(
              onTap: () => _selectCategory(cat.key),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: isActive ? catColor : context.c.surfaceSunken,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: isActive
                      ? [BoxShadow(color: catColor.withValues(alpha: 0.3), blurRadius: 8, offset: const Offset(0, 3))]
                      : null,
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  isLoading
                      ? SizedBox(
                          width: 14, height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2, color: onCat.withValues(alpha: 0.8)))
                      : Icon(cat.icon,
                          key: ValueKey('poi-chip-icon-${cat.key}'),
                          size: 16,
                          color: isActive ? onCat : catColor),
                  const SizedBox(width: 5),
                  Text(
                    cat.label,
                    style: AppTypography.dmSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isActive ? onCat : context.c.ink2,
                    ),
                  ),
                  if (isActive && _pois.isNotEmpty) ...[
                    const SizedBox(width: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(color: onCat.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(8)),
                      child: Text(
                        '${_pois.length}',
                        style: AppTypography.dmSans(fontSize: 10, fontWeight: FontWeight.w800, color: onCat),
                      ),
                    ),
                  ],
                ]),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  // ── POI list ──────────────────────────────────────────────────────────────

  Widget _buildPoiContent() {
    final cat = NearbyPoiService.categories[_activeCategoryKey]!;

    if (_poisLoading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: 20, height: 20,
              child: CircularProgressIndicator(strokeWidth: 2, color: Color(cat.colorValue))),
          const SizedBox(height: 10),
          Text('Searching nearby ${cat.label.toLowerCase()}…',
              style: AppTypography.dmSans(fontSize: 12, color: context.c.ink2)),
        ])),
      );
    }

    if (_poisError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
        child: GestureDetector(
          key: const Key('poi-retry'),
          // Search again: the chip stays on.
          onTap: () {
            final key = _activeCategoryKey!;
            _activeCategoryKey = null;
            _selectCategory(key);
          },
          child: Row(children: [
            Icon(Icons.refresh_rounded, color: Color(cat.colorValue), size: 18),
            const SizedBox(width: 8),
            Flexible(
              child: Text(_poisError!,
                  style: AppTypography.dmSans(fontSize: 12, color: context.c.ink2)),
            ),
          ]),
        ),
      );
    }

    final note = _poisOriginNote;
    final noteLine = note == null
        ? null
        : Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
            child: Text(note,
                key: const Key('poi-origin-note'),
                style: AppTypography.dmSans(fontSize: 12, color: context.c.ink2)),
          );

    if (_pois.isEmpty) {
      final km = (_poisRadiusM / 1000).round();
      return Column(mainAxisSize: MainAxisSize.min, children: [
        if (noteLine != null) noteLine,
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Center(child: Text(
            'No ${cat.plural} within $km km',
            key: const Key('poi-empty'),
            style: AppTypography.dmSans(fontSize: 12, color: context.c.ink3),
          )),
        ),
      ]);
    }

    final list = ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 200),
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
        physics: const BouncingScrollPhysics(),
        itemCount: _pois.length,
        itemBuilder: (_, i) => _buildPoiTile(_pois[i], cat),
      ),
    );
    if (noteLine == null) return list;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [noteLine, list],
    );
  }

  Widget _buildPoiTile(PoiResult poi, PoiCategory cat) {
    final isNext = poi.id == _nextOnRoute?.id;
    final catColor = Color(cat.colorValue);

    return Pressable(
      scale: 0.985,
      onTap: () => _mapController?.animateCamera(
          CameraUpdate.newLatLngZoom(LatLng(poi.lat, poi.lng), 16)),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isNext ? catColor.withValues(alpha: 0.07) : context.c.surfaceSunken,
          borderRadius: BorderRadius.circular(14),
          border: isNext ? Border.all(color: catColor.withValues(alpha: 0.25)) : null,
        ),
        child: Row(children: [
          Container(
            width: 36, height: 36,
            decoration: BoxDecoration(color: catColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
            child: Center(child: Icon(cat.icon, size: 18, color: catColor)),
          ),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(poi.name,
                  style: AppTypography.dmSans(fontSize: 13, fontWeight: FontWeight.w700, color: context.c.ink),
                  maxLines: 1, overflow: TextOverflow.ellipsis)),
              if (isNext)
                Container(
                  margin: const EdgeInsets.only(left: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: catColor, borderRadius: BorderRadius.circular(6)),
                  child: Text('NEXT', style: AppTypography.dmSans(fontSize: 8, fontWeight: FontWeight.w800, color: const Color(PoiCategory.onColorValue), letterSpacing: 0.5)),
                ),
            ]),
            const SizedBox(height: 2),
            Text(poi.subtitle,
                style: AppTypography.dmSans(fontSize: 11, color: context.c.ink2),
                maxLines: 1, overflow: TextOverflow.ellipsis),
          ])),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (poi.distanceKm != null)
              Text(_formatDist(poi.distanceKm!),
                  style: AppTypography.dmSans(fontSize: 12, fontWeight: FontWeight.w700, color: catColor)),
            if (poi.routeProgress != null)
              Text('on route', style: AppTypography.dmSans(fontSize: 9, color: context.c.ink3)),
          ]),
        ]),
      ),
    );
  }

  // ── Member strip ──────────────────────────────────────────────────────────

  /// Everyone on the ride, each a face in their map colour. A rider who is
  /// on air in ride talk wears the talking ring in place of that colour, as
  /// their pin does on the map; the strip listens to ride talk itself, so
  /// the ring coming and going rebuilds this row and nothing else.
  Widget _buildMemberStrip() {
    return ListenableBuilder(
      key: const ValueKey('members'),
      listenable: _talk,
      builder: (context, _) =>
          _memberStrip(context, _talk.onAirFor(widget.rideId)),
    );
  }

  Widget _memberStrip(BuildContext context, TalkOnAir air) {
    final c = context.c;
    final me = _mine ? _session.myPosition : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          // The room above the faces is inside the scrolling part, so the
          // talking ring's halo has faded before it reaches the edge that
          // clips it.
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.sm, AppSpacing.xs, AppSpacing.sm, AppSpacing.md),
          child: Row(
            children: _participants.map((p) {
              final uid = '${p['id']}';
              final name = _participantName(p);
              final loc = _members[uid];
              final hasLoc = loc != null;
              final isMe = uid == _myId;
              // My sending sleeps after a while in one place.
              final stopped = isMe &&
                  _mine &&
                  _session.sharing == LiveSharing.asleep;
              final color = _colorFor(uid);
              final isSelected = _selectedMemberId == uid;
              // "Kabir is talking", or "You are talking"; null for everyone
              // who is not on air.
              final talking = air.lineFor(uid);

              double? dist;
              if (hasLoc && me != null && !isMe) {
                dist = kmBetweenPoints(me.lat, me.lng, loc.lat, loc.lng);
              }
              // With no signal a rider's dot is where they were last heard
              // from, and so is the distance: say how long ago that was.
              final seenNow = (widget.signalClock ?? DateTime.now)();
              final seen = !isMe &&
                      hasLoc &&
                      _noSignal &&
                      seenNow.difference(loc.at) >= _staleAfter
                  ? liveAgo(loc.at, seenNow)
                  : null;

              return Semantics(
                button: hasLoc,
                label: [
                  talking ?? (isMe ? 'You' : name),
                  if (seen != null)
                    'last seen ${seen.toLowerCase()}'
                  else if (dist != null)
                    '${_formatDist(dist)} away',
                  if (stopped)
                    'stopped'
                  else if (!hasLoc && !_routeOnly)
                    'not sharing',
                ].join(', '),
                excludeSemantics: true,
                child: Pressable(
                  onTap: !hasLoc
                      ? null
                      : () {
                          _mapController?.animateCamera(
                              CameraUpdate.newLatLngZoom(LatLng(loc.lat, loc.lng), 15));
                          setState(() => _selectedMemberId =
                              _selectedMemberId == uid ? null : uid);
                        },
                  child: AnimatedContainer(
                    duration: AppDuration.fast,
                    margin: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                    decoration: BoxDecoration(
                      color: isSelected ? color.withValues(alpha: 0.10) : Colors.transparent,
                      borderRadius: AppRadius.cardR,
                      border: Border.all(
                          color: isSelected ? color.withValues(alpha: 0.30) : Colors.transparent),
                    ),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Stack(clipBehavior: Clip.none, children: [
                        // Their photo, or initials, ringed in their map
                        // colour; dimmed while they are not sharing. On
                        // air, the talking ring takes the colour's place in
                        // the same 5 pt round the face, so nothing shifts.
                        Opacity(
                          key: ValueKey('live-strip-avatar-$uid'),
                          opacity: hasLoc || _routeOnly ? 1 : 0.5,
                          child: Container(
                            width: 44,
                            height: 44,
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                  color: talking != null
                                      ? Colors.transparent
                                      : color,
                                  width: 2),
                            ),
                            child: TalkingRing(
                              key: ValueKey('live-strip-ring-$uid'),
                              on: talking != null,
                              size: 34,
                              gapColor: c.surfaceRaised,
                              // No photo, or it fails: initials on their
                              // own colour, as their pin on the map.
                              child: Avatar(
                                key: ValueKey('live-strip-face-$uid'),
                                size: 34,
                                name: name,
                                imageUrl: p['profilePicture']?.toString(),
                                fallbackFill: color,
                                fallbackText: isMe ? c.onBrand : c.onInk,
                                fallbackLabel: isMe ? 'You' : null,
                              ),
                            ),
                          ),
                        ),
                        // The green dot says "here now": not for a rider
                        // last heard from before the signal went.
                        if (hasLoc && seen == null)
                          Positioned(
                            top: -2,
                            right: -2,
                            child: Container(
                              width: 13,
                              height: 13,
                              decoration: BoxDecoration(
                                color: c.ok,
                                shape: BoxShape.circle,
                                border: Border.all(color: c.surfaceRaised, width: 2),
                              ),
                            ),
                          ),
                      ]),
                      const SizedBox(height: AppSpacing.xxs + 2),
                      Text(isMe ? 'You' : name.split(' ')[0],
                          style: AppTypography.caption.copyWith(
                              color: c.ink, fontWeight: FontWeight.w700)),
                      if (stopped)
                        Text('Stopped',
                            key: const Key('live-me-stopped'),
                            style: AppTypography.caption.copyWith(color: c.ink2))
                      else if (seen != null)
                        Text(seen,
                            key: ValueKey('live-seen-$uid'),
                            style: AppTypography.caption.copyWith(color: c.ink2))
                      else if (dist != null)
                        Text(_formatDist(dist),
                            style: AppTypography.caption.copyWith(
                                color: c.route, fontWeight: FontWeight.w700))
                      else if (isMe && hasLoc)
                        Text('Here',
                            style: AppTypography.caption.copyWith(
                                color: c.ok, fontWeight: FontWeight.w700))
                      else
                        Text(hasLoc || _routeOnly ? '–' : 'Not sharing',
                            style: AppTypography.caption.copyWith(color: c.ink3)),
                    ]),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}

/// The red SOS button over the map.
class _SosButton extends StatelessWidget {
  const _SosButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: 'Send an SOS',
      excludeSemantics: true,
      child: Pressable(
        key: const Key('live-sos-button'),
        onTap: onTap,
        scale: 0.92,
        child: Container(
          width: 60,
          height: 60,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.bad,
            shape: BoxShape.circle,
            border: Border.all(color: c.surfaceRaised, width: 3),
            boxShadow: [
              BoxShadow(color: c.scrim.withValues(alpha: 0.22), blurRadius: 12),
            ],
          ),
          child: Text('SOS',
              style: AppTypography.callout
                  .copyWith(color: c.onInk, fontWeight: FontWeight.w800)),
        ),
      ),
    );
  }
}

/// "Signal": the dark button over the map that opens "Signal the group".
class _SignalButton extends StatelessWidget {
  const _SignalButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: 'Signal the group',
      excludeSemantics: true,
      child: Pressable(
        key: const Key('live-signal-button'),
        onTap: onTap,
        scale: 0.94,
        child: Container(
          height: AppTouch.min,
          padding: const EdgeInsetsDirectional.only(
              start: AppSpacing.sm, end: AppSpacing.md),
          decoration: BoxDecoration(
            color: c.strong,
            borderRadius: AppRadius.pillR,
            boxShadow: [
              BoxShadow(color: c.scrim.withValues(alpha: 0.22), blurRadius: 12),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.campaign_rounded, size: 20, color: c.highlight),
              const SizedBox(width: AppSpacing.xxs + 2),
              Text('Signal',
                  style: AppTypography.callout
                      .copyWith(color: c.onStrong, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Report": the lime button over the map that opens the hazard sheet.
class _ReportButton extends StatelessWidget {
  const _ReportButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: 'Report a hazard',
      excludeSemantics: true,
      child: Pressable(
        key: const Key('live-report-button'),
        onTap: onTap,
        scale: 0.94,
        child: Container(
          height: AppTouch.min,
          padding: const EdgeInsetsDirectional.only(
              start: AppSpacing.sm, end: AppSpacing.md),
          decoration: BoxDecoration(
            color: c.highlight,
            borderRadius: AppRadius.pillR,
            boxShadow: [
              BoxShadow(color: c.scrim.withValues(alpha: 0.22), blurRadius: 12),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.warning_amber_rounded, size: 20, color: c.onHighlight),
              const SizedBox(width: AppSpacing.xxs + 2),
              Text('Report',
                  style: AppTypography.callout
                      .copyWith(color: c.onHighlight, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A button in the panel while a pin is being placed: an outline, or the
/// lime fill for the one that goes on. Dimmed while it cannot be used.
class _PanelButton extends StatelessWidget {
  const _PanelButton(
      {super.key, required this.label, required this.onTap, this.filled = false});

  final String label;
  final VoidCallback? onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final fg = filled ? c.onHighlight : c.ink;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        borderRadius: AppRadius.pillR,
        child: Opacity(
          opacity: onTap == null ? 0.45 : 1,
          child: Container(
            height: AppTouch.min,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: filled ? c.highlight : c.surfaceRaised,
              borderRadius: AppRadius.pillR,
              border: Border.all(color: filled ? c.highlight : c.rule),
            ),
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.callout
                    .copyWith(color: fg, fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    );
  }
}

// ── Pulsing live dot ───────────────────────────────────────────────────────────

class _PulseDot extends StatefulWidget {
  const _PulseDot();
  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))
      ..repeat(reverse: true);
    _anim = Tween<double>(begin: 0.35, end: 1.0)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final ok = context.c.ok;
    return AnimatedBuilder(
      animation: _anim,
      builder: (_, __) => Container(
        width: 9, height: 9,
        decoration: BoxDecoration(color: ok.withValues(alpha: _anim.value), shape: BoxShape.circle),
      ),
    );
  }
}
