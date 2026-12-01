import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:speech_to_text/speech_to_text.dart';

/// Every action the assistant can return. Use these instead of raw strings.
abstract final class VoiceActions {
  static const openCamera = 'OPEN_CAMERA';
  static const stopCamera = 'STOP_CAMERA';
  static const openNavigation = 'OPEN_NAVIGATION';
  static const goBack = 'GO_BACK';
  static const describeObject = 'DESCRIBE_OBJECT';
  static const readText = 'READ_TEXT';
  static const repeatLast = 'REPEAT_LAST';
  static const stopSpeaking = 'STOP_SPEAKING';
  static const help = 'HELP';
  static const unknown = 'UNKNOWN';

  static const Set<String> all = {
    openCamera,
    stopCamera,
    openNavigation,
    goBack,
    describeObject,
    readText,
    repeatLast,
    stopSpeaking,
    help,
    unknown,
  };
}

/// Voice input (speech to text), voice output (text to speech) and
/// command understanding.
///
/// Commands are matched on-device first (instant, works offline). Only
/// sentences that don't match are sent to the local Ollama model.
///
/// Ollama endpoints:
/// Android emulator: http://10.0.2.2:11434
/// Physical phone:   http://YOUR_PC_LAN_IP:11434
/// Windows desktop:  http://127.0.0.1:11434
class VoiceAssistantService {
  VoiceAssistantService({
    http.Client? httpClient,
    this.ollamaBaseUrl = 'http://10.0.2.2:11434',
    this.model = 'qwen2.5:3b',
    this.localeId = 'en_US',
    this.ttsLanguage = 'en-US',
  })  : _http = httpClient ?? http.Client(),
        _ownsClient = httpClient == null;

  final String ollamaBaseUrl;
  final String model;
  final String localeId;
  final String ttsLanguage;

  final SpeechToText _speech = SpeechToText();
  final FlutterTts _tts = FlutterTts();
  final http.Client _http;
  final bool _ownsClient;

  bool _speechReady = false;
  bool _ttsReady = false;
  String? _lastSpoken;
  VoidCallback? _onSessionEnd;

  bool get isListening => _speech.isListening;

  /// The last thing the assistant said (used by "repeat that").
  String? get lastSpoken => _lastSpoken;

  static const String helpMessage =
      'You can say: open camera, stop camera, start navigation, describe '
      'what you see, read text, repeat that, or go back.';

  // ── setup ──────────────────────────────────────────────────

  Future<bool> initialize() async {
    await _ensureTts();
    if (_speechReady) return true;

    try {
      _speechReady = await _speech.initialize(
        onError: (error) {
          debugPrint('Speech error: $error');
          _endSession();
        },
        onStatus: (status) {
          debugPrint('Speech status: $status');
          if (status == 'done' || status == 'notListening') _endSession();
        },
      );
      return _speechReady;
    } catch (error) {
      debugPrint('Voice initialization failed: $error');
      return false;
    }
  }

  Future<void> _ensureTts() async {
    if (_ttsReady) return;
    try {
      // Makes `await speak()` finish when speech ends, so the microphone
      // never listens to the assistant's own voice.
      await _tts.awaitSpeakCompletion(true);
      await _tts.setLanguage(ttsLanguage);
      await _tts.setSpeechRate(0.45);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      _ttsReady = true;
    } catch (error) {
      debugPrint('Text-to-speech setup failed: $error');
    }
  }

  void _endSession() {
    final callback = _onSessionEnd;
    _onSessionEnd = null;
    callback?.call();
  }

  // ── listening ──────────────────────────────────────────────

  /// Starts listening. [onResult] gets the final sentence, [onPartial] the
  /// live text while the user is still talking, and [onFinished] is called
  /// when listening stops (even if nothing was heard).
  /// Returns false if the microphone could not be started.
  Future<bool> startListening({
    required ValueChanged<String> onResult,
    ValueChanged<String>? onPartial,
    VoidCallback? onFinished,
  }) async {
    if (!_speechReady && !await initialize()) return false;
    if (_speech.isListening) return true;

    await _tts.stop();
    _onSessionEnd = onFinished;

    await _speech.listen(
      localeId: localeId,
      listenFor: const Duration(seconds: 30),
      pauseFor: const Duration(seconds: 3),
      // ignore: deprecated_member_use
      partialResults: onPartial != null,
      onResult: (result) {
        final words = result.recognizedWords.trim();
        if (result.finalResult) {
          if (words.isNotEmpty) onResult(words);
        } else if (words.isNotEmpty) {
          onPartial?.call(words);
        }
      },
    );
    return true;
  }

