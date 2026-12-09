import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:record/record.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Thin wrapper over text-to-speech (prompts) and speech-to-text (query capture).
///
/// Kept deliberately small so the UI drives the flow and this stays swappable
/// (e.g. a cloud Indic speech provider later) without touching the screens.
class VoiceService {
  final FlutterTts _tts = FlutterTts();
  final SpeechToText _speech = SpeechToText();
  final AudioRecorder _recorder = AudioRecorder();
  final AudioPlayer _player = AudioPlayer();
  bool _sttInitialized = false;

  /// Plays a synthesised audio clip (Sarvam TTS, WAV bytes) and completes only
  /// after the clip's *full duration*. We don't rely on the player's completion
  /// event (which fires early on some Android builds, cutting the prompt off when
  /// the mic opens next); instead we compute the duration from the WAV header and
  /// wait that long, playing from a temp file (reliable on Android).
  Future<void> playClip(Uint8List bytes) async {
    await _tts.stop(); // never overlap with device TTS
    await _player.stop();
    final path =
        '${Directory.systemTemp.path}/aawaaz_tts_${DateTime.now().millisecondsSinceEpoch}.wav';
    final file = File(path);
    await file.writeAsBytes(bytes, flush: true);
    try {
      await _player.play(DeviceFileSource(path));
      await Future.delayed(_wavDuration(bytes) + const Duration(milliseconds: 250));
    } finally {
      try {
        await _player.stop();
      } catch (_) {}
      unawaited(file.delete().catchError((_) => file));
    }
  }

  /// Playback duration of a PCM WAV, from its header (byteRate at offset 28).
  Duration _wavDuration(Uint8List bytes) {
    try {
      if (bytes.length <= 44) return const Duration(seconds: 2);
      final bd = ByteData.sublistView(bytes);
      final byteRate = bd.getUint32(28, Endian.little);
      if (byteRate <= 0) return const Duration(seconds: 2);
      final ms = ((bytes.length - 44) * 1000 / byteRate).round();
      return Duration(milliseconds: ms.clamp(400, 20000));
    } catch (_) {
      return const Duration(seconds: 2);
    }
  }

  /// flutter_tts uses different speech-rate scales per platform: ~0.5 is normal
  /// on Android, but on the web (SpeechSynthesis API) 0.5 is half-speed and
  /// sounds slow and choppy, so we use the native-normal rate (1.0) there.
  static const double _speechRate = kIsWeb ? 1.0 : 0.45;

  /// Speaks [text] in [languageCode] and completes when playback finishes.
  Future<void> speak(String text, String languageCode) async {
    await _player.stop(); // never overlap with a Sarvam clip
    await _tts.setLanguage(languageCode);
    await _tts.setSpeechRate(_speechRate);
    await _tts.setVolume(1.0);
    await _tts.awaitSpeakCompletion(true);
    await _tts.speak(text);
  }

