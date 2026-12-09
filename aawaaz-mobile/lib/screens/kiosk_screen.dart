import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:provider/provider.dart';

import '../config/api_config.dart';
import '../data/api_client.dart';
import '../data/backend_service.dart';
import '../l10n/prompts.dart';
import '../models/api/request_dto.dart';
import '../models/api/user_dto.dart';
import '../models/query.dart';
import '../navigation.dart';
import '../services/categorizer.dart';
import '../services/voice_service.dart';
import '../ui/formatting.dart';
import '../ui/kiosk_visuals.dart';
import '../ui/theme.dart';
import 'manager_login_screen.dart';

/// Always-on worker kiosk (V6). The front camera scans continuously; when a
/// registered worker appears they are logged in by face (1:N), greeted by voice
/// in their own language, and then served entirely by voice — no buttons:
///
///   greet → listen → classify intent → raise a request (confirm → file → speak
///   ticket) or check a status (ticket number → look up → speak the reply).
enum _KioskState {
  initializing,
  scanning,
  unavailable,
  greeting,
  listening,
  thinking,
  confirming,
  done,
  status,
  statusList,
}

const _scanInterval = Duration(milliseconds: 1500);
const _unknownCooldown = Duration(seconds: 6);
const _resultLinger = Duration(seconds: 6); // show a result before scanning again
const _silenceLinger = Duration(milliseconds: 1200); // quick return home on silence
const _listenFor = Duration(seconds: 12); // hard cap on a spoken query
const _pauseFor = Duration(milliseconds: 1200); // trailing silence that ends a turn
const _noSpeechTimeout = Duration(seconds: 5); // bail if they never start speaking

class KioskScreen extends StatefulWidget {
  const KioskScreen({super.key});

  @override
  State<KioskScreen> createState() => _KioskScreenState();
}

