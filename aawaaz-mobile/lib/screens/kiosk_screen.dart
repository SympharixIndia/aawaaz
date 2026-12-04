import 'dart:async';
import 'dart:convert';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../constants.dart';
import '../data/api_client.dart';
import '../data/backend_service.dart';
import '../l10n/prompts.dart';
import '../models/api/request_dto.dart';
import '../models/api/user_dto.dart';
import '../services/categorizer.dart';
import '../services/spoken_number.dart';
import '../services/voice_service.dart';
import '../ui/formatting.dart';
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
}

const _scanInterval = Duration(milliseconds: 1500);
const _unknownCooldown = Duration(seconds: 6);
const _resultLinger = Duration(seconds: 6); // show a result before scanning again

class KioskScreen extends StatefulWidget {
  const KioskScreen({super.key});

  @override
  State<KioskScreen> createState() => _KioskScreenState();
}

class _KioskScreenState extends State<KioskScreen> with WidgetsBindingObserver {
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scanTimer?.cancel();
    _resetTimer?.cancel();
    _voice.dispose();
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) {
      _teardownCamera();
    } else if (state == AppLifecycleState.resumed && !_paused) {
      _initCamera();
    }
  }

  // --- Camera lifecycle ---------------------------------------------------------------------

  Future<void> _initCamera() async {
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
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _controller = controller);
      _startScanning();
    } catch (_) {
      if (!mounted) return;
      setState(() => _state = _KioskState.unavailable);
    }
  }

  Future<void> _teardownCamera() async {
    _sessionToken++;
    _scanTimer?.cancel();
    _scanTimer = null;
    _resetTimer?.cancel();
    await _voice.stopSpeaking();
    await _voice.stopListening();
    final controller = _controller;
    _controller = null;
    await controller?.dispose();
    if (mounted) setState(() => _state = _KioskState.initializing);
  }

  // --- Scanning loop ------------------------------------------------------------------------

  void _startScanning() {
    _sessionToken++;
    _resetTimer?.cancel();
    setState(() {
      _state = _KioskState.scanning;
      _worker = null;
      _understood = '';
      _category = null;
      _ticketNo = null;
      _statusReq = null;
    });
    _scanTimer ??= Timer.periodic(_scanInterval, (_) => _tick());
  }

  /// True only when the kiosk is actively scanning (not paused / in a session).
  bool _scanningNow() =>
      mounted && !_paused && _state == _KioskState.scanning;

  Future<void> _tick() async {
    if (!_scanningNow() || _busy) return;
    if (DateTime.now().isBefore(_nextAllowed)) return;
    await _attemptIdentify();
  }

  Future<void> _attemptIdentify() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final backend = context.read<BackendService>();
    _busy = true;
    try {
      final shot = await controller.takePicture();
      final bytes = await shot.readAsBytes();
      final user = await backend.faceLogin(base64Encode(bytes));
      // Bail if we left scanning while this attempt was in flight (e.g. the
      // manager flow opened) — otherwise it would greet/speak in the background.
      if (!_scanningNow()) return;
      _runSession(user); // fire-and-forget; guarded by a session token
    } on ApiException catch (e) {
      if (!_scanningNow()) return;
      if (e.statusCode == 401) {
        _nextAllowed = DateTime.now().add(_unknownCooldown);
        await _voice.speak(
            Prompts.forLanguage('en-IN').registerWithManager, 'en-IN');
      }
      // 400 (no clear face), 503, network → keep scanning quietly.
    } catch (_) {
      // Transient camera/encode error — ignore.
    } finally {
      _busy = false;
    }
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
      await _voice.speak('Namaste ${worker.name}. ${p.ask}', lang);
      if (!_alive(token)) return;

      setStateIfAlive(token, () => _state = _KioskState.listening);
      var said = await _listenOrRetry(token, lang, p);
      if (!_alive(token)) return;
      if (said.isEmpty) return; // noInput already spoken inside the helper

      setStateIfAlive(token, () => _state = _KioskState.thinking);
      var intent = await _classify(backend, said, lang);
      if (!_alive(token)) return;

      // Unclear → ask once what they want, re-listen, and re-classify.
      if (intent.intent == 'UNKNOWN') {
        await _voice.speak(p.clarify, lang);
        if (!_alive(token)) return;
        setStateIfAlive(token, () => _state = _KioskState.listening);
        final retry = await _listenOrRetry(token, lang, p);
        if (!_alive(token)) return;
        if (retry.isEmpty) return;
        said = retry;
        setStateIfAlive(token, () => _state = _KioskState.thinking);
        intent = await _classify(backend, said, lang);
        if (!_alive(token)) return;
      }

      if (intent.intent == 'CHECK_STATUS') {
        await _handleStatus(token, backend, worker, p, intent.ticketNumber);
      } else {
        final text = (intent.requestText != null && intent.requestText!.trim().isNotEmpty)
            ? intent.requestText!.trim()
            : said;
        await _handleRaise(token, backend, worker, p, text);
      }
    } catch (_) {
      // Network/STT hiccup — fall through to reset.
    } finally {
      if (_alive(token)) _scheduleReset();
    }
  }

  /// Listen once; on silence, re-prompt and listen a second time. May return ''.
  Future<String> _listenOrRetry(int token, String lang, Prompts p) async {
    var said = (await _voice.listenOnce(languageCode: lang)).trim();
    if (said.isEmpty && _alive(token)) {
      await _voice.speak(p.noInput, lang);
      if (!_alive(token)) return '';
      setStateIfAlive(token, () => _state = _KioskState.listening);
      said = (await _voice.listenOnce(languageCode: lang)).trim();
    }
    return said;
  }

  /// Classify via the backend; on any failure treat it as a new request.
  Future<({String intent, int? ticketNumber, String? requestText})> _classify(
      BackendService backend, String text, String lang) async {
    try {
      return await backend.classifyIntent(text, lang);
    } catch (_) {
      return (intent: 'RAISE_REQUEST', ticketNumber: null, requestText: text);
    }
  }

  Future<void> _handleRaise(int token, BackendService backend, UserDto worker,
      Prompts p, String initialText) async {
    var text = initialText;
    while (_alive(token)) {
      final result = Categorizer.categorize(text);
      setStateIfAlive(token, () {
        _understood = text;
        _category = result;
        _state = _KioskState.confirming;
      });
      await _voice.speak(p.confirm(text), worker.languageCode);
      if (!_alive(token)) return;

      setStateIfAlive(token, () => _state = _KioskState.listening);
      final answer = await _voice.listenOnce(languageCode: worker.languageCode);
      if (!_alive(token)) return;

      if (_isYes(answer)) {
        setStateIfAlive(token, () => _state = _KioskState.thinking);
        final req = await backend.createRequest(
          workerId: worker.id,
          originalText: text,
          originalLanguage: worker.languageCode,
          categoryKey: result.categoryKey,
          urgency: result.urgency,
        );
        if (!_alive(token)) return;
        setStateIfAlive(token, () {
          _ticketNo = req.id;
          _state = _KioskState.done;
        });
        await _voice.speak(p.acknowledge(req.id), worker.languageCode);
        if (_alive(token)) await _voice.speak(p.closing, worker.languageCode);
        return;
      }

      // "No" or unclear → ask again, then loop with the fresh utterance.
      await _voice.speak(p.retry, worker.languageCode);
      if (!_alive(token)) return;
      setStateIfAlive(token, () => _state = _KioskState.listening);
      final again = (await _voice.listenOnce(languageCode: worker.languageCode)).trim();
      if (!_alive(token)) return;
      if (again.isEmpty) {
        await _voice.speak(p.noInput, worker.languageCode);
        return;
      }
      text = again;
    }
  }

  Future<void> _handleStatus(int token, BackendService backend, UserDto worker,
      Prompts p, int? ticketNumber) async {
    var id = ticketNumber;
    if (id == null) {
      setStateIfAlive(token, () => _state = _KioskState.listening);
      await _voice.speak(p.ticketPrompt, worker.languageCode);
      if (!_alive(token)) return;
      final said = await _voice.listenOnce(languageCode: worker.languageCode);
      if (!_alive(token)) return;
      id = parseSpokenTicket(said);
    }
    if (id == null) {
      await _voice.speak(p.noInput, worker.languageCode);
      return;
    }
    setStateIfAlive(token, () => _state = _KioskState.thinking);
    try {
      final req = await backend.requestByTicket(id);
      if (!_alive(token)) return;
      setStateIfAlive(token, () {
        _statusReq = req;
        _ticketNo = req.id;
        _state = _KioskState.status;
      });
      await _voice.speak(p.statusSpeech(req.workerReply), worker.languageCode);
      if (_alive(token)) await _voice.speak(p.closing, worker.languageCode);
    } on ApiException catch (e) {
      if (!_alive(token)) return;
      await _voice.speak(
          e.statusCode == 404 ? p.noSuchTicket : p.noInput, worker.languageCode);
    }
  }

  void _scheduleReset() {
    _resetTimer?.cancel();
    _resetTimer = Timer(_resultLinger, () {
      if (mounted && !_paused) _startScanning();
    });
  }

  void setStateIfAlive(int token, VoidCallback fn) {
    if (_alive(token)) setState(fn);
  }

  /// Minimal yes detector across hi/bn/en (no → anything not clearly yes).
  bool _isYes(String text) {
    final t = text.toLowerCase();
    const yes = [
      'yes', 'yeah', 'yep', 'correct', 'right', 'ok',
      'haan', 'haa', 'sahi', 'theek', // romanised Hindi
      'হ্যাঁ', 'হ্যা', 'ঠিক', // Bengali
      'हाँ', 'हां', 'जी', 'ठीक', // Devanagari
    ];
    return yes.any(t.contains);
  }

  // --- Manager hand-off (releases the camera for registration's own capture) ----------------

  Future<void> _openManager() async {
    _paused = true;
    await _teardownCamera();
    if (!mounted) return;
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const ManagerLoginScreen()));
    _paused = false;
    if (mounted) await _initCamera();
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
        return _centered(theme, Icons.verified_user,
            'Namaste, ${_worker?.name ?? ''}', p.ask);
      case _KioskState.listening:
        return _centered(theme, Icons.graphic_eq, 'Listening…', null,
            spin: false);
      case _KioskState.thinking:
        return const CircularProgressIndicator();
      case _KioskState.confirming:
        return _confirmingView(theme, p);
      case _KioskState.done:
        return _centered(theme, Icons.check_circle, 'Ticket #$_ticketNo',
            'Request filed');
      case _KioskState.status:
        final reply = _statusReq?.workerReply;
        return _centered(
          theme,
          Icons.fact_check,
          'Ticket #$_ticketNo',
          (reply != null && reply.trim().isNotEmpty) ? reply : p.pending,
        );
    }
  }

  Widget _centered(ThemeData theme, IconData icon, String title, String? subtitle,
      {bool spin = false}) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 96, color: theme.colorScheme.primary),
          const SizedBox(height: 24),
          Text(title,
              textAlign: TextAlign.center,
              style: theme.textTheme.displaySmall
                  ?.copyWith(fontWeight: FontWeight.bold)),
          if (subtitle != null) ...[
            const SizedBox(height: 16),
            Text(subtitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge
                    ?.copyWith(color: theme.colorScheme.outline)),
          ],
        ],
      ),
    );
  }

  Widget _confirmingView(ThemeData theme, Prompts p) {
    final category = _category;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.help_outline, size: 96, color: theme.colorScheme.primary),
          const SizedBox(height: 24),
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
          const SizedBox(height: 16),
          Text(p.confirmSuffix,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge
                  ?.copyWith(color: theme.colorScheme.outline)),
        ],
      ),
    );
  }

  Widget _scanningView(ThemeData theme) {
    final controller = _controller;
    // A large oval "put your face here" guide with the live preview inside.
    final size = MediaQuery.of(context).size;
    final ovalW = (size.width * 0.7).clamp(220.0, 340.0);
    final ovalH = ovalW * 1.25;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(AppConstants.appName,
            style: theme.textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 28),
        if (controller != null && controller.value.isInitialized)
          Container(
            width: ovalW,
            height: ovalH,
            decoration: BoxDecoration(
              shape: BoxShape.rectangle,
              borderRadius: BorderRadius.all(Radius.elliptical(ovalW / 2, ovalH / 2)),
              border: Border.all(color: theme.colorScheme.primary, width: 4),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.all(Radius.elliptical(ovalW / 2, ovalH / 2)),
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
        const SizedBox(height: 28),
        Text('Look here to begin',
            style: theme.textTheme.titleLarge
                ?.copyWith(color: theme.colorScheme.outline)),
      ],
    );
  }
}
