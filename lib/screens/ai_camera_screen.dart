import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;

import '../core/theme/app_colors.dart';

// ─────────────────────────────────────────────────────────────
//  CONFIG
// ─────────────────────────────────────────────────────────────

// Android emulator  -> http://10.0.2.2:8000/detect
// Windows / web     -> http://127.0.0.1:8000/detect
// Physical phone    -> http://<laptop-LAN-IP>:8000/detect
// Override with:  flutter run --dart-define=API_URL=http://192.168.1.5:8000/detect
const String _apiUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://127.0.0.1:8000/detect',
);

/// Higher resolution = better detection of small / far objects.
/// Drop to ResolutionPreset.high if your server is slow.
const ResolutionPreset _resolution = ResolutionPreset.veryHigh;

/// Per-class confidence floors. Objects must also be seen in 2 frames
/// (see _Tracker) before they are shown or spoken.
const double _minConfidence = 0.45;
const double _minPersonConfidence = 0.35;

// ─────────────────────────────────────────────────────────────
//  DETECTION MODELS + TRACKER (accuracy layer)
// ─────────────────────────────────────────────────────────────

/// The server answered, but with an error status.
class _ServerException implements Exception {
  _ServerException(this.status, this.detail);
  final int status;
  final String detail;

  @override
  String toString() => 'Server error $status: $detail';
}

class _Detection {
  const _Detection(this.label, this.confidence, this.box);
  final String label;
  final double confidence;
  final Rect box; // normalised 0..1
}

class _Track {
  _Track(this.label, this.box, this.confidence);

  final String label;
  Rect box;
  double confidence;
  int hits = 1;
  int misses = 0;
  bool matched = false;
  bool announced = false;

  /// Seen in at least 2 frames -> filters one-frame false positives.
  bool get confirmed => hits >= 2;
}

/// Matches detections across frames, smooths boxes and drops flicker.
class _Tracker {
  static const double _smoothing = 0.65; // higher = follows new box faster
  static const double _matchIou = 0.25;
  static const int _maxMisses = 2;

  final List<_Track> _tracks = [];

  List<_Track> get visible =>
      _tracks.where((t) => t.confirmed && t.misses <= 1).toList();

  void clear() => _tracks.clear();

  void update(List<_Detection> detections) {
    for (final d in detections) {
      _Track? best;
      var bestIou = _matchIou;
      for (final t in _tracks) {
        if (t.matched || t.label != d.label) continue;
        final v = _iou(t.box, d.box);
        if (v > bestIou) {
          bestIou = v;
          best = t;
        }
      }
      if (best != null) {
        best.box = Rect.lerp(best.box, d.box, _smoothing)!;
        best.confidence =
            best.confidence * (1 - _smoothing) + d.confidence * _smoothing;
        best.hits = math.min(best.hits + 1, 10);
        best.misses = 0;
        best.matched = true;
      } else {
        _tracks.add(_Track(d.label, d.box, d.confidence)..matched = true);
      }
    }
    for (final t in _tracks) {
      if (!t.matched) t.misses++;
      t.matched = false;
    }
    _tracks.removeWhere((t) => t.misses > _maxMisses);
  }
}

double _iou(Rect a, Rect b) {
  final i = a.intersect(b);
  if (i.width <= 0 || i.height <= 0) return 0;
  final inter = i.width * i.height;
  final union = a.width * a.height + b.width * b.height - inter;
  return union <= 0 ? 0 : inter / union;
}

double _area(Rect r) => r.width * r.height;

// ─────────────────────────────────────────────────────────────
//  TEXT HELPERS
// ─────────────────────────────────────────────────────────────

String _pretty(String s) {
  final t = s.replaceAll('_', ' ').trim();
  return t.isEmpty ? 'Object' : t[0].toUpperCase() + t.substring(1);
}

String _where(Rect b) {
  final cx = b.center.dx;
  if (cx < 0.35) return 'on your left';
  if (cx > 0.65) return 'on your right';
  return 'ahead';
}

/// Rough estimate from how much of the frame the object fills.
String _distance(Rect b) {
  final a = _area(b);
  if (a > 0.35) return 'very close';
  if (a > 0.12) return 'close';
  return 'far away';
}

