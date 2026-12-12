import 'dart:async';
import '../theme/flettra_colors.dart';
import '../theme/app_typography.dart';
import 'dart:ui' as ui;

import 'package:dio/dio.dart' show CancelToken, DioException, DioExceptionType;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/live_ride_session.dart';
import '../services/live_socket.dart';
import '../services/nearby_poi_service.dart';
import '../widgets/avatar.dart';
import '../widgets/live/live_banners.dart';
import '../widgets/live/live_map_view.dart';
import '../widgets/live/live_ride_panel.dart';
import '../widgets/live/pin_glide.dart';
import '../widgets/live/ride_chat_page.dart';
import '../widgets/live/sos_sheet.dart';
import '../utils/lagging_riders.dart';
import '../utils/live_route.dart';
import '../utils/ride_schedule.dart';
import '../utils/user_display.dart';
import '../utils/map_view_pref.dart';
import '../theme/app_spacing.dart';
import '../widgets/motion.dart';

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

  @override
  State<GroupLiveMapScreen> createState() => _GroupLiveMapScreenState();
}

class _GroupLiveMapScreenState extends State<GroupLiveMapScreen>
    with SingleTickerProviderStateMixin {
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
  int _markerGen = 0;
  String _markerKey = '';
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

  /// Satellite imagery with road and place names over it, in place of the road
  /// map. Remembered between visits.
  bool _satellite = false;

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

  // ── POI marker bitmap ─────────────────────────────────────────────────────

  Future<BitmapDescriptor> _buildPoiMarker(PoiCategory cat, {bool highlight = false}) async {
    const size = 40.0;
    const pinH = 52.0;
    final color = Color(cat.colorValue);
    final bgColor = highlight ? color : color.withValues(alpha: 0.85);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, size, pinH));

    // Shadow
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(2, 4, size - 4, size - 4), const Radius.circular(10)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.2)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );

    // Rounded square
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, size, size - 4), const Radius.circular(10)),
      Paint()..color = bgColor,
    );

    // White inner ring if highlighted (next on route)
    if (highlight) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(2, 2, size - 4, size - 6), const Radius.circular(8)),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.3)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }

    // Letter
    final letter = cat.key == 'medical' ? '+' : cat.label[0].toUpperCase();
    final tp = TextPainter(
      text: TextSpan(
        text: letter,
        style: TextStyle(
          color: context.c.surfaceRaised,
          fontSize: highlight ? 18 : 16,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    const rectH = size - 4;
    tp.paint(canvas, Offset((size - tp.width) / 2, (rectH - tp.height) / 2));

    // Pin triangle
    final tri = Path()
      ..moveTo(size / 2 - 4, size - 4)
      ..lineTo(size / 2, pinH)
      ..lineTo(size / 2 + 4, size - 4)
      ..close();
    canvas.drawPath(tri, Paint()..color = bgColor);

    final pic  = recorder.endRecording();
    final img  = await pic.toImage(size.toInt(), pinH.toInt());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return BitmapDescriptor.bytes(data!.buffer.asUint8List());
  }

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
        '${m.id}:${m.lat.toStringAsFixed(5)},${m.lng.toStringAsFixed(5)}:${m.alert}',
      Theme.of(context).brightness.name,
    ].join('|');
    if (_mine && key == _markerKey) return;
    _markerKey = key;
    final gen = ++_markerGen;
    final shown = _mine ? markers : const <LiveMapMarker>[];
    _glider.retarget(
      {for (final m in shown) m.id: (lat: m.lat, lng: m.lng)},
      reduced: prefersReducedMotion(context),
    );
    final out = <(LiveMapMarker, BitmapDescriptor)>[];
    for (final m in shown) {
      final icon = await livePinFor(context, m);
      if (!mounted || gen != _markerGen) return;
      out.add((m, icon));
    }
    if (!mounted || gen != _markerGen) return;
    setState(() => _memberPins = out);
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

  void _onSession() {
    if (!mounted) return;
    setState(() {});
    _rebuildMarkers();
    _followStatus();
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
    live.socket.on('connect', (_) => live.socket.emit('joinRideLive', widget.rideId));
    live.socket.on('rideStatus', (data) {
      if (!mounted || data is! Map) return;
      if ('${data['rideId'] ?? ''}' != widget.rideId) return;
      final status = '${data['status'] ?? ''}';
      if (status.isNotEmpty) _session.noteStatus(widget.rideId, status);
      _followStatus();
      unawaited(_reread());
    });
    live.leaveWhileAway(onBack: _reread);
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
        for (final poi in results) {
          final isNext = poi.id == _nextOnRoute?.id;
          final icon = await _buildPoiMarker(cat, highlight: isNext);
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

  @override
  void initState() {
    super.initState();
    // Only one map at a time: the floating window stays away while this is up.
    _session.blockFloat(this);
    _session.addListener(_onSession);
    _focusPending = widget.focusUserId;
    if (!GroupLiveMapScreen.showGoogleMap) _mapReady = true;
    _ride = widget.ride;
    _myId = widget.currentUserId ?? _session.myId;
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    _start();
    loadSatelliteView().then((saved) {
      if (mounted && saved != _satellite) setState(() => _satellite = saved);
    });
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
  }

  void _toggleSatellite() {
    setState(() => _satellite = !_satellite);
    saveSatelliteView(_satellite);
  }

  @override
  void dispose() {
    _glider.dispose();
    _tick?.cancel();
    _session.removeListener(_onSession);
    _session.unblockFloat(this);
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
      if (!mounted) return;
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
    _measurePanel();

    return Scaffold(
      body: Stack(
        children: [
          // ── Map ──────────────────────────────────────────────────────────
          if (!GroupLiveMapScreen.showGoogleMap)
            const SizedBox.expand(key: Key('full-map-stand-in'))
          else
          ListenableBuilder(
            listenable: _glider,
            builder: (context, _) => GoogleMap(
              initialCameraPosition: const CameraPosition(
                  target: LatLng(20.5937, 78.9629), zoom: 5),
              markers: {..._memberMarkersNow(), ..._poiMarkers},
              polylines: {
                if (route != null)
                  Polyline(
                    polylineId: const PolylineId('route'),
                    points: [for (final p in route.points) LatLng(p.lat, p.lng)],
                    color: c.route,
                    width: 5,
                  ),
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
              mapType: _satellite ? MapType.hybrid : MapType.normal,
              style: Theme.of(context).brightness == Brightness.dark
                  ? liveDarkMapStyle
                  : null,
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
                          const _PulseDot(),
                          const SizedBox(width: AppSpacing.xs),
                          Text(
                            sharingLabel(_members.length, _riderCount),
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
                  if (sos.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.xs),
                    LiveSosBanner(
                      sos: sos.first,
                      mine: sos.first.userId == _myId,
                      onShow: () => _showSos(sos.first),
                      onDismiss: () => _session.dismissSos(sos.first),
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
                          toggled: _satellite,
                          label: 'Satellite view',
                          child: Tooltip(
                            message: _satellite ? 'Show the map' : 'Show satellite',
                            excludeFromSemantics: true,
                            child: _mapButton(
                              icon: Icons.layers_rounded,
                              onTap: _toggleSatellite,
                              active: _satellite,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        // There was no way back to your own position once you
                        // had panned away.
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
                    child: Column(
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
    required IconData icon,
    required VoidCallback onTap,
    bool active = false,
    Color? iconColor,
  }) {
    final c = context.c;
    return Pressable(
      onTap: onTap,
      scale: 0.9,
      child: Container(
        width: AppTouch.min,
        height: AppTouch.min,
        decoration: BoxDecoration(
          color: active ? c.ink : c.surfaceRaised.withValues(alpha: 0.96),
          shape: BoxShape.circle,
          border: Border.all(color: active ? c.ink : c.rule),
          boxShadow: [
            BoxShadow(color: c.scrim.withValues(alpha: 0.18), blurRadius: 12),
          ],
        ),
        child: Icon(icon, size: 20, color: active ? c.onInk : (iconColor ?? c.ink)),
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
          children: NearbyPoiService.categories.entries.map((entry) {
            final cat = entry.value;
            final isActive = _activeCategoryKey == cat.key;
            final isLoading = isActive && _poisLoading;
            final catColor = Color(cat.colorValue);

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
                          child: CircularProgressIndicator(strokeWidth: 2, color: context.c.onBrand.withValues(alpha: 0.8)))
                      : Text(cat.emoji, style: const TextStyle(fontSize: 14)),
                  const SizedBox(width: 5),
                  Text(
                    cat.label,
                    style: AppTypography.dmSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isActive ? context.c.onBrand : context.c.ink2,
                    ),
                  ),
                  if (isActive && _pois.isNotEmpty) ...[
                    const SizedBox(width: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(color: context.c.surfaceRaised.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(8)),
                      child: Text(
                        '${_pois.length}',
                        style: AppTypography.dmSans(fontSize: 10, fontWeight: FontWeight.w800, color: context.c.onBrand),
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
            child: Center(child: Text(cat.emoji, style: const TextStyle(fontSize: 16))),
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
                  child: Text('NEXT', style: AppTypography.dmSans(fontSize: 8, fontWeight: FontWeight.w800, color: context.c.onBrand, letterSpacing: 0.5)),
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

  Widget _buildMemberStrip() {
    final c = context.c;
    final me = _mine ? _session.myPosition : null;
    return Column(
      key: const ValueKey('members'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.xs),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.sm, 0, AppSpacing.sm, AppSpacing.md),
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

              double? dist;
              if (hasLoc && me != null && !isMe) {
                dist = kmBetweenPoints(me.lat, me.lng, loc.lat, loc.lng);
              }

              return Semantics(
                button: hasLoc,
                label: [
                  isMe ? 'You' : name,
                  if (dist != null) '${_formatDist(dist)} away',
                  if (stopped) 'stopped' else if (!hasLoc) 'not sharing',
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
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: hasLoc ? color : c.surfaceSunken,
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: Text(
                              Avatar.initialsOf(name) ?? '•',
                              style: AppTypography.heading.copyWith(
                                  color: hasLoc
                                      ? (isMe ? c.onBrand : c.onInk)
                                      : c.ink3,
                                  fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                        if (hasLoc)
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
                      else if (dist != null)
                        Text(_formatDist(dist),
                            style: AppTypography.caption.copyWith(
                                color: c.route, fontWeight: FontWeight.w700))
                      else if (isMe && hasLoc)
                        Text('Here',
                            style: AppTypography.caption.copyWith(
                                color: c.ok, fontWeight: FontWeight.w700))
                      else
                        Text(hasLoc ? '–' : 'Not sharing',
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
