import 'package:flutter/material.dart';
import '../../core/services/voice_assistant_service.dart';

/// Connect callbacks to the real SafePath features in your app.
/// Ollama can only trigger actions that you explicitly connect here.
class VoiceTestScreen extends StatefulWidget {
  const VoiceTestScreen({
    super.key,
    required this.onOpenCamera,
    this.onStopCamera,
    this.onOpenNavigation,
    this.onGoBack,
    this.onDescribeObject,
    this.onReadText,
  });

  final Future<void> Function() onOpenCamera;
  final Future<void> Function()? onStopCamera;
  final Future<void> Function()? onOpenNavigation;
  final Future<void> Function()? onGoBack;
  final Future<void> Function()? onDescribeObject;
  final Future<void> Function()? onReadText;

  @override
  State<VoiceTestScreen> createState() => _VoiceTestScreenState();
}

class _VoiceTestScreenState extends State<VoiceTestScreen> {
  late final VoiceAssistantService _voice;
  String _recognizedText = 'Tap the microphone and speak naturally.';
  bool _isReady = false;
  bool _isListening = false;
  bool _isThinking = false;
  String? _lastSpokenResponse;

  @override
  void initState() {
    super.initState();
    _voice = VoiceAssistantService(
      // Android emulator. For a physical phone, use your PC's LAN IP.
      ollamaBaseUrl: 'http://localhost:11434',
      model: 'qwen2.5:3b',
    );
    _initializeVoice();
  }

  Future<void> _initializeVoice() async {
    final ready = await _voice.initialize();
    if (!mounted) return;
    setState(() => _isReady = ready);
    if (ready) await _voice.speak('SafePath AI voice assistant is ready.');
  }

  Future<void> _startListening() async {
    if (!_isReady) {
      await _initializeVoice();
      if (!_isReady) return;
    }
    if (_isThinking) return;

    setState(() {
      _isListening = true;
      _recognizedText = 'Listening...';
    });

    await _voice.startListening(onResult: (text) async {
      if (!mounted) return;
      await _voice.stopListening();
      if (!mounted) return;
      setState(() {
        _isListening = false;
        _isThinking = true;
        _recognizedText = text;
      });
      await _processCommand(text);
    });

    if (mounted && !_voice.isListening && !_isThinking) {
      setState(() => _isListening = false);
    }
  }

  Future<void> _processCommand(String text) async {
    try {
      final result = await _voice.understandCommand(text);
      if (!mounted) return;

      final action = result['action'] as String;
      final response = result['response'] as String;
      setState(() => _recognizedText = 'You said: $text\nAction: $action');

      if (action == 'STOP_SPEAKING') {
        await _voice.stopSpeaking();
        return;
      }
      if (action == 'REPEAT_LAST') {
        await _voice.speak(
          _lastSpokenResponse ?? 'There is nothing to repeat yet.',
        );
        return;
      }

      await _voice.speak(response);
      _lastSpokenResponse = response;

      switch (action) {
        case 'OPEN_CAMERA':
          await widget.onOpenCamera();
          break;
        case 'STOP_CAMERA':
          await _runOptional(
            widget.onStopCamera, 'Camera stop is not connected yet.',
          );
          break;
        case 'OPEN_NAVIGATION':
          await _runOptional(
            widget.onOpenNavigation, 'Navigation is not connected yet.',
          );
          break;
        case 'GO_BACK':
          await _runOptional(
            widget.onGoBack, 'Back navigation is not connected yet.',
          );
          break;
        case 'DESCRIBE_OBJECT':
          await _runOptional(
            widget.onDescribeObject, 'Object description is not connected yet.',
          );
          break;
        case 'READ_TEXT':
          await _runOptional(
            widget.onReadText, 'Text reading is not connected yet.',
          );
          break;
        case 'HELP':
          const help = 'You can ask me to open or stop the camera, open navigation, '
              'go back, describe an object, read text, repeat, or stop speaking.';
          _lastSpokenResponse = help;
          await _voice.speak(help);
          break;
        case 'UNKNOWN':
          _lastSpokenResponse = response;
          break;
      }
    } catch (error) {
      final message = 'Could not reach local Ollama. Check that it is running '
          'and the configured address is correct. Error: $error';
      if (mounted) setState(() => _recognizedText = message);
      await _voice.speak('I could not connect to the local AI service.');
    } finally {
      if (mounted) setState(() => _isThinking = false);
    }
  }

  Future<void> _runOptional(
      Future<void> Function()? callback,
      String unavailableMessage,
      ) async {
    if (callback == null) {
      _lastSpokenResponse = unavailableMessage;
      await _voice.speak(unavailableMessage);
      return;
    }
    await callback();
  }

  @override
  void dispose() {
    _voice.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('SafePath AI Voice Assistant')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                _isListening ? Icons.mic : Icons.mic_none,
                size: 84,
                color: _isListening ? Colors.red : Colors.deepPurple,
              ),
              const SizedBox(height: 20),
              Text(
                !_isReady
                    ? 'Initializing voice...'
                    : _isThinking
                    ? 'Understanding with local Ollama...'
                    : _isListening
                    ? 'Listening...'
                    : 'Voice Assistant Ready',
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  _recognizedText,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16),
                ),
              ),
              const SizedBox(height: 28),
              ElevatedButton.icon(
                onPressed: !_isReady || _isThinking
                    ? null
                    : (_isListening ? _voice.stopListening : _startListening),
                icon: Icon(_isListening ? Icons.stop : Icons.mic),
                label: Text(_isListening ? 'Stop Listening' : 'Speak to SafePath'),
              ),
              if (_isThinking) ...[
                const SizedBox(height: 16),
                const CircularProgressIndicator(),
              ],
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: () => _voice.speak(
                  'SafePath AI is using the local Qwen model through Ollama.',
                ),
                icon: const Icon(Icons.volume_up),
                label: const Text('Test Speaker'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
