import 'dart:async';
import 'dart:convert';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../constants.dart';
import '../data/api_client.dart';
import '../data/backend_service.dart';
import '../l10n/prompts.dart';
import '../models/api/user_dto.dart';
import '../services/voice_service.dart';
import 'manager_login_screen.dart';

/// Always-on worker kiosk (V6). The front camera scans continuously; when a
/// registered worker appears they are logged in by face (1:N) and greeted by
/// voice in their own language — no buttons.
///
/// V6-3 covers the face loop + greeting. The voice intent flow (listen →
/// classify → raise/status) is inserted at the [_KioskState.session] step in V6-4.
enum _KioskState { initializing, scanning, greeting, session, unavailable }

/// How often to attempt an identification while scanning.
const _scanInterval = Duration(milliseconds: 1500);

/// Quiet period after an unrecognised face so the prompt doesn't repeat each tick.
const _unknownCooldown = Duration(seconds: 6);

/// How long the (placeholder) session stays up before resetting to scanning.
const _sessionTimeout = Duration(seconds: 8);

class KioskScreen extends StatefulWidget {
  const KioskScreen({super.key});

  @override
  State<KioskScreen> createState() => _KioskScreenState();
}

class _KioskScreenState extends State<KioskScreen> with WidgetsBindingObserver {
  final _voice = VoiceService();

  CameraController? _controller;
  Timer? _scanTimer;
  Timer? _sessionTimer;

  _KioskState _state = _KioskState.initializing;
  bool _busy = false; // an identify attempt is in flight
  bool _paused = false; // camera handed to the manager flow
  DateTime _nextAllowed = DateTime.fromMillisecondsSinceEpoch(0);
  UserDto? _worker;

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
    _sessionTimer?.cancel();
    _voice.dispose();
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Release the camera when backgrounded; re-acquire when resumed.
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
    _scanTimer?.cancel();
    _scanTimer = null;
    _sessionTimer?.cancel();
    await _voice.stopSpeaking();
    final controller = _controller;
    _controller = null;
    await controller?.dispose();
    if (mounted) setState(() => _state = _KioskState.initializing);
  }

  // --- Scanning loop ------------------------------------------------------------------------

  void _startScanning() {
    setState(() {
      _state = _KioskState.scanning;
      _worker = null;
    });
    _scanTimer ??= Timer.periodic(_scanInterval, (_) => _tick());
  }

  Future<void> _tick() async {
    if (!mounted || _busy || _paused) return;
    if (_state != _KioskState.scanning) return;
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
      if (!mounted) return;
      await _onMatched(user);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 401) {
        // A face was read but matched no one — prompt once, then cool down.
        _nextAllowed = DateTime.now().add(_unknownCooldown);
        await _voice.speak(
          Prompts.forLanguage('en-IN').registerWithManager,
          'en-IN',
        );
      }
      // 400 (no clear face), 503 (service down), 0 (network) → keep scanning quietly.
    } catch (_) {
      // Transient camera/encode error — ignore and keep scanning.
    } finally {
      _busy = false;
    }
  }

  // --- Matched worker -----------------------------------------------------------------------

  Future<void> _onMatched(UserDto user) async {
    _sessionTimer?.cancel();
    setState(() {
      _worker = user;
      _state = _KioskState.greeting;
    });
    final p = Prompts.forLanguage(user.languageCode);
    await _voice.speak('Namaste ${user.name}. ${p.ask}', user.languageCode);
    if (!mounted || _state != _KioskState.greeting) return;
    // V6-4 inserts listen → classify → raise/status here. For now, show a brief
    // session and reset to scanning for the next person.
    setState(() => _state = _KioskState.session);
    _sessionTimer = Timer(_sessionTimeout, () {
      if (mounted) _startScanning();
    });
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
      case _KioskState.greeting:
      case _KioskState.session:
        final name = _worker?.name ?? '';
        final p = Prompts.forLanguage(_worker?.languageCode ?? 'en-IN');
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.verified_user, size: 96, color: theme.colorScheme.primary),
              const SizedBox(height: 24),
              Text('Namaste, $name',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.displaySmall
                      ?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: 16),
              Text(p.ask,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge
                      ?.copyWith(color: theme.colorScheme.outline)),
            ],
          ),
        );
      case _KioskState.scanning:
        return _scanningView(theme);
    }
  }

  Widget _scanningView(ThemeData theme) {
    final controller = _controller;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(AppConstants.appName,
            style: theme.textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 24),
        if (controller != null && controller.value.isInitialized)
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              width: 220,
              height: 280,
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: controller.value.previewSize?.height ?? 220,
                  height: controller.value.previewSize?.width ?? 280,
                  child: CameraPreview(controller),
                ),
              ),
            ),
          ),
        const SizedBox(height: 24),
        Text('Look at the camera',
            style: theme.textTheme.titleMedium
                ?.copyWith(color: theme.colorScheme.outline)),
      ],
    );
  }
}
