import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../core/services/geocoding_service.dart';
import '../../core/services/location_service.dart';
import '../../core/services/route_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';

// ─────────────────────────────────────────────────────────────
//  CONFIG
// ─────────────────────────────────────────────────────────────

/// Distance from the route (metres) before we call the user "off route".
const double _offRouteThreshold = 40;

/// Distance to the destination (metres) that counts as "arrived".
const double _arrivalRadius = 20;

/// Set this to your Android applicationId / iOS bundle id (OSM tile policy).
const String _userAgentPackage = 'com.example.new_app_1st';

// ─────────────────────────────────────────────────────────────
//  SCREEN
// ─────────────────────────────────────────────────────────────

class NavigationScreen extends StatefulWidget {
  const NavigationScreen({super.key});

  @override
  State<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends State<NavigationScreen> {
  final LocationService _locationService = LocationService();
  final RouteService _routeService = RouteService();
  final GeocodingService _geocodingService = GeocodingService();
  final FlutterTts _tts = FlutterTts();

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final MapController _mapController = MapController();

  Timer? _searchDebounce;
  StreamSubscription<Position>? _positionSub;
  int _searchRequestId = 0;

  // Location + search
  Position? _position;
  PlaceResult? _selectedPlace;
  List<PlaceResult> _searchResults = [];
  final List<PlaceResult> _recent = [];

  // Route + live progress
  RouteResult? _route;
  List<double> _cum = []; // cumulative metres along the polyline
  List<double> _stepEnds = []; // cumulative metres at the end of each step
  int _nearestSeg = 0;
  int _stepIndex = 0;
  double _traveled = 0;
  double _remaining = 0;
  double _distToNext = 0;
  double _offRouteDist = 0;

  // Guidance bookkeeping
  final Set<String> _prompted = {};
  int _offCount = 0;
  bool _offAnnounced = false;
  DateTime _lastReroute = DateTime.fromMillisecondsSinceEpoch(0);

  // Flags
  bool _isLoading = true;
  bool _isSearching = false;
  bool _isRouting = false;
  bool _isTracking = false;
  bool _followUser = true;
  bool _mapReady = false;
  bool _panelExpanded = false;
  bool _navigating = false;
  bool _muted = false;

  String? _error;

  bool get _offRoute => _route != null && _offRouteDist > _offRouteThreshold;

  // ── lifecycle ──────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(() => setState(() {}));
    unawaited(_initTts());
    _getLocation();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchRequestId++;
    _positionSub?.cancel();
    _tts.stop();
    _searchController.dispose();
    _searchFocus.dispose();
    _mapController.dispose();
    super.dispose();
  }

  // ── voice ──────────────────────────────────────────────────

  Future<void> _initTts() async {
    try {
      await _tts.setLanguage('en-US');
      await _tts.setSpeechRate(0.5);
      await _tts.setVolume(1.0);
    } catch (_) {}
  }

  Future<void> _speak(
      String text, {
        bool interrupt = false,
        bool force = false,
      }) async {
    if ((_muted && !force) || text.isEmpty) return;
    try {
      if (interrupt) await _tts.stop();
      await _tts.speak(text);
    } catch (_) {}
  }

  void _toggleMute() {
    HapticFeedback.selectionClick();
    setState(() => _muted = !_muted);
    if (_muted) {
      _tts.stop();
    } else {
      _speak('Voice guidance on.');
    }
  }

  void _speakStatus() {
    HapticFeedback.mediumImpact();
    final p = _position;
    if (p == null) return;

    final parts = <String>[];
    if (p.speed > 0.5 && p.heading > 0) {
      parts.add('You are facing ${_cardinal(p.heading)}.');
    }

    final route = _route;
    if (route != null) {
      parts.add('${_speakDist(_remaining)} remaining, '
          '${_speakDur(_timeLeft)}.');
      if (_offRoute) {
        parts.add('You are ${_speakDist(_offRouteDist)} away from the route.');
      } else {
        parts.add(_nextInstructionSpeech());
      }
    } else if (_selectedPlace != null) {
      final d = Geolocator.distanceBetween(
        p.latitude,
        p.longitude,
        _selectedPlace!.location.latitude,
        _selectedPlace!.location.longitude,
      );
      parts.add('${_selectedPlace!.name} is ${_speakDist(d)} away in a '
          'straight line. Press Get route for walking directions.');
    } else {
      parts.add('Location found, accurate to ${p.accuracy.round()} meters. '
          'Search for a destination to begin.');
    }
    _speak(parts.join(' '), interrupt: true, force: true);
  }