  Future<void> stopSpeaking() async {
    await _tts.stop();
    await _player.stop();
  }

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
    void Function(double level)? onLevel,
  }) async {
    if (!await initStt()) return '';
    if (_speech.isListening) await _speech.stop(); // never run two listens at once
    // Let the just-spoken prompt's audio fully release before opening the mic.
    await Future.delayed(const Duration(milliseconds: 250));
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
      onSoundLevelChange:
          onLevel == null ? null : (l) => onLevel((l / 10).clamp(0.0, 1.0)),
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

  /// Streams mic audio to Sarvam realtime STT via the backend relay
  /// (`[wsUrl]/ws/stt?lang=…`) and returns the final transcript. The server does
  /// the VAD / end-of-speech, so this is near-real-time. `connected` is false when
  /// the relay couldn't be used → the caller falls back to batch STT. `closeReason`
  /// is `'stt-not-configured'` only when the backend deliberately closed the socket
  /// because no Sarvam key is set (a durable reason to stop retrying); any other
  /// reason (timeout, network blip, server error) is transient — worth retrying next
  /// time. Streams PCM16 @ 16 kHz mono.
  Future<({String? text, bool connected, String? closeReason})> streamTranscribe({
    required String wsUrl,
    required String languageCode,
    Duration maxWait = const Duration(seconds: 15),
    void Function(double level)? onLevel,
    void Function(String partial)? onPartial,
  }) async {
    if (!await _recorder.hasPermission()) {
      return (text: null, connected: false, closeReason: null);
    }
    if (await _recorder.isRecording()) await _recorder.stop();

    WebSocketChannel? channel;
    StreamSubscription<Uint8List>? audioSub;
    Timer? watchdog;
    final completer = Completer<String?>();
    var finalText = '';
    var gotMessage = false;
    void finish(String? v) {
      if (!completer.isCompleted) completer.complete(v);
    }

    try {
      channel = WebSocketChannel.connect(Uri.parse('$wsUrl/ws/stt?lang=$languageCode'));
      await channel.ready.timeout(const Duration(seconds: 6));

      channel.stream.listen(
        (msg) {
          gotMessage = true;
          try {
            final m = jsonDecode(msg as String) as Map<String, dynamic>;
            final text = (m['text'] ?? '').toString();
            if (m['type'] == 'final') {
              finalText = text;
              finish(text);
            } else if (m['type'] == 'partial') {
              onPartial?.call(text);
            }
          } catch (_) {}
        },
        onDone: () => finish(finalText),
        onError: (_) => finish(finalText),
      );

      final pcm = await _recorder.startStream(const RecordConfig(
          encoder: AudioEncoder.pcm16bits, sampleRate: 16000, numChannels: 1));
      audioSub = pcm.listen((chunk) {
        onLevel?.call(_rms16(chunk));
        channel?.sink.add(chunk); // binary PCM frame
      });

      watchdog = Timer(maxWait, () => finish(finalText));
      final result = await completer.future;
      final closeCode = channel.closeCode;
      final connected = gotMessage || closeCode == null || closeCode == 1000;
      if (!connected) {
        return (text: null, connected: false, closeReason: channel.closeReason);
      }
      return (text: (result ?? finalText).trim(), connected: true, closeReason: null);
    } catch (_) {
      return (text: null, connected: false, closeReason: null);
    } finally {
      watchdog?.cancel();
      await audioSub?.cancel();
      try {
        await _recorder.stop();
      } catch (_) {}
      try {
        channel?.sink.add('{"event":"end"}');
        await channel?.sink.close();
      } catch (_) {}
      onLevel?.call(0);
    }
  }

  /// RMS loudness (0..1) of a PCM16 chunk, for the live voice wave.
  double _rms16(Uint8List bytes) {
    try {
      final n = bytes.length ~/ 2;
      if (n == 0) return 0;
      final samples = Int16List.view(bytes.buffer, bytes.offsetInBytes, n);
      var sum = 0.0;
      for (final s in samples) {
        sum += s * s;
      }
      return (math.sqrt(sum / n) / 8000).clamp(0.0, 1.0);
    } catch (_) {
      return 0;
    }
  }

  /// Records one utterance as WAV bytes for cloud transcription. Amplitude is
  /// used only to end early (after [pauseFor] of trailing silence, or
  /// [noSpeechTimeout] if the person never starts) — never to decide content,
  /// so a mis-tuned threshold just records the full [maxDuration]. Returns null
  /// only if recording is unavailable (no permission / error) → caller falls
  /// back to on-device STT.
  Future<Uint8List?> recordUtterance({
    Duration maxDuration = const Duration(seconds: 12),
    Duration pauseFor = const Duration(seconds: 1),
    Duration noSpeechTimeout = const Duration(seconds: 6),
    double marginDb = 12, // speech must exceed the measured noise floor by this much
    void Function(double level)? onLevel,
  }) async {
    try {
      if (!await _recorder.hasPermission()) return null;
      if (await _recorder.isRecording()) {
        await _recorder.stop(); // never run two recordings at once
      }
      final path =
          '${Directory.systemTemp.path}/aawaaz_utt_${DateTime.now().millisecondsSinceEpoch}.wav';
      await _recorder.start(
        const RecordConfig(
            encoder: AudioEncoder.wav, sampleRate: 16000, numChannels: 1),
        path: path,
      );
      final start = DateTime.now();
      final calibrateUntil = start.add(const Duration(milliseconds: 400));
      double? noiseFloor; // measured room level (dBFS), so endpointing isn't a fixed guess
      var spoke = false;
      var lastLoud = start;
      await for (final amp
          in _recorder.onAmplitudeChanged(const Duration(milliseconds: 150))) {
        final now = DateTime.now();
        final elapsed = now.difference(start);
        // Map dBFS (~-45 quiet .. 0 loud) to 0..1 for the UI wave.
        onLevel?.call(((amp.current + 45) / 45).clamp(0.0, 1.0));

        // Calibrate the noise floor from the first ~400ms, then detect speech as
        // "noise floor + margin" and end ~pauseFor after it drops back. This stops
        // promptly after the worker finishes instead of running to maxDuration.
        if (now.isBefore(calibrateUntil)) {
          noiseFloor =
              noiseFloor == null ? amp.current : math.max(noiseFloor, amp.current);
          continue;
        }
        final threshold = (noiseFloor ?? -40) + marginDb;
        if (amp.current > threshold) {
          spoke = true;
          lastLoud = now;
        }
        if (elapsed >= maxDuration) break;
        if (!spoke && elapsed >= noSpeechTimeout) break;
        if (spoke && now.difference(lastLoud) >= pauseFor) break;
      }
      final out = await _recorder.stop();
      if (out == null) return null;
      final file = File(out);
      final bytes = await file.readAsBytes();
      unawaited(file.delete().catchError((_) => file));
      return bytes;
    } catch (_) {
      try {
        await _recorder.stop();
      } catch (_) {}
      return null;
    }
  }

  void dispose() {
    _tts.stop();
    _speech.cancel();
    _recorder.dispose();
    _player.dispose();
  }
}
