import '../config/api_config.dart';
import '../data/api_client.dart';
import '../data/backend_service.dart';
import 'voice_service.dart';

/// One-shot speech-to-text for occasional dictation (e.g. the manager's reply):
/// Sarvam realtime streaming → batch cloud STT → on-device recognition, returning
/// the final transcript ('' when nothing was heard). Mirrors the kiosk's fallback
/// chain but with longer, desk-friendly windows; kept separate so the kiosk stays
/// untouched.
class SpeechInput {
  final VoiceService voice;
  final BackendService backend;
  SpeechInput(this.voice, this.backend);

  static const _cap = Duration(seconds: 20);
  static const _pause = Duration(milliseconds: 1500);
  static const _noSpeech = Duration(seconds: 6);

  Future<String> listen({
    required String lang,
    void Function(double level)? onLevel,
  }) async {
    void level(double l) => onLevel?.call(l);
    // 1) Sarvam realtime streaming via the backend relay (server-side VAD).
    try {
      final r = await voice.streamTranscribe(
        wsUrl: ApiConfig.baseUrl.replaceFirst('http', 'ws'),
        languageCode: lang,
        onLevel: level,
      );
      if (r.connected) return (r.text ?? '').trim();
    } catch (_) {}
    // 2) Batch cloud STT (record → /api/stt).
    try {
      final audio = await voice.recordUtterance(
        maxDuration: _cap,
        pauseFor: _pause,
        noSpeechTimeout: _noSpeech,
        onLevel: level,
      );
      if (audio != null && audio.isNotEmpty) {
        return (await backend.transcribe(audio, lang)).trim();
      }
    } on ApiException catch (_) {
      // cloud STT unavailable → fall through to device recognition
    } catch (_) {}
    // 3) On-device recognition.
    try {
      return (await voice.listenOnce(
        languageCode: lang,
        listenFor: _cap,
        pauseFor: _pause,
        noSpeechTimeout: _noSpeech,
        onLevel: level,
      ))
          .trim();
    } catch (_) {
      return '';
    }
  }
}