  String _nextInstructionSpeech() {
    final steps = _route?.steps;
    if (steps == null || steps.isEmpty) return 'Follow the route.';
    if (_stepIndex + 1 >= steps.length) {
      return 'Your destination is in ${_speakDist(_distToNext)}.';
    }
    return 'In ${_speakDist(_distToNext)}, ${steps[_stepIndex + 1].instruction}.';
  }

  // ── location ───────────────────────────────────────────────

  Future<void> _getLocation() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final position = await _locationService.getCurrentLocation();
      if (!mounted) return;
      setState(() {
        _position = position;
        _isLoading = false;
      });
      _startTracking();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _clean(e);
        _isLoading = false;
      });
    }
  }

  void _startTracking() {
    if (_isTracking) return;
    _positionSub?.cancel();
    setState(() {
      _isTracking = true;
      _error = null;
    });

    _positionSub = _locationService.getLocationStream().listen(
      _onPosition,
      onError: (Object e) {
        if (!mounted) return;
        setState(() {
          _isTracking = false;
          _error = 'GPS error: ${_clean(e)}';
        });
      },
    );
  }

  Future<void> _pauseTracking() async {
    await _positionSub?.cancel();
    _positionSub = null;
    if (mounted) setState(() => _isTracking = false);
  }

  void _toggleTracking() {
    HapticFeedback.selectionClick();
    if (_navigating) return; // GPS must stay on while navigating
    _isTracking ? _pauseTracking() : _startTracking();
  }

  void _onPosition(Position p) {
    if (!mounted) return;
    setState(() {
      _position = p;
      _updateProgress(p);
    });

    if (_followUser && _mapReady) {
      _mapController.move(
        LatLng(p.latitude, p.longitude),
        _navigating ? 18 : 17,
      );
    }
    _guide(p);
  }

  void _recenter() {
    HapticFeedback.selectionClick();
    final p = _position;
    if (p == null || !_mapReady) return;
    setState(() => _followUser = true);
    _mapController.move(
      LatLng(p.latitude, p.longitude),
      _navigating ? 18 : 17,
    );
  }

  // ── route progress maths ───────────────────────────────────

  void _prepareRoute(RouteResult r) {
    final pts = r.points;
    _cum = List<double>.filled(pts.length, 0);
    for (var i = 1; i < pts.length; i++) {
      _cum[i] = _cum[i - 1] +
          Geolocator.distanceBetween(
            pts[i - 1].latitude,
            pts[i - 1].longitude,
            pts[i].latitude,
            pts[i].longitude,
          );
    }
    final total = _cum.isEmpty ? 0.0 : _cum.last;

    // Step distances are scaled so they add up to the polyline length.
    final steps = r.steps;
    final sum = steps.fold<double>(0, (s, e) => s + e.distance.toDouble());
    final scale = sum > 0 ? total / sum : 1.0;
    var acc = 0.0;
    _stepEnds = [for (final s in steps) acc += s.distance.toDouble() * scale];

    _nearestSeg = 0;
    _stepIndex = 0;
    _traveled = 0;
    _remaining = total;
    _distToNext = _stepEnds.isNotEmpty ? _stepEnds.first : total;
    _offRouteDist = 0;
    _offCount = 0;
    _offAnnounced = false;
    _prompted.clear();
  }

  /// Distance (m) from point [p] to segment a-b, plus position t (0..1) on it.
  (double, double) _toSegment(LatLng p, LatLng a, LatLng b) {
    const m = 111320.0;
    final cosLat = math.cos(a.latitude * math.pi / 180);
    final abx = (b.longitude - a.longitude) * cosLat * m;
    final aby = (b.latitude - a.latitude) * m;
    final apx = (p.longitude - a.longitude) * cosLat * m;
    final apy = (p.latitude - a.latitude) * m;
    final len2 = abx * abx + aby * aby;
    final t = len2 == 0
        ? 0.0
        : ((apx * abx + apy * aby) / len2).clamp(0.0, 1.0).toDouble();
    final dx = apx - abx * t;
    final dy = apy - aby * t;
    return (math.sqrt(dx * dx + dy * dy), t);
  }

  void _updateProgress(Position p) {
    final route = _route;
    if (route == null || route.points.length < 2 || _cum.length < 2) return;

    final pts = route.points;
    final me = LatLng(p.latitude, p.longitude);

    var bestSeg = _nearestSeg;
    var bestDist = double.infinity;
    var bestT = 0.0;

    void scan(int from, int to) {
      for (var i = from; i < to; i++) {
        final (d, t) = _toSegment(me, pts[i], pts[i + 1]);
        if (d < bestDist) {
          bestDist = d;
          bestSeg = i;
          bestT = t;
        }
      }
    }

    // Look near the last known spot first, then everywhere if that fails.
    scan(math.max(0, _nearestSeg - 3),
        math.min(pts.length - 1, _nearestSeg + 60));
    if (bestDist > _offRouteThreshold) scan(0, pts.length - 1);

    final segLen = _cum[bestSeg + 1] - _cum[bestSeg];
    _nearestSeg = bestSeg;
    _offRouteDist = bestDist;
    _traveled = _cum[bestSeg] + bestT * segLen;
    _remaining = math.max(0.0, _cum.last - _traveled);

    if (_stepEnds.isEmpty) {
      _stepIndex = 0;
      _distToNext = _remaining;
    } else {
      var i = 0;
      while (i < _stepEnds.length - 1 && _traveled >= _stepEnds[i]) {
        i++;
      }
      _stepIndex = i;
      _distToNext = math.max(0.0, _stepEnds[i] - _traveled);
    }
  }

  double get _timeLeft {
    final r = _route;
    if (r == null || r.distance <= 0) return 0;
    return r.duration.toDouble() * (_remaining / r.distance.toDouble());
  }

  // ── live guidance ──────────────────────────────────────────

  void _guide(Position p) {
    final route = _route;
    if (!_navigating || route == null || p.accuracy > 60) return;

    // Arrived?
    if (_remaining < _arrivalRadius) {
      _arrive();
      return;
    }

    // Off route? (3 bad fixes in a row, to ignore GPS jitter)
    if (_offRouteDist > _offRouteThreshold) {
      _offCount++;
      if (_offCount >= 3) _handleOffRoute();
      return;
    }
    _offCount = 0;
    if (_offAnnounced) {
      _offAnnounced = false;
      _speak('Back on route.', interrupt: true);
    }

    // Upcoming manoeuvre prompts.
    final steps = route.steps;
    final hasNext = _stepIndex + 1 < steps.length;
    final text = hasNext
        ? steps[_stepIndex + 1].instruction.toString()
        : 'You will arrive at your destination';

    if (_distToNext < 25 && _prompted.add('$_stepIndex:near')) {
      HapticFeedback.heavyImpact();
      _speak(hasNext ? '$text.' : 'Your destination is just ahead.',
          interrupt: true);
    } else if (_distToNext < 100 && _prompted.add('$_stepIndex:far')) {
      HapticFeedback.mediumImpact();
      _speak('In ${_speakDist(_distToNext)}, ${text.toLowerCase()}.');
    }
  }

  void _handleOffRoute() {
    if (!_offAnnounced) {
      _offAnnounced = true;
      HapticFeedback.heavyImpact();
      _speak('You are off route. Recalculating.', interrupt: true);
    }
    final now = DateTime.now();
    if (!_isRouting &&
        now.difference(_lastReroute) > const Duration(seconds: 12)) {
      _lastReroute = now;
      _calculateRoute(reroute: true);
    }
  }

  void _arrive() {
    HapticFeedback.heavyImpact();
    final name = _selectedPlace?.name ?? 'your destination';
    setState(() => _navigating = false);
    _speak('You have arrived at $name.', interrupt: true);
  }

  void _startNavigation() {
    if (_route == null) return;
    HapticFeedback.mediumImpact();
    final steps = _route!.steps;
    setState(() {
      _navigating = true;
      _followUser = true;
      _panelExpanded = false;
      _prompted.clear();
      _offCount = 0;
      _offAnnounced = false;
    });
    _recenter();
    final first = steps.isNotEmpty ? ' ${steps.first.instruction}.' : '';
    _speak(
      'Navigation started. ${_speakDist(_remaining)}, '
          '${_speakDur(_timeLeft)}.$first',
      interrupt: true,
    );
  }

  void _endNavigation({bool speak = true}) {
    HapticFeedback.mediumImpact();
    setState(() => _navigating = false);
    if (speak) _speak('Navigation ended.', interrupt: true);
  }

  // ── search ─────────────────────────────────────────────────

  void _onSearchChanged(String query) {
    _searchDebounce?.cancel();
    final requestId = ++_searchRequestId;

    if (query.trim().length < 3) {
      setState(() {
        _searchResults = [];
        _isSearching = false;
      });
      return;
    }

    setState(() {});
    _searchDebounce = Timer(
      const Duration(milliseconds: 500),
          () => _searchPlaces(query, requestId),
    );
  }

  Future<void> _searchPlaces(String query, int requestId) async {
    final p = _position;
    if (p == null) return;

    setState(() {
      _isSearching = true;
      _error = null;
    });

    try {
      final results = await _geocodingService.searchPlaces(
        query: query,
        focusPoint: LatLng(p.latitude, p.longitude),
      );
      if (!mounted || requestId != _searchRequestId) return;
      setState(() {
        _searchResults = results;
        _isSearching = false;
      });
      if (results.isEmpty) _speak('No places found.');
    } catch (e) {
      if (!mounted || requestId != _searchRequestId) return;
      setState(() {
        _isSearching = false;
        _searchResults = [];
        _error = _clean(e);
      });
    }
  }

  void _selectDestination(PlaceResult place) {
    HapticFeedback.selectionClick();
    _searchDebounce?.cancel();
    _searchRequestId++;
    FocusScope.of(context).unfocus();

    _recent.removeWhere((r) =>
    r.name == place.name && r.location == place.location);
    _recent.insert(0, place);
    if (_recent.length > 5) _recent.removeLast();

    setState(() {
      _selectedPlace = place;
      _searchController.text = place.name;
      _searchResults = [];
      _route = null;
      _navigating = false;
      _cum = [];
      _stepEnds = [];
      _offRouteDist = 0;
      _error = null;
      _panelExpanded = false;
      _followUser = false;
    });

    if (_mapReady) _mapController.move(place.location, 16);
    _speak('${place.name} selected. ${_speakDist(place.distanceFromUser.toDouble())} '
        'away. Press Get route.');
  }

  void _clearSearch() {
    HapticFeedback.selectionClick();
    _searchController.clear();
    _searchDebounce?.cancel();
    _searchRequestId++;
    setState(() {
      _searchResults = [];
      _route = null;
      _selectedPlace = null;
      _navigating = false;
      _isSearching = false;
      _offRouteDist = 0;
      _error = null;
    });
  }

  // ── routing ────────────────────────────────────────────────

  Future<void> _calculateRoute({bool reroute = false}) async {
    final p = _position;
    final dest = _selectedPlace;
    if (p == null || dest == null || _isRouting) return;

    if (!reroute) HapticFeedback.mediumImpact();
    setState(() {
      _isRouting = true;
      _error = null;
      if (!reroute) _route = null;
    });

    try {
      final result = await _routeService.getWalkingRoute(
        start: LatLng(p.latitude, p.longitude),
        destination: dest.location,
      );
      if (!mounted) return;

      if (result.points.length < 2) {
        throw Exception('No walking route was found to this place.');
      }

      setState(() {
        _route = result;
        _isRouting = false;
        _prepareRoute(result);
        if (_position != null) _updateProgress(_position!);
      });

      if (reroute) {
        _speak('New route found. ${_nextInstructionSpeech()}', interrupt: true);
      } else {
        _speak('Route found. ${_speakDist(result.distance.toDouble())}, '
            '${_speakDur(result.duration.toDouble())}. '
            'Press Start navigation when you are ready.');
        if (_mapReady) {
          _followUser = false;
          _mapController.fitCamera(
            CameraFit.coordinates(
              coordinates: result.points,
              padding: const EdgeInsets.fromLTRB(40, 140, 40, 340),
            ),
          );
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isRouting = false;
        _error = _clean(e);
      });
      _speak('Sorry, I could not find a route.');
    }
  }

  // ── helpers ────────────────────────────────────────────────

  String _clean(Object e) =>
      e.toString().replaceFirst(RegExp(r'^(Exception|Error): '), '');

  String _fmtDist(double m) =>
      m >= 1000 ? '${(m / 1000).toStringAsFixed(1)} km' : '${m.round()} m';

  String _fmtDur(double s) {
    final min = (s / 60).round();
    if (min < 1) return '<1 min';
    if (min < 60) return '$min min';
    return '${min ~/ 60} h ${min % 60} min';
  }

  String _speakDist(double m) {
    if (m >= 1000) return '${(m / 1000).toStringAsFixed(1)} kilometers';
    final r = m >= 100 ? (m / 10).round() * 10 : m.round();
    return '$r meters';
  }

  String _speakDur(double s) {
    final min = (s / 60).round();
    if (min < 1) return 'less than a minute';
    return 'about $min ${min == 1 ? "minute" : "minutes"}';
  }

  String _cardinal(double heading) {
    const dirs = [
      'north', 'north-east', 'east', 'south-east',
      'south', 'south-west', 'west', 'north-west',
    ];
    return dirs[((heading % 360) / 45).round() % 8];
  }

  IconData _iconFor(String instruction) {
    final t = instruction.toLowerCase();
    if (t.contains('u-turn')) return Icons.u_turn_left_rounded;
    if (t.contains('left')) return Icons.turn_left_rounded;
    if (t.contains('right')) return Icons.turn_right_rounded;
    if (t.contains('arrive') || t.contains('destination')) {
      return Icons.flag_rounded;
    }
    return Icons.straight_rounded;
  }

  Future<bool> _confirmExit() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('End navigation?'),
        content: const Text('You are still navigating. Do you want to stop?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep going'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('End'),
          ),
        ],
      ),
    );
    return leave ?? false;
  }

  // ── build ──────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return _loadingView();
    if (_position == null) return _errorView();

    final theme = Theme.of(context);
    final p = _position!;
    final me = LatLng(p.latitude, p.longitude);

    return PopScope(
      canPop: !_navigating,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await _confirmExit();
        if (!leave || !mounted) return;
        _endNavigation(speak: false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.of(context).pop();
        });
      },
      child: Scaffold(
        body: Stack(
          children: [
            ExcludeSemantics(child: _map(me, p, theme)),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_navigating && _route != null)
                      _instructionBanner(theme)
                    else ...[
                      _searchBar(theme),
                      _resultsCard(theme),
                    ],
                  ],
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: _mapControls(theme),
                    ),
                  ),
                  _panel(theme),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _loadingView() {
    return Scaffold(
      appBar: AppBar(title: const Text('Navigation')),
      body: const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 20),
            Text('Finding your location…'),
          ],
        ),
      ),
    );
  }

  Widget _errorView() {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Navigation')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.location_off_rounded,
                  size: 72, color: theme.colorScheme.error),
              const SizedBox(height: AppSpacing.md),
              Text(
                _error ?? 'Location unavailable',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: AppSpacing.lg),
              FilledButton.icon(
                onPressed: _getLocation,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Try again'),
              ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                onPressed: Geolocator.openAppSettings,
                icon: const Icon(Icons.settings_rounded),
                label: const Text('Open settings'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── map ────────────────────────────────────────────────────

  Widget _map(LatLng me, Position p, ThemeData theme) {
    final route = _route;
    final pts = route?.points ?? const <LatLng>[];
    final hasRoute = route != null && pts.length >= 2;

    final passed = hasRoute && _navigating
        ? pts.sublist(0, math.min(_nearestSeg + 1, pts.length))
        : const <LatLng>[];
    final ahead = hasRoute
        ? [
      if (!_offRoute) me,
      ...pts.sublist(math.min(_nearestSeg + 1, pts.length - 1)),
    ]
        : const <LatLng>[];

    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: me,
        initialZoom: 16,
        onMapReady: () => _mapReady = true,
        onPositionChanged: (camera, hasGesture) {
          if (hasGesture && _followUser) {
            setState(() => _followUser = false);
          }
        },
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: _userAgentPackage,
        ),
        if (hasRoute)
          PolylineLayer(
            polylines: [
              if (passed.length >= 2)
                Polyline(
                  points: passed,
                  strokeWidth: 7,
                  color: Colors.grey,
                ),
              Polyline(
                points: ahead,
                strokeWidth: 8,
                color: AppColors.purple,
                borderStrokeWidth: 2,
                borderColor: Colors.white,
              ),
            ],
          ),
        CircleLayer(
          circles: [
            CircleMarker(
              point: me,
              radius: p.accuracy.clamp(5.0, 80.0).toDouble(),
              useRadiusInMeter: true,
              color: AppColors.purple.withValues(alpha: 0.15),
              borderColor: AppColors.purple.withValues(alpha: 0.5),
              borderStrokeWidth: 1,
            ),
          ],
        ),
        MarkerLayer(
          markers: [
            if (_selectedPlace != null)
              Marker(
                point: _selectedPlace!.location,
                width: 52,
                height: 52,
                child: const Icon(
                  Icons.location_on,
                  color: AppColors.danger,
                  size: 48,
                ),
              ),
            Marker(
              point: me,
              width: 56,
              height: 56,
              child: _userMarker(p),
            ),
          ],
        ),
        RichAttributionWidget(
          alignment: AttributionAlignment.bottomLeft,
          attributions: [
            TextSourceAttribution('© OpenStreetMap contributors'),
          ],
        ),
      ],
    );
  }

  Widget _userMarker(Position p) {
    final moving = p.speed > 0.8 && p.heading >= 0;
    if (moving) {
      return Transform.rotate(
        angle: p.heading * math.pi / 180,
        child: const Icon(
          Icons.navigation_rounded,
          size: 44,
          color: AppColors.purple,
          shadows: [Shadow(color: Colors.white, blurRadius: 8)],
        ),
      );
    }
    return Container(
      margin: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: AppColors.purple,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 4),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
      ),
    );
  }

  // ── top overlays ───────────────────────────────────────────

  Widget _searchBar(ThemeData theme) {
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surface,
      elevation: 3,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: BorderSide(color: scheme.outline, width: 1.2),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: TextField(
              controller: _searchController,
              focusNode: _searchFocus,
              onChanged: _onSearchChanged,
              onSubmitted: (q) {
                if (q.trim().length >= 2) {
                  _searchPlaces(q, ++_searchRequestId);
                }
              },
              textInputAction: TextInputAction.search,
              style: theme.textTheme.bodyLarge,
              decoration: const InputDecoration(
                hintText: 'Search a destination',
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(vertical: 18),
              ),
            ),
          ),
          if (_isSearching)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
            )
          else if (_searchController.text.isNotEmpty)
            IconButton(
              tooltip: 'Clear search',
              icon: const Icon(Icons.close_rounded),
              onPressed: _clearSearch,
            ),
        ],
      ),
    );
  }

  Widget _resultsCard(ThemeData theme) {
    final showRecent = _searchFocus.hasFocus &&
        _searchController.text.trim().isEmpty &&
        _recent.isNotEmpty;
    final items = showRecent ? _recent : _searchResults;
    if (items.isEmpty) return const SizedBox.shrink();

    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: scheme.surface,
        elevation: 3,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: scheme.outline, width: 1.2),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 300),
          child: ListView.separated(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: items.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final place = items[i];
              return ListTile(
                leading: Icon(showRecent
                    ? Icons.history_rounded
                    : Icons.location_on_rounded),
                title: Text(place.name,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  '${place.address}\n'
                      '${_fmtDist(place.distanceFromUser.toDouble())} away',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => _selectDestination(place),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _instructionBanner(ThemeData theme) {
    final scheme = theme.colorScheme;
    final steps = _route!.steps;
    final hasNext = _stepIndex + 1 < steps.length;
    final off = _offRoute;

    final String text;
    if (off) {
      text = 'Off route, recalculating';
    } else if (steps.isEmpty) {
      text = 'Follow the route';
    } else if (hasNext) {
      text = steps[_stepIndex + 1].instruction.toString();
    } else {
      text = 'Arrive at ${_selectedPlace?.name ?? "your destination"}';
    }

    final bg = off ? scheme.error : scheme.primary;
    final fg = off ? scheme.onError : scheme.onPrimary;

    return Semantics(
      container: true,
      label: off
          ? 'Off route. Recalculating.'
          : 'Next: $text, in ${_speakDist(_distToNext)}',
      child: ExcludeSemantics(
        child: Material(
          color: bg,
          elevation: 4,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(
                  off ? Icons.warning_amber_rounded : _iconFor(text),
                  size: 48,
                  color: fg,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!off)
                        Text(
                          _fmtDist(_distToNext),
                          style: theme.textTheme.headlineMedium
                              ?.copyWith(color: fg),
                        ),
                      Text(
                        text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(color: fg),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── map controls ───────────────────────────────────────────

  Widget _mapControls(ThemeData theme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _MapButton(
          icon: Icons.record_voice_over_rounded,
          label: 'Speak status',
          onTap: _speakStatus,
        ),
        const SizedBox(height: 10),
        _MapButton(
          icon: _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
          label: _muted ? 'Turn voice on' : 'Mute voice',
          active: _muted,
          onTap: _toggleMute,
        ),
        const SizedBox(height: 10),
        _MapButton(
          icon: _followUser
              ? Icons.my_location_rounded
              : Icons.location_searching_rounded,
          label: 'Follow my location',
          active: _followUser,
          onTap: _recenter,
        ),
      ],
    );
  }

  // ── bottom panel ───────────────────────────────────────────

  Widget _panel(ThemeData theme) {
    final scheme = theme.colorScheme;
    final route = _route;
    final maxH = MediaQuery.sizeOf(context).height * 0.6;

    final Color statusColor = !_isTracking
        ? AppColors.warning
        : _offRoute
        ? AppColors.danger
        : AppColors.success;
    final acc = _position?.accuracy.round();
    final statusText = !_isTracking
        ? 'GPS paused'
        : _offRoute
        ? 'Off route'
        : 'GPS tracking${acc != null ? " · ±$acc m" : ""}';

    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.xl),
        ),
        border: Border(top: BorderSide(color: scheme.outline, width: 1.2)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 16,
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Status row
                Row(
                  children: [
                    Icon(Icons.circle, size: 12, color: statusColor),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(statusText, style: theme.textTheme.labelMedium),
                    ),
                    if (route != null)
                      TextButton.icon(
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          setState(() => _panelExpanded = !_panelExpanded);
                        },
                        icon: Icon(_panelExpanded
                            ? Icons.keyboard_arrow_down_rounded
                            : Icons.list_rounded),
                        label: Text(_panelExpanded ? 'Hide steps' : 'Steps'),
                      ),
                  ],
                ),
                const SizedBox(height: 4),

                // Destination
                Semantics(
                  header: true,
                  child: Text(
                    _selectedPlace?.name ?? 'Where would you like to go?',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                if (_selectedPlace != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      _selectedPlace!.address,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),

                // Stats
                if (route != null) ...[
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _Stat(
                          icon: Icons.route_rounded,
                          value: _fmtDist(_remaining),
                          label: 'Remaining',
                        ),
                      ),
                      Expanded(
                        child: _Stat(
                          icon: Icons.schedule_rounded,
                          value: _fmtDur(_timeLeft),
                          label: 'Time left',
                        ),
                      ),
                      Expanded(
                        child: _navigating
                            ? _Stat(
                          icon: Icons.near_me_rounded,
                          value: _fmtDist(_offRouteDist),
                          label: 'From route',
                        )
                            : _Stat(
                          icon: Icons.format_list_numbered_rounded,
                          value: '${route.steps.length}',
                          label: 'Steps',
                        ),
                      ),
                    ],
                  ),
                  if (_offRoute)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        'You appear to be away from the planned route.',
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: scheme.error,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  if (_panelExpanded) ...[
                    const Divider(height: 28),
                    Text('Turn-by-turn', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    for (final entry in route.steps.asMap().entries)
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 0),
                        selected: _navigating && entry.key == _stepIndex,
                        selectedTileColor:
                        scheme.primary.withValues(alpha: 0.14),
                        leading: CircleAvatar(
                          radius: 16,
                          child: Text('${entry.key + 1}'),
                        ),
                        title: Text(entry.value.instruction.toString()),
                        subtitle:
                        Text(_fmtDist(entry.value.distance.toDouble())),
                      ),
                  ],
                ],

                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _error!,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: scheme.error),
                      ),
                    ),
                  ),

                const SizedBox(height: 16),
                _actionButtons(scheme),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _actionButtons(ColorScheme scheme) {
    if (_navigating) {
      return FilledButton.icon(
        onPressed: _endNavigation,
        style: FilledButton.styleFrom(
          backgroundColor: scheme.error,
          foregroundColor: scheme.onError,
          minimumSize: const Size.fromHeight(60),
        ),
        icon: const Icon(Icons.stop_circle_rounded),
        label: const Text('End navigation'),
      );
    }

    final hasRoute = _route != null;
    return Row(
      children: [
        Expanded(
          child: hasRoute
              ? FilledButton.icon(
            onPressed: _startNavigation,
            icon: const Icon(Icons.navigation_rounded),
            label: const Text('Start navigation'),
          )
              : FilledButton.icon(
            onPressed: _selectedPlace == null || _isRouting
                ? null
                : _calculateRoute,
            icon: _isRouting
                ? SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: scheme.onPrimary,
              ),
            )
                : const Icon(Icons.directions_walk_rounded),
            label: Text(_isRouting ? 'Finding route…' : 'Get route'),
          ),
        ),
        const SizedBox(width: 10),
        IconButton.filledTonal(
          onPressed: _toggleTracking,
          tooltip: _isTracking ? 'Pause GPS tracking' : 'Resume GPS tracking',
          icon: Icon(
            _isTracking ? Icons.gps_fixed_rounded : Icons.gps_off_rounded,
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  SMALL WIDGETS
// ─────────────────────────────────────────────────────────────

class _MapButton extends StatelessWidget {
  const _MapButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: active ? scheme.primary : scheme.surface,
        elevation: 3,
        shape: CircleBorder(side: BorderSide(color: scheme.outline, width: 1.2)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 56,
            height: 56,
            child: Icon(
              icon,
              size: 28,
              color: active ? scheme.onPrimary : scheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.value, required this.label});

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: '$label: $value',
      excludeSemantics: true,
      child: Column(
        children: [
          Icon(icon, color: theme.colorScheme.primary, size: 28),
          const SizedBox(height: 4),
          Text(
            value,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          Text(label, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}