String _plural(String label, int n) {
  if (n == 1) return label;
  if (label == 'person') return 'people';
  if (label.endsWith('s')) return label;
  return '${label}s';
}

Color _colorFor(String label) {
  if (label == 'person') return AppColors.cyan;
  const palette = [
    Color(0xFFFFE600),
    Color(0xFF7CFF6B),
    Color(0xFFFF9F43),
    Color(0xFFFF6BD6),
    Color(0xFFB4A5FF),
    Color(0xFF5CE1E6),
  ];
  return palette[label.hashCode.abs() % palette.length];
}

// ─────────────────────────────────────────────────────────────
//  SCREEN
// ─────────────────────────────────────────────────────────────

class AiCameraScreen extends StatefulWidget {
  const AiCameraScreen({super.key});

  @override
  State<AiCameraScreen> createState() => _AiCameraScreenState();
}

class _AiCameraScreenState extends State<AiCameraScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  final http.Client _http = http.Client();
  final FlutterTts _tts = FlutterTts();
  final _Tracker _tracker = _Tracker();
  final Map<String, DateTime> _lastSpoken = {};

  DateTime _lastSpeech = DateTime.fromMillisecondsSinceEpoch(0);
  Size _imageSize = Size.zero;
  String? _error;

  bool _opening = false;
  bool _running = false;
  bool _busy = false;
  bool _muted = false;
  bool _torch = false;

  int _latencyMs = 0;
  int _failures = 0;
  int _session = 0;

  // ── lifecycle ──────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    unawaited(_initTts());
    unawaited(_startCamera());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopLoop(notify: false);
    _http.close();
    _tts.stop();
    _controller?.dispose();
    SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      final c = _controller;
      _stopLoop();
      _tracker.clear();
      if (mounted) setState(() => _controller = null);
      c?.dispose();
    } else if (state == AppLifecycleState.resumed && _controller == null) {
      unawaited(_startCamera());
    }
  }

  // ── text to speech ─────────────────────────────────────────

  Future<void> _initTts() async {
    try {
      await _tts.setLanguage('en-US');
      await _tts.setSpeechRate(0.5);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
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

  // ── camera ─────────────────────────────────────────────────

  Future<void> _startCamera() async {
    if (_opening) return;
    _opening = true;
    if (mounted) setState(() => _error = null);

    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException('none', 'No camera was found on this device.');
      }
      final camera = cameras.firstWhere(
            (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      final controller = CameraController(
        camera,
        _resolution,
        enableAudio: false,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      await _configure(controller);

      setState(() {
        _controller = controller;
        _torch = false;
        _failures = 0;
      });
      _speak('Camera ready. Looking for objects.');
      _startLoop();
    } on CameraException catch (e) {
      if (mounted) setState(() => _error = _cameraMessage(e));
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not open the camera. $e');
    } finally {
      _opening = false;
    }
  }

  Future<void> _configure(CameraController c) async {
    Future<void> safe(Future<void> Function() f) async {
      try {
        await f();
      } catch (_) {/* not supported on this device */}
    }

    await safe(() => c.lockCaptureOrientation(DeviceOrientation.portraitUp));
    await safe(() => c.setFocusMode(FocusMode.auto));
    await safe(() => c.setExposureMode(ExposureMode.auto));
    await safe(() => c.setFlashMode(FlashMode.off));
  }

  String _cameraMessage(CameraException e) {
    switch (e.code) {
      case 'CameraAccessDenied':
      case 'CameraAccessDeniedWithoutPrompt':
      case 'CameraAccessRestricted':
        return 'Camera permission is turned off. Please allow camera access '
            'in your phone settings, then try again.';
      default:
        return e.description ?? 'Could not open the camera.';
    }
  }

  Future<void> _toggleTorch() async {
    final c = _controller;
    if (c == null) return;
    try {
      await c.setFlashMode(_torch ? FlashMode.off : FlashMode.torch);
      if (mounted) setState(() => _torch = !_torch);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Flashlight is not available.')),
      );
    }
  }

  // ── detection loop ─────────────────────────────────────────

  bool _alive(int session) => mounted && _running && session == _session;

  void _startLoop() {
    if (_running) return;
    setState(() => _running = true);
    unawaited(_loop(++_session));
  }

  void _stopLoop({bool notify = true}) {
    _session++;
    _running = false;
    if (notify && mounted) setState(() {});
  }

  Future<void> _loop(int session) async {
    while (_alive(session)) {
      await _detectOnce(session);
      final wait = _failures > 0
          ? Duration(milliseconds: math.min(4000, 800 * _failures))
          : const Duration(milliseconds: 100);
      await Future<void>.delayed(wait);
    }
  }

  Future<void> _detectOnce(int session) async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        controller.value.isTakingPicture) {
      return;
    }

    final watch = Stopwatch()..start();
    if (mounted) setState(() => _busy = true);

    try {
      final photo = await controller.takePicture();
      final bytes = await photo.readAsBytes();
      _deleteQuietly(photo.path);
      if (!_alive(session)) return;

      Size localSize;
      try {
        localSize = await _readSize(bytes);
      } catch (_) {
        localSize = Size.zero; // the server also reports the size
      }
      final data = await _upload(bytes, photo.name);
      if (!_alive(session)) return;

      // The server reports the exact size its boxes refer to (after EXIF
      // rotation), so prefer it over the locally read size.
      final w = (data['image_width'] as num?)?.toDouble() ?? 0;
      final h = (data['image_height'] as num?)?.toDouble() ?? 0;
      final size = (w > 0 && h > 0) ? Size(w, h) : localSize;

      _tracker.update(_dedupe(_parse(data, size)));
      _failures = 0;

      setState(() {
        _imageSize = size;
        _latencyMs = watch.elapsedMilliseconds;
        _error = null;
      });
      _announce();
    } catch (e) {
      debugPrint('Detection request failed: $e');
      if (!_alive(session)) return;
      _failures++;
      if (_failures >= 2) {
        final host = Uri.parse(_apiUrl).authority;
        final String message;
        if (e is _ServerException) {
          message = 'The detection server ($host) returned an error '
              '(${e.status}). ${e.detail}';
        } else {
          final hint = kIsWeb && host.startsWith('10.0.2.2')
              ? ' On Chrome, run with API_URL=http://127.0.0.1:8000/detect.'
              : '';
          message = 'Can’t reach the detection server ($host). '
              'Retrying…$hint';
        }
        setState(() => _error = message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _deleteQuietly(String path) {
    if (kIsWeb) return;
    unawaited(File(path).delete().then<void>((_) {}, onError: (_) {}));
  }

  /// Reads width/height from the JPEG header without decoding pixels.
  Future<Size> _readSize(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      final size = Size(
        descriptor.width.toDouble(),
        descriptor.height.toDouble(),
      );
      descriptor.dispose();
      return size;
    } finally {
      buffer.dispose();
    }
  }

  Future<Map<String, dynamic>> _upload(Uint8List bytes, String name) async {
    final base = Uri.parse(_apiUrl);
    // Optional hints. FastAPI ignores them unless your endpoint declares them.
    final uri = base.replace(queryParameters: {
      ...base.queryParameters,
      'conf': '0.35',
      'imgsz': '960',
    });

    final request = http.MultipartRequest('POST', uri)
      ..files.add(http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: name.isEmpty ? 'frame.jpg' : name,
      ));

    final response =
    await _http.send(request).timeout(const Duration(seconds: 20));
    final body = await response.stream.bytesToString();
    if (response.statusCode != 200) {
      throw _ServerException(
        response.statusCode,
        body.length > 150 ? body.substring(0, 150) : body,
      );
    }
    return jsonDecode(body) as Map<String, dynamic>;
  }

  List<_Detection> _parse(Map<String, dynamic> data, Size size) {
    final raw = data['detections'];
    if (raw is! List || size.isEmpty) return const [];

    final out = <_Detection>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final box = item['box'];
      if (box is! List || box.length != 4 || box.any((e) => e is! num)) {
        continue;
      }
      final label = (item['label'] ?? 'object').toString().toLowerCase();
      final conf = (item['confidence'] as num?)?.toDouble() ?? 0;
      final floor = label == 'person' ? _minPersonConfidence : _minConfidence;
      if (conf < floor) continue;

      double n(num v, double max) => (v.toDouble() / max).clamp(0.0, 1.0);
      final rect = Rect.fromLTRB(
        n(box[0] as num, size.width),
        n(box[1] as num, size.height),
        n(box[2] as num, size.width),
        n(box[3] as num, size.height),
      );
      if (rect.width < 0.01 || rect.height < 0.01) continue;
      out.add(_Detection(label, conf, rect));
    }
    return out;
  }

  /// Class-wise non-max suppression to remove duplicate boxes.
  List<_Detection> _dedupe(List<_Detection> input) {
    final sorted = [...input]
      ..sort((a, b) => b.confidence.compareTo(a.confidence));
    final kept = <_Detection>[];
    for (final d in sorted) {
      if (kept.any((k) => k.label == d.label && _iou(k.box, d.box) > 0.55)) {
        continue;
      }
      kept.add(d);
    }
    return kept;
  }

  // ── spoken + haptic feedback ───────────────────────────────

  void _announce() {
    final visible = _tracker.visible;
    if (visible.isEmpty) return;
    final now = DateTime.now();

    // 1) Hazard: a large object directly ahead.
    for (final t in visible) {
      if (_area(t.box) > 0.35 && _where(t.box) == 'ahead') {
        final key = '!${t.label}';
        final last = _lastSpoken[key];
        if (last == null || now.difference(last) > const Duration(seconds: 6)) {
          _lastSpoken[key] = now;
          _lastSpeech = now;
          t.announced = true;
          HapticFeedback.heavyImpact();
          _speak('Caution. ${_pretty(t.label)} very close ahead.',
              interrupt: true);
          return;
        }
      }
    }

    // 2) New objects, largest first, one at a time.
    if (now.difference(_lastSpeech) < const Duration(milliseconds: 1800)) {
      return;
    }
    final fresh = visible.where((t) => !t.announced).toList()
      ..sort((a, b) => _area(b.box).compareTo(_area(a.box)));

    for (final t in fresh) {
      t.announced = true;
      final last = _lastSpoken[t.label];
      if (last != null && now.difference(last) < const Duration(seconds: 8)) {
        continue;
      }
      _lastSpoken[t.label] = now;
      _lastSpeech = now;
      HapticFeedback.lightImpact();
      _speak('${_pretty(t.label)} ${_where(t.box)}, ${_distance(t.box)}.');
      break;
    }
  }

  void _describeScene() {
    final visible = _tracker.visible;
    if (visible.isEmpty) {
      _speak("I can't see any objects right now.",
          interrupt: true, force: true);
      return;
    }
    final parts = _counts(visible)
        .entries
        .map((e) => '${e.value} ${_plural(e.key, e.value)}')
        .join(', ');
    final n = _nearest(visible);
    _speak(
      'I can see $parts. Nearest is ${n.label} ${_where(n.box)}, '
          '${_distance(n.box)}.',
      interrupt: true,
      force: true,
    );
  }

  Map<String, int> _counts(List<_Track> tracks) {
    final map = <String, int>{};
    for (final t in tracks) {
      map[t.label] = (map[t.label] ?? 0) + 1;
    }
    final entries = map.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return {for (final e in entries) e.key: e.value};
  }

  _Track _nearest(List<_Track> tracks) =>
      tracks.reduce((a, b) => _area(a.box) >= _area(b.box) ? a : b);

  void _toggleRunning() {
    if (_running) {
      _stopLoop();
      _speak('Detection paused.', interrupt: true);
    } else {
      _startLoop();
      _speak('Detection resumed.', interrupt: true);
    }
  }

  void _toggleMute() {
    setState(() => _muted = !_muted);
    if (_muted) {
      _tts.stop();
    } else {
      _speak('Voice on.');
    }
  }

  // ── UI ─────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    final ready = c != null && c.value.isInitialized;
    final visible = ready ? _tracker.visible : const <_Track>[];

    final overlay = [
      for (final t in visible)
        _OverlayBox(
          label: _pretty(t.label),
          confidence: t.confidence,
          rect: t.box,
          color: _colorFor(t.label),
          stale: t.misses > 0,
        ),
    ];

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (ready) ...[
              ExcludeSemantics(child: _previewLayer(c)),
              ExcludeSemantics(
                child: CustomPaint(
                  painter: _BoxPainter(boxes: overlay, imageSize: _imageSize),
                ),
              ),
            ] else
              _placeholder(),
            _topBar(),
            if (ready) _bottomPanel(visible),
          ],
        ),
      ),
    );
  }

  /// Camera preview scaled to fill the whole screen (no black bars).
  Widget _previewLayer(CameraController c) {
    final size = MediaQuery.sizeOf(context);
    var scale = size.aspectRatio * c.value.aspectRatio;
    if (scale < 1) scale = 1 / scale;
    return ClipRect(
      child: Transform.scale(
        scale: scale,
        child: Center(child: CameraPreview(c)),
      ),
    );
  }

  Widget _placeholder() {
    final hasError = _error != null;
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasError) ...[
                const Icon(Icons.videocam_off_rounded,
                    size: 72, color: Colors.white70),
                const SizedBox(height: 20),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _startCamera,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Try again'),
                ),
              ] else ...[
                const CircularProgressIndicator(color: Colors.white),
                const SizedBox(height: 20),
                const Text(
                  'Starting camera…',
                  style: TextStyle(color: Colors.white, fontSize: 18),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar() {
    final (String text, Color color) = !_running
        ? ('PAUSED', Colors.grey)
        : _error != null
        ? ('RECONNECTING', AppColors.warning)
        : ('LIVE', AppColors.success);

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.black.withValues(alpha: 0.75),
              Colors.transparent,
            ],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 28),
            child: Row(
              children: [
                _RoundButton(
                  icon: Icons.arrow_back_rounded,
                  label: 'Go back',
                  onTap: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: const Text(
                      'Live detection',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                Semantics(
                  label: '$text. ${_latencyMs > 0 ? "$_latencyMs milliseconds" : ""}',
                  child: ExcludeSemantics(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: color, width: 1.5),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Opacity(
                            opacity: _busy ? 0.4 : 1,
                            child: Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _running && _latencyMs > 0
                                ? '$text · $_latencyMs ms'
                                : text,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _RoundButton(
                  icon: _torch
                      ? Icons.flashlight_on_rounded
                      : Icons.flashlight_off_rounded,
                  label: _torch ? 'Turn flashlight off' : 'Turn flashlight on',
                  active: _torch,
                  onTap: _toggleTorch,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _bottomPanel(List<_Track> visible) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              Colors.black.withValues(alpha: 0.88),
            ],
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 48, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null) ...[
                  _errorBanner(_error!),
                  const SizedBox(height: 10),
                ],
                _summaryCard(visible),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _ControlButton(
                        icon: _running
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        label: _running ? 'Pause' : 'Resume',
                        onTap: _toggleRunning,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _ControlButton(
                        icon: Icons.record_voice_over_rounded,
                        label: 'Describe',
                        highlight: true,
                        onTap: _describeScene,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _ControlButton(
                        icon: _muted
                            ? Icons.volume_off_rounded
                            : Icons.volume_up_rounded,
                        label: _muted ? 'Unmute' : 'Mute',
                        onTap: _toggleMute,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _errorBanner(String text) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.warning, width: 1.5),
        ),
        child: Row(
          children: [
            const Icon(Icons.wifi_off_rounded, color: AppColors.warning),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(color: Colors.white, fontSize: 15),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryCard(List<_Track> visible) {
    final nearest = visible.isEmpty ? null : _nearest(visible);
    final String title;
    final String subtitle;
    final Color color;
    final IconData icon;

    if (!_running) {
      title = 'Detection paused';
      subtitle = 'Tap Resume to keep scanning.';
      color = Colors.white70;
      icon = Icons.pause_circle_rounded;
    } else if (nearest == null) {
      title = 'Scanning…';
      subtitle = 'Move the phone slowly to look around.';
      color = Colors.white70;
      icon = Icons.radar_rounded;
    } else {
      final dist = _distance(nearest.box);
      title = '${_pretty(nearest.label)} ${_where(nearest.box)}';
      subtitle = '${dist[0].toUpperCase()}${dist.substring(1)} · '
          '${visible.length} ${visible.length == 1 ? "object" : "objects"} in view';
      color = _colorFor(nearest.label);
      icon = nearest.label == 'person'
          ? Icons.person_rounded
          : Icons.category_rounded;
    }

    final counts = _counts(visible);

    return Semantics(
      container: true,
      label: '$title. $subtitle',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                      border: Border.all(color: color, width: 2),
                    ),
                    child: Icon(icon, color: color, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (counts.length > 1 || (counts.isNotEmpty && visible.length > 1)) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final e in counts.entries.take(6))
                      _CountChip(
                        text: e.value > 1
                            ? '${_pretty(e.key)} ×${e.value}'
                            : _pretty(e.key),
                        color: _colorFor(e.key),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  SMALL WIDGETS
// ─────────────────────────────────────────────────────────────

class _RoundButton extends StatelessWidget {
  const _RoundButton({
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
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: active
            ? AppColors.hcAccent
            : Colors.black.withValues(alpha: 0.55),
        shape: CircleBorder(
          side: BorderSide(
            color: active ? AppColors.hcAccent : Colors.white38,
            width: 1.5,
          ),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: SizedBox(
            width: 56,
            height: 56,
            child: Icon(
              icon,
              size: 28,
              color: active ? Colors.black : Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlight = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: highlight
            ? AppColors.purple
            : Colors.white.withValues(alpha: 0.14),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: highlight ? AppColors.purpleLight : Colors.white30,
            width: 1.5,
          ),
        ),
        child: InkWell(
          onTap: () {
            HapticFeedback.mediumImpact();
            onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 76),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 30, color: Colors.white),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color, width: 1.2),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  BOX OVERLAY PAINTER
// ─────────────────────────────────────────────────────────────

class _OverlayBox {
  const _OverlayBox({
    required this.label,
    required this.confidence,
    required this.rect,
    required this.color,
    required this.stale,
  });

  final String label;
  final double confidence;
  final Rect rect; // normalised 0..1
  final Color color;
  final bool stale;
}

/// Draws boxes on top of the full-screen preview.
/// Uses the same "cover" mapping as the preview so boxes line up.
class _BoxPainter extends CustomPainter {
  _BoxPainter({required this.boxes, required this.imageSize});

  final List<_OverlayBox> boxes;
  final Size imageSize;

  @override
  void paint(Canvas canvas, Size size) {
    if (imageSize.isEmpty || boxes.isEmpty) return;

    final imageAspect = imageSize.width / imageSize.height;
    final screenAspect = size.width / size.height;
    final double dw;
    final double dh;
    if (screenAspect > imageAspect) {
      dw = size.width;
      dh = dw / imageAspect;
    } else {
      dh = size.height;
      dw = dh * imageAspect;
    }
    final ox = (size.width - dw) / 2;
    final oy = (size.height - dh) / 2;

    for (final b in boxes) {
      final r = Rect.fromLTRB(
        ox + b.rect.left * dw,
        oy + b.rect.top * dh,
        ox + b.rect.right * dw,
        oy + b.rect.bottom * dh,
      );
      final color = b.stale ? b.color.withValues(alpha: 0.55) : b.color;
      final rrect = RRect.fromRectAndRadius(r, const Radius.circular(10));

      canvas.drawRRect(
        rrect,
        Paint()..color = color.withValues(alpha: 0.10),
      );
      canvas.drawRRect(
        rrect,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5,
      );

      final tp = TextPainter(
        text: TextSpan(
          text: '${b.label} ${(b.confidence * 100).round()}%',
          style: const TextStyle(
            color: Colors.black,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        maxLines: 1,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: math.max(40.0, size.width - 16));

      final w = tp.width + 16;
      final h = tp.height + 8;
      final left = r.left.clamp(0.0, math.max(0.0, size.width - w)).toDouble();
      var top = r.top - h;
      if (top < 0) top = r.top + 4;

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top, w, h),
          const Radius.circular(8),
        ),
        Paint()..color = color,
      );
      tp.paint(canvas, Offset(left + 8, top + 4));
    }
  }

  @override
  bool shouldRepaint(covariant _BoxPainter oldDelegate) => true;
}