  Future<void> stopListening() async {
    if (_speech.isListening) await _speech.stop();
  }

  // ── understanding commands ─────────────────────────────────

  /// Turns a spoken sentence into `{action, response}`.
  /// The map may also contain `source` ('rules', 'ollama', 'fallback') and
  /// `error`. Never throws.
  Future<Map<String, dynamic>> understandCommand(String userText) async {
    final text = userText.trim();
    if (text.isEmpty) {
      return _result(
        VoiceActions.unknown,
        "I didn't catch that. Please try again.",
        source: 'rules',
      );
    }

    final local = _matchLocally(text);
    if (local != null) return local;

    try {
      return await _askOllama(text);
    } catch (error) {
      debugPrint('Ollama failed: $error');
      return _result(
        VoiceActions.unknown,
        "Sorry, I couldn't understand that. $helpMessage",
        source: 'fallback',
        error: error.toString(),
      );
    }
  }

  Map<String, dynamic> _result(
      String action,
      String response, {
        required String source,
        String? error,
      }) =>
      {
        'action': action,
        'response': response,
        'source': source,
        if (error != null) 'error': error,
      };

  // On-device matching. Order matters: first match wins.
  static final List<(String, RegExp)> _rules = [
    (
    VoiceActions.stopCamera,
    RegExp(r'\b(stop|pause|close|end|disable|turn off)\b.*\b(camera|detection|scanning)\b'
    r'|\b(camera|detection)\b.*\b(off|stop)\b'),
    ),
    (
    VoiceActions.stopSpeaking,
    RegExp(r'^(stop|stop it|enough|quiet|silence)$'
    r'|\b(stop talking|stop speaking|be quiet|shut up|stop reading)\b'),
    ),
    (
    VoiceActions.repeatLast,
    RegExp(r'\b(repeat|say that again|say again|what did you say|once more)\b'),
    ),
    (
    VoiceActions.help,
    RegExp(r'\b(help|what can you do|commands|options|how do i use)\b'),
    ),
    (
    VoiceActions.describeObject,
    RegExp(r'\b(describe|what do you see|what can you see|identify|in front of me)\b'
    r'|\bwhat(s| is) (this|in front|around|ahead)\b'),
    ),
    (
    VoiceActions.readText,
    RegExp(r'\bread\b'),
    ),
    (
    VoiceActions.goBack,
    RegExp(r'^(go )?back$|\b(go back|return|previous screen|exit)\b'),
    ),
    (
    VoiceActions.openNavigation,
    RegExp(r'\b(navigat\w*|directions?|route|map|take me|guide me|walk me)\b'),
    ),
    (
    VoiceActions.openCamera,
    RegExp(r'\b(camera|look around|visual assistance|detect\w*|scan\w*)\b'),
    ),
  ];

  static const Map<String, String> _defaultResponse = {
    VoiceActions.openCamera: 'Opening the camera.',
    VoiceActions.stopCamera: 'Stopping the camera.',
    VoiceActions.openNavigation: 'Opening navigation.',
    VoiceActions.goBack: 'Going back.',
    VoiceActions.describeObject: 'Let me look.',
    VoiceActions.readText: 'Let me try to read that.',
    VoiceActions.repeatLast: 'Repeating.',
    VoiceActions.stopSpeaking: '',
    VoiceActions.help: helpMessage,
    VoiceActions.unknown: "Sorry, I didn't understand that.",
  };

