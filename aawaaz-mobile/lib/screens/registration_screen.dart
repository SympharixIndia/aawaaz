import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../constants.dart';
import '../data/api_client.dart';
import '../data/backend_service.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'face_capture_screen.dart';

/// New-worker registration: username + name + numeric PIN + profession + language.
/// Submits to the backend (`POST /api/workers`).
class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen({super.key});

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _name = TextEditingController();
  final _pin = TextEditingController();
  final _profession = TextEditingController();
  final _phoneCode = TextEditingController(text: '+91');
  final _phone = TextEditingController();
  String _languageCode = supportedLanguages.first.code;
  String? _photoBase64;
  bool _submitting = false;

  @override
  void dispose() {
    _username.dispose();
    _name.dispose();
    _pin.dispose();
    _profession.dispose();
    _phoneCode.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _captureFace() async {
    final photo = await Navigator.of(context).push<String>(
      MaterialPageRoute(
          builder: (_) => const FaceCaptureScreen(title: "Capture the worker's face")),
    );
    if (photo != null && photo.isNotEmpty) {
      setState(() => _photoBase64 = photo);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _submitting) return;
    setState(() => _submitting = true);

    final backend = context.read<BackendService>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    try {
      final worker = await backend.registerWorker(
        username: _username.text,
        name: _name.text,
        password: _pin.text,
        profession: _profession.text.trim().isEmpty ? null : _profession.text.trim(),
        languageCode: _languageCode,
        phoneCountryCode: _phoneCode.text.trim(),
        phoneNumber: _phone.text.trim(),
        photoBase64: _photoBase64,
      );
      if (!mounted) return;
      final idSuffix =
          worker.employeeId != null ? ' — ${worker.employeeId}' : '';
      messenger.showSnackBar(SnackBar(
          content: Text('Worker ${worker.name} registered$idSuffix.')));
      navigator.pop();
    } on ApiException catch (e) {
      if (!mounted) return;
      final msg = e.statusCode == 409
          ? 'That username is already taken.'
          : e.message;
      messenger.showSnackBar(SnackBar(content: Text(msg)));
      setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Register worker')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SectionLabel('Worker details',
                                icon: Icons.badge_outlined),
                            TextFormField(
                              controller: _name,
                              decoration: const InputDecoration(
                                labelText: 'Name',
                                helperText: "The worker's full name",
                                prefixIcon: Icon(Icons.person_outline),
                              ),
                              textInputAction: TextInputAction.next,
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? "Enter the worker's name"
                                  : null,
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _profession,
                              decoration: const InputDecoration(
                                labelText: 'Profession (optional)',
                                helperText: 'e.g. operator, helper',
                                prefixIcon: Icon(Icons.work_outline),
                              ),
                              textInputAction: TextInputAction.next,
                            ),
                            const SizedBox(height: 16),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 86,
                                  child: TextFormField(
                                    controller: _phoneCode,
                                    decoration:
                                        const InputDecoration(labelText: 'Code'),
                                    keyboardType: TextInputType.phone,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.allow(
                                          RegExp(r'[0-9+]')),
                                    ],
                                    validator: (v) => RegExp(r'^\+\d{1,3}$')
                                            .hasMatch(v?.trim() ?? '')
                                        ? null
                                        : '+91',
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextFormField(
                                    controller: _phone,
                                    decoration: const InputDecoration(
                                      labelText: 'Phone number',
                                      helperText: '10 digits',
                                      prefixIcon: Icon(Icons.phone_outlined),
                                    ),
                                    keyboardType: TextInputType.phone,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly
                                    ],
                                    validator: (v) => RegExp(r'^\d{10}$')
                                            .hasMatch(v?.trim() ?? '')
                                        ? null
                                        : 'Enter a 10-digit number',
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            DropdownButtonFormField<String>(
                              initialValue: _languageCode,
                              decoration: const InputDecoration(
                                labelText: 'Language',
                                prefixIcon: Icon(Icons.translate),
                              ),
                              items: [
                                for (final lang in supportedLanguages)
                                  DropdownMenuItem(
                                      value: lang.code,
                                      child: Text(lang.label)),
                              ],
                              onChanged: (v) =>
                                  setState(() => _languageCode = v!),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SectionLabel('Login credentials',
                                icon: Icons.lock_outline),
                            TextFormField(
                              controller: _username,
                              decoration: const InputDecoration(
                                labelText: 'Username',
                                helperText: 'Used to log in',
                                prefixIcon: Icon(Icons.alternate_email),
                              ),
                              textInputAction: TextInputAction.next,
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? 'Enter a username'
                                  : null,
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _pin,
                              decoration: const InputDecoration(
                                labelText: 'Numeric password (PIN)',
                                helperText: 'Digits only, at least 4',
                                prefixIcon: Icon(Icons.pin_outlined),
                              ),
                              keyboardType: TextInputType.number,
                              obscureText: true,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly
                              ],
                              validator: (v) {
                                final t = v?.trim() ?? '';
                                if (t.isEmpty) return 'Enter a numeric PIN';
                                if (t.length < 4) {
                                  return 'PIN must be at least 4 digits';
                                }
                                return null;
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _FaceCaptureTile(
                      captured: _photoBase64 != null,
                      onTap: _submitting ? null : _captureFace,
                    ),
                    const SizedBox(height: 24),
                    GradientButton(
                      label: 'Register worker',
                      icon: Icons.check_rounded,
                      loading: _submitting,
                      onPressed: _submitting ? null : _submit,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A tappable tile for capturing the worker's face — shows a clear captured
/// state so the manager knows face login is set up.
class _FaceCaptureTile extends StatelessWidget {
  final bool captured;
  final VoidCallback? onTap;
  const _FaceCaptureTile({required this.captured, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = captured ? scheme.primary : scheme.outline;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: captured
              ? scheme.primaryContainer.withValues(alpha: 0.5)
              : AawaazColors.fill,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: captured ? scheme.primary : AawaazColors.line,
            width: captured ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              height: 44,
              width: 44,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(
                captured ? Icons.check_circle : Icons.camera_alt_outlined,
                color: color,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    captured ? 'Face captured' : 'Capture face',
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    captured
                        ? 'Tap to retake the photo'
                        : 'Enables face login at the kiosk',
                    style: TextStyle(color: scheme.outline, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: scheme.outline),
          ],
        ),
      ),
    );
  }
}