class _KioskScreenState extends State<KioskScreen>
    with WidgetsBindingObserver, RouteAware {
  final _voice = VoiceService();

  CameraController? _controller;
  Timer? _scanTimer;
  Timer? _resetTimer;

  _KioskState _state = _KioskState.initializing;
  bool _busy = false; // an identify attempt is in flight
  bool _paused = false; // camera handed to the manager flow
  DateTime _nextAllowed = DateTime.fromMillisecondsSinceEpoch(0);

  /// Bumped whenever a session should be abandoned (reset, teardown, manager).
  int _sessionToken = 0;

  UserDto? _worker;
  String _understood = '';
  CategorizationResult? _category;
  int? _ticketNo;
  RequestDto? _statusReq;
  List<RequestDto> _statusList = const []; // the worker's own requests (by face)

  // Live face-presence detection (engage when a face appears).
  FaceDetector? _faceDetector;
  bool _streaming = false; // camera image stream running
  bool _detecting = false; // an ML Kit detect call is in flight
  DateTime _lastDetect = DateTime.fromMillisecondsSinceEpoch(0);
  bool _streamSttDown = false; // Sarvam realtime relay has no key → batch STT
  bool _cloudSttDown = false; // Sarvam batch STT has no key → device STT
  bool _ttsDown = false; // Sarvam TTS has no key → device TTS
  // These three only latch on a durable "not configured" (no Sarvam key) signal —
  // a transient failure (timeout, network blip) falls back for that one turn only
  // and retries Sarvam next time, so a brief hiccup can't permanently silence the
  // Sarvam voice for the rest of the session.
  final Map<String, Uint8List> _ttsCache = {}; // synthesised prompts, by "lang|text"
  final ValueNotifier<double> _level = ValueNotifier(0); // mic loudness for the wave
  String _listenHint = ''; // on-screen hint while listening (matches the spoken prompt)
  int? _lastWorkerId; // for a short re-greet when the same worker returns
  DateTime _lastGreetAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _faceDetector = FaceDetector(
      options: FaceDetectorOptions(performanceMode: FaceDetectorMode.fast),
    );
    _initCamera();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute) routeObserver.subscribe(this, route);
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    _scanTimer?.cancel();
    _resetTimer?.cancel();
    _voice.dispose();
    _faceDetector?.close();
    _controller?.dispose();
    _level.dispose();
    super.dispose();
  }

  // --- Route visibility: the camera only runs while the kiosk is on screen ---

  /// Another screen (the manager flow) was pushed on top → stop scanning fully.
  @override
  void didPushNext() {
    _paused = true;
    _teardownCamera();
  }

  /// Returned to the kiosk → resume scanning once the other camera has released.
  @override
  void didPopNext() {
    _paused = false;
    Future.delayed(const Duration(milliseconds: 500), () {
      if (mounted && !_paused && _controller == null) _initCamera();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) {
      _teardownCamera();
    } else if (state == AppLifecycleState.resumed &&
        !_paused &&
        _controller == null) {
      _initCamera();
    }
  }

  // --- Camera lifecycle ---------------------------------------------------------------------

  Future<void> _initCamera() async {
    // Release any existing controller first so we never contend for the camera.
    // The old controller's image stream dies with it, so clear _streaming too —
    // otherwise _beginScanInput() sees a stale `true` and never starts the stream
    // on the new controller, leaving face detection silently dead.
    final existing = _controller;
    _controller = null;
    _streaming = false;
    await existing?.dispose();

    // Retry a few times: after the registration flow the camera may still be
    // releasing, so the first initialize() can fail transiently.
    for (var attempt = 0; attempt < 3; attempt++) {
      if (!mounted || _paused) return;
      try {
        final cameras = await availableCameras();
        final front = cameras.firstWhere(
          (c) => c.lensDirection == CameraLensDirection.front,
          orElse: () => cameras.first,
        );
        final controller = CameraController(
          front,
          ResolutionPreset.medium,
          enableAudio: false,
          imageFormatGroup: Platform.isAndroid
              ? ImageFormatGroup.nv21
              : ImageFormatGroup.bgra8888,
        );
        await controller.initialize();
        if (!mounted || _paused) {
          await controller.dispose();
          return;
        }
        setState(() => _controller = controller);
        _startScanning();
        return;
      } catch (_) {
        await Future.delayed(const Duration(milliseconds: 500));
      }
    }
    if (mounted) setState(() => _state = _KioskState.unavailable);
  }

  Future<void> _teardownCamera() async {
    _sessionToken++;
    _scanTimer?.cancel();
    _scanTimer = null;
    _resetTimer?.cancel();
    await _voice.stopSpeaking();
    await _voice.stopListening();
    await _stopStream();
    final controller = _controller;
    _controller = null;
    await controller?.dispose();
    if (mounted) setState(() => _state = _KioskState.initializing);
  }

  // --- Scanning loop ------------------------------------------------------------------------

  void _startScanning() {
    _sessionToken++;
    _resetTimer?.cancel();
    // Belt-and-suspenders: a new scan always (re)starts the stream, so never
    // trust a stale _streaming from a previous controller/session.
    _streaming = false;
    setState(() {
      _state = _KioskState.scanning;
      _worker = null;
      _understood = '';
      _category = null;
      _ticketNo = null;
      _statusReq = null;
      _statusList = const [];
    });
    _beginScanInput();
  }

  /// True only when the kiosk is actively scanning (not paused / in a session).
  bool _scanningNow() => mounted && !_paused && _state == _KioskState.scanning;

  /// Start live presence detection via the camera image stream. Falls back to
  /// periodic capture if the stream can't start (e.g. unsupported device).
  Future<void> _beginScanInput() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _streaming) return;
    try {
      await controller.startImageStream(_onFrame);
      _streaming = true;
    } catch (_) {
      _streaming = false;
      _scanTimer ??= Timer.periodic(_scanInterval, (_) => _fallbackTick());
    }
  }

  Future<void> _stopStream() async {
    final controller = _controller;
    if (_streaming && controller != null) {
      try {
        await controller.stopImageStream();
      } catch (_) {}
    }
    _streaming = false;
  }

  /// Each camera frame (throttled): if a face is present, engage.
  Future<void> _onFrame(CameraImage image) async {
    if (!_scanningNow() || _busy || _detecting) return;
    if (DateTime.now().isBefore(_nextAllowed)) return;
    final now = DateTime.now();
    if (now.difference(_lastDetect) < const Duration(milliseconds: 300)) return;
    _lastDetect = now;
    final detector = _faceDetector;
    final controller = _controller;
    if (detector == null || controller == null) return;
    final input = _toInputImage(image, controller);
    if (input == null) return;
    _detecting = true;
    try {
      final faces = await detector.processImage(input);
      if (faces.isNotEmpty && _scanningNow() && !_busy) {
        await _engage();
      }
    } catch (_) {
      // Ignore a bad frame.
    } finally {
      _detecting = false;
    }
  }

  /// Fallback trigger when the image stream is unavailable.
  Future<void> _fallbackTick() async {
    if (_streaming || !_scanningNow() || _busy) return;
    if (DateTime.now().isBefore(_nextAllowed)) return;
    await _engage();
  }

  /// A face is present → stop the stream, capture one frame, and identify.
  Future<void> _engage() async {
    if (_busy || !_scanningNow()) return;
    _busy = true;
    final backend = context.read<BackendService>(); // before any await
    try {
      await _stopStream(); // can't takePicture while streaming
      final controller = _controller;
      if (controller == null || !controller.value.isInitialized) return;
      try {
        final shot = await controller.takePicture();
        final bytes = await shot.readAsBytes();
        final user = await backend.faceLogin(base64Encode(bytes));
        if (!_scanningNow()) return; // manager opened mid-flight, etc.
        _runSession(user); // session takes over; stream resumes on reset
        return;
      } on ApiException catch (e) {
        if (e.statusCode == 401 && _scanningNow()) {
          unawaited(backend.logEvent('ACTION', 'face not recognised'));
          _nextAllowed = DateTime.now().add(_unknownCooldown);
          await _say(
              backend, Prompts.forLanguage('en-IN').registerWithManager, 'en-IN');
        }
        // 400/503/network → not matched; fall through to resume scanning.
      } catch (_) {
        // Transient camera/encode error — resume scanning.
      }
      if (_scanningNow()) await _beginScanInput();
    } finally {
      _busy = false;
    }
  }

  static const _orientations = {
    DeviceOrientation.portraitUp: 0,
    DeviceOrientation.landscapeLeft: 90,
    DeviceOrientation.portraitDown: 180,
    DeviceOrientation.landscapeRight: 270,
  };

  /// Convert a camera frame to an ML Kit [InputImage] (handles rotation/format).
  InputImage? _toInputImage(CameraImage image, CameraController controller) {
    final camera = controller.description;
    final sensorOrientation = camera.sensorOrientation;
    InputImageRotation? rotation;
    if (Platform.isIOS) {
      rotation = InputImageRotationValue.fromRawValue(sensorOrientation);
    } else {
      final deviceRotation = _orientations[controller.value.deviceOrientation] ?? 0;
      final compensation = camera.lensDirection == CameraLensDirection.front
          ? (sensorOrientation + deviceRotation) % 360
          : (sensorOrientation - deviceRotation + 360) % 360;
      rotation = InputImageRotationValue.fromRawValue(compensation);
    }
    if (rotation == null) return null;

    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (format == null || image.planes.isEmpty) return null;
    final plane = image.planes.first;
    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }

  // --- The voice session --------------------------------------------------------------------

  bool _alive(int token) => mounted && !_paused && token == _sessionToken;

  Future<void> _runSession(UserDto worker) async {
    if (_paused || !mounted) return;
    final token = ++_sessionToken;
    final lang = worker.languageCode;
    final p = Prompts.forLanguage(lang);
    final backend = context.read<BackendService>(); // captured before any await
    setState(() {
      _worker = worker;
      _state = _KioskState.greeting;
    });
    try {
      // #5 Short re-greet if the same worker returns within a couple of minutes.
      final now = DateTime.now();
      final repeat = _lastWorkerId == worker.id &&
          now.difference(_lastGreetAt) < const Duration(minutes: 2);
      _lastWorkerId = worker.id;
      _lastGreetAt = now;
      await _say(backend, repeat ? p.ask : 'Namaste ${worker.name}. ${p.ask}', lang);
      if (!_alive(token)) return;

      _startListening(token, p.ask);
      var said = await _listen(backend, lang);
      if (!_alive(token)) return;
      if (said.isEmpty) return; // silence → finally resets to home

      setStateIfAlive(token, () => _state = _KioskState.thinking);
      var intent = await _classify(backend, said, lang);
      if (!_alive(token)) return;

      // Unclear → ask once what they want, re-listen, and re-classify.
      if (intent.intent == 'UNKNOWN') {
        await _say(backend, p.clarify, lang);
        if (!_alive(token)) return;
        _startListening(token, p.ask);
        final retry = await _listen(backend, lang);
        if (!_alive(token)) return;
        if (retry.isEmpty) return;
        said = retry;
        setStateIfAlive(token, () => _state = _KioskState.thinking);
        intent = await _classify(backend, said, lang);
        if (!_alive(token)) return;
      }

      unawaited(backend.logEvent(
          'INTENT',
          '${intent.intent}'
          '${intent.ticketNumber != null ? ' ticket=${intent.ticketNumber}' : ''}'
          '${intent.requestText != null && intent.requestText!.isNotEmpty ? ' text="${intent.requestText}"' : ''}'));

      if (intent.intent == 'CHECK_STATUS') {
        await _handleStatus(token, backend, worker, p, intent.ticketNumber);
      } else {
        // #6 Confirm and file what the worker actually said (not the LLM's
        // reworded version); the category still comes from the LLM.
        await _handleRaise(token, backend, worker, p, said, intent.category);
      }
    } catch (_) {
      // Network/STT hiccup — fall through to reset.
    } finally {
      if (_alive(token)) {
        // Linger on a result so it can be seen/heard; return home fast on silence.
        final showed = _state == _KioskState.done ||
            _state == _KioskState.status ||
            _state == _KioskState.statusList;
        // The list has more to look at — give it a little longer on screen.
        final linger = _state == _KioskState.statusList
            ? const Duration(seconds: 10)
            : (showed ? _resultLinger : _silenceLinger);
        _scheduleReset(linger);
      }
    }
  }

  /// A single hands-free listen. Prefers Sarvam cloud STT (record → backend →
  /// text); falls back to on-device recognition if STT isn't configured
  /// (remembered) or recording/transcription fails. On silence returns ''.
  /// Speak a prompt and log it to the backend conversation trace. Prefers Sarvam
  /// TTS (cached per prompt); falls back to device TTS if it's unconfigured (503,
  /// remembered) or a transient error.
  Future<void> _say(BackendService backend, String text, String lang) async {
    unawaited(backend.logEvent('SAY', text));
    if (!_ttsDown) {
      Uint8List? clip;
      try {
        final key = '$lang|$text';
        clip = _ttsCache[key];
        if (clip == null) {
          final b64 = await backend.synthesize(text, lang);
          if (b64.isNotEmpty) {
            clip = base64Decode(b64);
            _ttsCache[key] = clip;
          }
        }
      } on ApiException catch (e) {
        // Only a genuine "not configured" (no Sarvam key) is durable; a transient
        // failure (timeout, network blip) should retry Sarvam TTS next prompt, not
        // fall back to device TTS for the rest of the session.
        if (e.message.contains('not configured')) {
          _ttsDown = true;
        }
      } catch (_) {
        // transient synth error — fall through to device TTS this time
      }
      // If we have Sarvam audio, play it and RETURN — never also run device TTS
      // (a playback hiccup must not produce a second, overlapping voice).
      if (clip != null) {
        try {
          await _voice.playClip(clip);
        } catch (_) {}
        return;
      }
    }
    await _voice.speak(text, lang);
  }

  Future<String> _listen(BackendService backend, String lang) async {
    final text = _dedupeRepeat(await _listenRaw(backend, lang));
    if (text.isNotEmpty) unawaited(backend.logEvent('HEARD', text));
    return text;
  }

  /// STT sometimes returns the whole utterance twice ("X। X।" or "X X"), which
  /// e.g. turns ticket "2" into "22". Collapse an exactly-repeated transcript.
  String _dedupeRepeat(String text) {
    final t = text.trim();
    if (t.isEmpty) return t;
    // Repeated sentences separated by terminators (। . ? ! newline).
    final parts = t
        .split(RegExp(r'[।.?!\n]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (parts.length >= 2 && parts.every((e) => e == parts.first)) {
      return parts.first;
    }
    // Repeated word sequence with no punctuation ("A A").
    final words = t.split(RegExp(r'\s+'));
    if (words.length >= 2 && words.length.isEven) {
      final h = words.length ~/ 2;
      var mirrored = true;
      for (var i = 0; i < h; i++) {
        if (words[i] != words[h + i]) {
          mirrored = false;
          break;
        }
      }
      if (mirrored) return words.sublist(0, h).join(' ');
    }
    return t;
  }

  Future<String> _listenRaw(BackendService backend, String lang) async {
    void level(double l) {
      if (mounted) _level.value = l;
    }

    try {
      // 1) Sarvam realtime streaming via the backend relay (near-real-time, server VAD).
      if (!_streamSttDown) {
        final r = await _voice.streamTranscribe(
          wsUrl: ApiConfig.baseUrl.replaceFirst('http', 'ws'),
          languageCode: lang,
          onLevel: level,
        );
        if (r.connected) {
          return (r.text ?? '').trim();
        }
        // Only a deliberate "no key configured" close is durable; anything else
        // (timeout, dropped connection, server error) is transient — retry the
        // relay next turn instead of falling back to batch STT for the rest of
        // the session.
        if (r.closeReason == 'stt-not-configured') {
          _streamSttDown = true;
        }
      }
      // 2) Batch cloud STT (record → /api/stt).
      if (!_cloudSttDown) {
        try {
          final audio = await _voice.recordUtterance(
            maxDuration: _listenFor,
            pauseFor: _pauseFor,
            noSpeechTimeout: _noSpeechTimeout,
            onLevel: level,
          );
          if (audio != null && audio.isNotEmpty) {
            return (await backend.transcribe(audio, lang)).trim();
          }
          // audio == null → recording unavailable; fall through to device STT.
        } on ApiException catch (e) {
          // Only a genuine "not configured" (no Sarvam key) is durable; a transient
          // failure (timeout, network blip) should retry cloud STT next turn, not
          // fall back to device STT for the rest of the session.
          if (e.message.contains('not configured')) {
            _cloudSttDown = true;
          }
        } catch (_) {
          // transient; fall through to device STT this turn.
        }
      }
      return (await _voice.listenOnce(
        languageCode: lang,
        listenFor: _listenFor,
        pauseFor: _pauseFor,
        noSpeechTimeout: _noSpeechTimeout,
        onLevel: level,
      ))
          .trim();
    } finally {
      if (mounted) _level.value = 0; // settle the wave when the turn ends
    }
  }

  /// Classify via the backend; on any failure treat it as a new request.
  Future<({String intent, int? ticketNumber, String? requestText, String? category})>
      _classify(BackendService backend, String text, String lang) async {
    try {
      return await backend.classifyIntent(text, lang);
    } catch (_) {
      return (
        intent: 'RAISE_REQUEST',
        ticketNumber: null,
        requestText: text,
        category: null,
      );
    }
  }

  Future<void> _handleRaise(int token, BackendService backend, UserDto worker,
      Prompts p, String initialText, String? llmCategory) async {
    var text = initialText;
    var category = llmCategory; // from the LLM for the first utterance
    var unclearTries = 0;
    while (_alive(token)) {
      final result = Categorizer.resolve(category, text);
      setStateIfAlive(token, () {
        _understood = text;
        _category = result;
        _state = _KioskState.confirming;
      });
      await _say(backend, p.confirm(text), worker.languageCode);
      if (!_alive(token)) return;

      _startListening(token, p.confirmSuffix);
      final answer = await _listen(backend, worker.languageCode);
      if (!_alive(token)) return;
      final yn = _yesNo(answer);

      if (yn == true) {
        setStateIfAlive(token, () => _state = _KioskState.thinking);
        final req = await backend.createRequest(
          workerId: worker.id,
          originalText: text,
          originalLanguage: worker.languageCode,
          categoryKey: result.categoryKey,
          urgency: result.urgency,
        );
        if (!_alive(token)) return;
        unawaited(backend.logEvent('ACTION',
            'created ticket #${req.id} (${result.categoryKey}, ${result.urgency.name})'));
        setStateIfAlive(token, () {
          _ticketNo = req.id;
          _state = _KioskState.done;
        });
        await _say(backend, p.acknowledge(req.id), worker.languageCode);
        // Reassure the worker they needn't memorise the number — they can just
        // come back and ask for their status (we look it up by their face).
        if (_alive(token)) {
          await _say(backend, p.reassureTicket, worker.languageCode);
        }
        if (_alive(token)) await _say(backend, p.closing, worker.languageCode);
        return;
      }

      // Unclear (not a clear yes or no) → re-ask the same thing once before
      // throwing the query away, so a missed "yes" doesn't restart everything.
      if (yn == null && unclearTries < 1) {
        unclearTries++;
        continue;
      }

      // Explicit "no" (or still unclear) → start over with a fresh query.
      await _say(backend, p.retry, worker.languageCode);
      if (!_alive(token)) return;
      _startListening(token, p.ask);
      final again = await _listen(backend, worker.languageCode);
      if (!_alive(token)) return;
      if (again.isEmpty) return; // silence → reset to home
      text = again;
      category = null; // retried utterance → categorise locally
      unclearTries = 0;
    }
  }

  /// Status check for a worker already identified by face. By default we read
  /// back *their own* requests (no ticket number to remember — the whole point
  /// of this flow): a short count summary, the most recent one spoken aloud, and
  /// the full list shown on screen. If the worker actually spoke a ticket number
  /// (LLM-extracted), we honour that and show just that one ticket.
  Future<void> _handleStatus(int token, BackendService backend, UserDto worker,
      Prompts p, int? ticketNumber) async {
    if (ticketNumber != null) {
      await _showOneTicket(token, backend, worker, p, ticketNumber);
      return;
    }

    final lang = worker.languageCode;
    setStateIfAlive(token, () => _state = _KioskState.thinking);
    try {
      final reqs = await backend.requestsForWorker(worker.id); // newest first
      if (!_alive(token)) return;

      if (reqs.isEmpty) {
        unawaited(backend.logEvent('ACTION', 'status for #${worker.id} -> none'));
        await _say(backend, p.noRequests, lang);
        return;
      }

      final resolved =
          reqs.where((r) => r.status == QueryStatus.resolved).length;
      final latest = reqs.first;
      unawaited(backend.logEvent('ACTION',
          'status list for #${worker.id} -> ${reqs.length} requests'));
      setStateIfAlive(token, () {
        _statusList = reqs;
        _state = _KioskState.statusList;
      });
      // Summary + the most recent request, in the worker's own words.
      await _say(
        backend,
        p.myStatus(
          total: reqs.length,
          resolved: resolved,
          latestText: latest.originalText,
          latestReply: latest.workerReply,
        ),
        lang,
      );
      if (_alive(token)) await _say(backend, p.closing, lang);
    } on ApiException catch (_) {
      // Couldn't fetch — stay quiet; the finally block resets to home.
    }
  }

  /// Look up and speak a single ticket (used only when the worker explicitly
  /// said a number).
  Future<void> _showOneTicket(int token, BackendService backend,
      UserDto worker, Prompts p, int id) async {
    setStateIfAlive(token, () => _state = _KioskState.thinking);
    try {
      final req = await backend.requestByTicket(id);
      if (!_alive(token)) return;
      unawaited(backend.logEvent(
          'ACTION', 'status ticket #${req.id} -> ${req.status.name}'));
      setStateIfAlive(token, () {
        _statusReq = req;
        _ticketNo = req.id;
        _state = _KioskState.status;
      });
      await _say(backend, p.statusSpeech(req.workerReply), worker.languageCode);
      if (_alive(token)) await _say(backend, p.closing, worker.languageCode);
    } on ApiException catch (e) {
      if (!_alive(token)) return;
      if (e.statusCode == 404) {
        unawaited(backend.logEvent('ACTION', 'status ticket #$id -> not found'));
        await _say(backend, p.noSuchTicket, worker.languageCode);
      }
      // Other errors → stay quiet; finally resets to home.
    }
  }

  void _scheduleReset(Duration delay) {
    _resetTimer?.cancel();
    _resetTimer = Timer(delay, () {
      if (mounted && !_paused) {
        // Brief idle gap so a worker still standing there isn't immediately
        // greeted again (avoids a re-greet loop when they pause to think).
        _nextAllowed = DateTime.now().add(const Duration(seconds: 4));
        _startScanning();
      }
    });
  }

  void setStateIfAlive(int token, VoidCallback fn) {
    if (_alive(token)) setState(fn);
  }

  /// Enter the listening state, showing [hint] (matches what was just spoken).
  void _startListening(int token, String hint) {
    setStateIfAlive(token, () {
      _listenHint = hint;
      _state = _KioskState.listening;
    });
  }

  /// Yes / No / unclear from a spoken answer (hi/bn/en). Null = couldn't tell.
  ///
  /// NO is checked first on purpose: negations like "ঠিক নেই" / "ठीक नहीं"
  /// ("not okay") contain a positive word but mean no.
  bool? _yesNo(String text) {
    final t = ' ${text.toLowerCase().trim()} ';
    const no = [
      'no', 'nope', 'nah', 'wrong', 'incorrect', 'not',
      'nahi', 'nahin', 'galat', // romanised
      'না', 'নেই', 'নয়', 'ভুল', // Bengali: na / nei / noy / bhul
      'नहीं', 'नही', 'ना', 'गलत', // Devanagari
      'ಇಲ್ಲ', 'ಬೇಡ', 'ಅಲ್ಲ', 'illa', 'beda', // Kannada
      'இல்லை', 'வேண்டாம்', 'illai', // Tamil
      'కాదు', 'వద్దు', 'లేదు', 'kaadu', 'vaddu', 'ledu', // Telugu
      'ନା', 'ନାହିଁ', // Odia
    ];
    const yes = [
      'yes', 'yeah', 'yep', 'yup', 'correct', 'right', 'okay', 'ok', 'sure',
      'haan', 'haa', 'han', 'ji', 'sahi', 'theek', 'thik', 'bilkul', // romanised
      'হ্যাঁ', 'হ্যা', 'ঠিক', 'সঠিক', 'আচ্ছা', // Bengali
      'हाँ', 'हां', 'हा', 'जी', 'सही', 'ठीक', 'बिल्कुल', // Devanagari
      'ಹೌದು', 'ಸರಿ', 'ಆಯಿತು', 'ಆಗಲಿ', 'haudu', // Kannada
      'ஆம்', 'சரி', 'ஆமாம்', 'aamaam', // Tamil
      'అవును', 'సరే', 'ఒప్పు', 'avunu', 'sare', // Telugu
      'ହଁ', 'ଠିକ୍', 'ହେଉ', // Odia
    ];
    if (no.any((w) => t.contains(w))) return false;
    if (yes.any((w) => t.contains(w))) return true;
    return null;
  }

  // --- Manager hand-off (releases the camera for registration's own capture) ----------------

  void _openManager() {
    // Just navigate — the RouteObserver (didPushNext/didPopNext) tears the
    // kiosk camera down while the manager flow is on top and restores it on
    // return, so scanning only ever runs on the kiosk home page.
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const ManagerLoginScreen()));
  }

  // --- UI -----------------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Center(child: _body()),
            Positioned(
              top: 4,
              right: 4,
              child: IconButton(
                icon: Icon(Icons.admin_panel_settings_outlined,
                    color: Theme.of(context).colorScheme.outlineVariant),
                tooltip: 'Manager',
                onPressed: _openManager,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    final theme = Theme.of(context);
    final p = Prompts.forLanguage(_worker?.languageCode ?? 'en-IN');
    switch (_state) {
      case _KioskState.unavailable:
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Camera not available on this device.\nTap the manager icon to continue.',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
        );
      case _KioskState.initializing:
        return const CircularProgressIndicator();
      case _KioskState.scanning:
        return _scanningView(theme);
      case _KioskState.greeting:
        return _stage(
          _state,
          _resultCard(theme, Icons.verified_user,
              'Namaste, ${_worker?.name ?? ''}', p.ask,
              gradient: AawaazColors.blueGradient),
        );
      case _KioskState.listening:
        return _listeningView(theme, p);
      case _KioskState.thinking:
        return _thinkingView(theme);
      case _KioskState.confirming:
        return _stage(_state, _confirmingCard(theme, p));
      case _KioskState.done:
        return _stage(
          _state,
          _resultCard(theme, Icons.check_circle, 'Ticket #$_ticketNo',
              'Request filed',
              big: true, gradient: AawaazColors.coralGradient),
        );
      case _KioskState.status:
        final reply = _statusReq?.workerReply;
        return _stage(
          _state,
          _resultCard(theme, Icons.fact_check, 'Ticket #$_ticketNo',
              (reply != null && reply.trim().isNotEmpty) ? reply : p.pending,
              gradient: AawaazColors.blueGradient),
        );
      case _KioskState.statusList:
        return _statusListView(theme, p);
    }
  }

  /// Wrap a state's content in a keyed pop-in so it animates on each change.
  Widget _stage(_KioskState key, Widget child) => PopIn(
        key: ValueKey(key),
        child: Padding(padding: const EdgeInsets.all(24), child: child),
      );

  Widget _resultCard(ThemeData theme, IconData icon, String title,
      String? subtitle,
      {bool big = false, Gradient gradient = AawaazColors.sunset}) {
    final scheme = theme.colorScheme;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          padding: EdgeInsets.all(big ? 26 : 22),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: gradient,
            boxShadow: [
              BoxShadow(
                color: gradient.colors.last.withValues(alpha: 0.35),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Icon(icon, size: big ? 72 : 60, color: Colors.white),
        ),
        const SizedBox(height: 24),
        Text(title,
            textAlign: TextAlign.center,
            style: theme.textTheme.displaySmall
                ?.copyWith(fontWeight: FontWeight.bold)),
        if (subtitle != null) ...[
          const SizedBox(height: 14),
          Text(subtitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge
                  ?.copyWith(color: scheme.outline)),
        ],
      ],
    );
  }

  Widget _confirmingCard(ThemeData theme, Prompts p) {
    final scheme = theme.colorScheme;
    final category = _category;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.hearing, size: 56, color: scheme.primary),
        const SizedBox(height: 20),
        Text('"$_understood"',
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.bold)),
        if (category != null) ...[
          const SizedBox(height: 16),
          Chip(
            avatar: Icon(categoryIcon(category.categoryKey), size: 18),
            label: Text(categoryLabel(category.categoryKey)),
          ),
        ],
        const SizedBox(height: 18),
        Text(p.confirmSuffix,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(color: scheme.outline)),
      ],
    );
  }

  Widget _listeningView(ThemeData theme, Prompts p) {
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            height: 120,
            child: Center(
              child: VoiceWave(
                level: _level,
                color: scheme.secondary,
                gradient: AawaazColors.coralGradient,
              ),
            ),
          ),
          const SizedBox(height: 28),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.mic, color: scheme.secondary),
              const SizedBox(width: 8),
              Text(p.listening,
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 10),
          Text(_listenHint.isEmpty ? p.ask : _listenHint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(color: scheme.outline)),
        ],
      ),
    );
  }

  Widget _thinkingView(ThemeData theme) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const SizedBox(
            width: 56, height: 56, child: CircularProgressIndicator(strokeWidth: 3)),
        const SizedBox(height: 20),
        Text('…',
            style: theme.textTheme.headlineMedium
                ?.copyWith(color: theme.colorScheme.outline)),
      ],
    );
  }

  /// The worker's own requests, read back after a face-based status check:
  /// a badge, a localized title, count chips, and a scrollable list of cards.
  Widget _statusListView(ThemeData theme, Prompts p) {
    final scheme = theme.colorScheme;
    final reqs = _statusList;
    final resolved = reqs.where((r) => r.status == QueryStatus.resolved).length;
    final pending = reqs.length - resolved;
    return PopIn(
      key: const ValueKey(_KioskState.statusList),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: AawaazColors.blueGradient,
                boxShadow: [
                  BoxShadow(
                    color: AawaazColors.blue.withValues(alpha: 0.3),
                    blurRadius: 22,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: const Icon(Icons.fact_check, size: 40, color: Colors.white),
            ),
            const SizedBox(height: 16),
            Text(p.myRequestsTitle,
                style: theme.textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                _countChip('${reqs.length}', 'Total', scheme.primary),
                if (resolved > 0)
                  _countChip('$resolved', 'Resolved',
                      statusColor(QueryStatus.resolved, scheme)),
                if (pending > 0)
                  _countChip(
                      '$pending', 'Pending', statusColor(QueryStatus.open, scheme)),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.only(top: 2, bottom: 8),
                itemCount: reqs.length,
                itemBuilder: (_, i) =>
                    _statusRow(theme, reqs[i], highlight: i == 0),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _countChip(String n, String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(n,
                style: TextStyle(
                    color: color, fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(width: 6),
            Text(label,
                style: TextStyle(
                    color: color, fontWeight: FontWeight.w600, fontSize: 12.5)),
          ],
        ),
      );

  Widget _statusRow(ThemeData theme, RequestDto r, {bool highlight = false}) {
    final scheme = theme.colorScheme;
    final sc = statusColor(r.status, scheme);
    final reply = r.workerReply;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: highlight ? scheme.primary : AawaazColors.line,
          width: highlight ? 1.5 : 1,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 44,
            width: 44,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.10),
              shape: BoxShape.circle,
            ),
            child: Icon(categoryIcon(r.categoryKey), color: scheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '#${r.id}  ${categoryLabel(r.categoryKey)}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 14.5),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    _miniStatus(r.status, sc),
                  ],
                ),
                const SizedBox(height: 4),
                Text(r.originalText,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: scheme.onSurface, fontSize: 14)),
                if (reply != null && reply.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.reply, size: 14, color: scheme.outline),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(reply,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: scheme.outline,
                                fontSize: 13,
                                fontStyle: FontStyle.italic)),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniStatus(QueryStatus s, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: c.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(statusIcon(s), size: 12, color: c),
            const SizedBox(width: 4),
            Text(statusLabel(s),
                style: TextStyle(
                    color: c, fontWeight: FontWeight.w600, fontSize: 11.5)),
          ],
        ),
      );

  Widget _scanningView(ThemeData theme) {
    final controller = _controller;
    final scheme = theme.colorScheme;
    // A large oval "put your face here" guide with the live preview inside.
    final size = MediaQuery.of(context).size;
    final ovalW = (size.width * 0.66).clamp(220.0, 320.0);
    final ovalH = ovalW * 1.25;
    final radius = BorderRadius.all(Radius.elliptical(ovalW / 2, ovalH / 2));
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Image.asset('assets/branding/aawaaz-logo.png',
            height: 90, fit: BoxFit.contain),
        const SizedBox(height: 28),
        if (controller != null && controller.value.isInitialized)
          ScanPulse(
            width: ovalW,
            height: ovalH,
            color: AawaazColors.coral,
            child: Container(
              width: ovalW,
              height: ovalH,
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                borderRadius: radius,
                gradient: AawaazColors.sunset,
                boxShadow: [
                  BoxShadow(
                    color: AawaazColors.coral.withValues(alpha: 0.25),
                    blurRadius: 30,
                    offset: const Offset(0, 14),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: radius,
                child: FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: controller.value.previewSize?.height ?? ovalW,
                    height: controller.value.previewSize?.width ?? ovalH,
                    child: CameraPreview(controller),
                  ),
                ),
              ),
            ),
          )
        else
          const SizedBox(
              height: 90, child: Center(child: CircularProgressIndicator())),
        const SizedBox(height: 28),
        Text('Look here to begin',
            style: theme.textTheme.titleLarge?.copyWith(color: scheme.outline)),
      ],
    );
  }
}
