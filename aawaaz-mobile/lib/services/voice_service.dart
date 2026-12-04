import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Thin wrapper over text-to-speech (prompts) and speech-to-text (query capture).
///
/// Kept deliberately small so the UI drives the flow and this stays swappable
/// (e.g. a cloud Indic speech provider later) without touching the screens.
class VoiceService {
  final FlutterTts _tts = FlutterTts();
  final SpeechToText _speech = SpeechToText();
  bool _sttInitialized = false;

  /// flutter_tts uses different speech-rate scales per platform: ~0.5 is normal
  /// on Android, but on the web (SpeechSynthesis API) 0.5 is half-speed and
  /// sounds slow and choppy, so we use the native-normal rate (1.0) there.
  static const double _speechRate = kIsWeb ? 1.0 : 0.45;

  /// Speaks [text] in [languageCode] and completes when playback finishes.
  Future<void> speak(String text, String languageCode) async {
    await _tts.setLanguage(languageCode);
    await _tts.setSpeechRate(_speechRate);
    await _tts.setVolume(1.0);
    await _tts.awaitSpeakCompletion(true);
    await _tts.speak(text);
  }

  Future<void> stopSpeaking() => _tts.stop();

  /// Initializes STT once; returns false if speech recognition is unavailable.
  Future<bool> initStt() async {
    if (_sttInitialized) return true;
    _sttInitialized = await _speech.initialize(
      onError: (_) {},
      onStatus: (_) {},
    );
    return _sttInitialized;
  }

  bool get isListening => _speech.isListening;

  /// Listens in [languageCode], streaming partial text via [onResult]; the
  /// final result has `isFinal == true`. [onDone] fires when listening stops.
  Future<void> listen({
    required String languageCode,
    required void Function(String text, bool isFinal) onResult,
    void Function()? onDone,
  }) async {
    if (!await initStt()) return;
    await _speech.listen(
      onResult: (r) {
        onResult(r.recognizedWords, r.finalResult);
        if (r.finalResult) onDone?.call();
      },
      listenOptions: SpeechListenOptions(
        localeId: languageCode,
        listenFor: const Duration(seconds: 20),
        pauseFor: const Duration(seconds: 4),
        partialResults: true,
        cancelOnError: true,
      ),
    );
  }

  Future<void> stopListening() => _speech.stop();

  /// Listens once and resolves with the final recognised text (empty on silence).
  /// Convenience for a linear voice flow (vs the streaming [listen]).
  /// Listens once and resolves with the final recognised text.
  ///
  /// [listenFor] caps the whole turn (generous, so a long query isn't cut).
  /// [pauseFor] ends the turn after that much trailing silence once the person
  /// has spoken. [noSpeechTimeout] bails early (returning '') if they never
  /// start speaking — so silence returns quickly without truncating real speech.
  Future<String> listenOnce({
    required String languageCode,
    Duration listenFor = const Duration(seconds: 20),
    Duration pauseFor = const Duration(seconds: 3),
    Duration noSpeechTimeout = const Duration(seconds: 6),
  }) async {
    if (!await initStt()) return '';
    // Let the just-spoken prompt's audio fully release before opening the mic.
    await Future.delayed(const Duration(milliseconds: 350));
    final completer = Completer<String>();
    var last = '';
    Timer? silenceWatch;
    void finish(String v) {
      silenceWatch?.cancel();
      if (!completer.isCompleted) completer.complete(v);
    }

    // If nothing is recognised within noSpeechTimeout, give up early.
    silenceWatch = Timer(noSpeechTimeout, () {
      if (last.isEmpty) {
        _speech.stop();
        finish('');
      }
    });

    await _speech.listen(
      onResult: (r) {
        last = r.recognizedWords;
        if (last.isNotEmpty) silenceWatch?.cancel(); // speaking → allow full turn
        if (r.finalResult) finish(last);
      },
      listenOptions: SpeechListenOptions(
        localeId: languageCode,
        listenFor: listenFor,
        pauseFor: pauseFor,
        partialResults: true,
        cancelOnError: true,
      ),
    );
    // Safety net if no final event arrives: resolve with whatever we heard.
    return completer.future.timeout(
      listenFor + const Duration(seconds: 3),
      onTimeout: () {
        _speech.stop();
        return last;
      },
    );
  }

  void dispose() {
    _tts.stop();
    _speech.cancel();
  }
}