  Map<String, dynamic>? _matchLocally(String text) {
    // Lowercase, remove punctuation/apostrophes, collapse spaces.
    final clean = text
        .toLowerCase()
        .replaceAll(RegExp(r"[^a-z0-9\s]"), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    for (final (action, pattern) in _rules) {
      if (pattern.hasMatch(clean)) {
        return _result(action, _defaultResponse[action] ?? '', source: 'rules');
      }
    }
    return null;
  }

  // ── Ollama (for sentences the rules don't recognise) ───────

  Future<Map<String, dynamic>> _askOllama(String userText) async {
    const systemPrompt = '''
You are the intent parser for SafePath AI, a voice-controlled assistance app.
Convert the user's spoken request into exactly one action from this list:
OPEN_CAMERA, STOP_CAMERA, OPEN_NAVIGATION, GO_BACK, DESCRIBE_OBJECT,
READ_TEXT, REPEAT_LAST, STOP_SPEAKING, HELP, UNKNOWN.

Return ONLY valid JSON with this exact shape:
{"action":"ACTION_NAME","response":"A short sentence to speak to the user"}

Rules:
- "open/start/turn on/launch the camera", "look around", and "visual assistance"
  mean OPEN_CAMERA.
- "stop/pause camera/detection" means STOP_CAMERA.
- "open navigation", "start navigation", "take me somewhere", or "directions"
  mean OPEN_NAVIGATION.
- "go back", "back", or "return to previous screen" mean GO_BACK.
- "what is in front of me", "describe what you see", or "identify this"
  mean DESCRIBE_OBJECT.
- "read this", "read the sign", or "read text" mean READ_TEXT.
- "repeat that" means REPEAT_LAST.
- "stop talking", "be quiet", or "stop speaking" mean STOP_SPEAKING.
- Requests for help or available commands mean HELP.
- Do not invent capabilities. If the request does not map to an action, use UNKNOWN.
- Never return executable code, URLs, shell commands, or arbitrary function names.
- The response must be brief and friendly.
''';

    final response = await _http
        .post(
      Uri.parse('$ollamaBaseUrl/api/chat'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'model': model,
        'stream': false,
        'format': 'json',
        'keep_alive': '10m', // keep the model loaded for faster replies
        'messages': [
          {'role': 'system', 'content': systemPrompt},
          {'role': 'user', 'content': userText},
        ],
        'options': {'temperature': 0, 'num_predict': 80},
      }),
    )
        .timeout(const Duration(seconds: 25));

    if (response.statusCode != 200) {
      throw Exception('Ollama ${response.statusCode}');
    }

    final envelope =
    jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final content = (envelope['message'] as Map?)?['content']?.toString();
    if (content == null || content.trim().isEmpty) {
      throw Exception('Ollama returned an empty response.');
    }

    final decoded = _extractJson(content);
    final action = decoded['action']?.toString().trim().toUpperCase() ?? '';
    final safeAction =
    VoiceActions.all.contains(action) ? action : VoiceActions.unknown;

    var spoken = decoded['response']?.toString().trim() ?? '';
    if (spoken.isEmpty || spoken.length > 200) {
      spoken = _defaultResponse[safeAction] ?? '';
    }
    if (safeAction == VoiceActions.stopSpeaking) spoken = '';

    return _result(safeAction, spoken, source: 'ollama');
  }

  /// Parses the model's reply, even if it added text around the JSON.
  Map<String, dynamic> _extractJson(String content) {
    try {
      final direct = jsonDecode(content);
      if (direct is Map<String, dynamic>) return direct;
    } catch (_) {}

    final match = RegExp(r'\{[\s\S]*\}').firstMatch(content);
    if (match != null) {
      final inner = jsonDecode(match.group(0)!);
      if (inner is Map<String, dynamic>) return inner;
    }
    throw const FormatException('Model reply was not valid JSON.');
  }

  /// True if the Ollama server answers.
  Future<bool> isOllamaReachable() async {
    try {
      final r = await _http
          .get(Uri.parse('$ollamaBaseUrl/api/tags'))
          .timeout(const Duration(seconds: 3));
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Loads the model into memory so the first real command is fast.
  /// Call once when the voice screen opens (optional).
  Future<void> warmUp() async {
    try {
      await _http
          .post(
        Uri.parse('$ollamaBaseUrl/api/generate'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'model': model, 'keep_alive': '10m'}),
      )
          .timeout(const Duration(seconds: 60));
    } catch (_) {}
  }

  // ── speaking ───────────────────────────────────────────────

  /// Speaks [message]. The future completes when speech finishes.
  Future<void> speak(String message, {bool remember = true}) async {
    final text = message.trim();
    if (text.isEmpty) return;
    if (remember) _lastSpoken = text;

    try {
      await _ensureTts();
      await _tts.stop();
      await _tts.speak(text).timeout(
        const Duration(seconds: 60),
        onTimeout: () => null,
      );
    } catch (error) {
      debugPrint('Speak failed: $error');
    }
  }

  /// Says the last message again.
  Future<void> repeatLast() async {
    final text = _lastSpoken;
    if (text == null) {
      await speak('I have nothing to repeat yet.', remember: false);
    } else {
      await speak(text);
    }
  }

  Future<void> stopSpeaking() => _tts.stop();

  // ── settings (for a future Settings screen) ────────────────

  /// 0.0 (slow) to 1.0 (fast). 0.45 is a comfortable default.
  Future<void> setSpeechRate(double rate) =>
      _tts.setSpeechRate(rate.clamp(0.2, 1.0).toDouble());

  Future<void> setVolume(double volume) =>
      _tts.setVolume(volume.clamp(0.0, 1.0).toDouble());

  Future<void> dispose() async {
    await stopListening();
    await stopSpeaking();
    if (_ownsClient) _http.close();
  }
}