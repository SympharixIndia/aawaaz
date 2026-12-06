import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../constants.dart';
import '../data/api_client.dart';
import '../data/backend_service.dart';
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
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _username,
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    helperText: 'Used to log in',
                    border: OutlineInputBorder(),
                  ),
                  textInputAction: TextInputAction.next,
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Enter a username' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    helperText: "The worker's full name",
                    border: OutlineInputBorder(),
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
                    border: OutlineInputBorder(),
                  ),
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 92,
                      child: TextFormField(
                        controller: _phoneCode,
                        decoration: const InputDecoration(
                          labelText: 'Code',
                          border: OutlineInputBorder(),
                        ),
                        keyboardType: TextInputType.phone,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9+]')),
                        ],
                        validator: (v) =>
                            RegExp(r'^\+\d{1,3}$').hasMatch(v?.trim() ?? '')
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
                          border: OutlineInputBorder(),
                        ),
                        keyboardType: TextInputType.phone,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        validator: (v) =>
                            RegExp(r'^\d{10}$').hasMatch(v?.trim() ?? '')
                                ? null
                                : 'Enter a 10-digit number',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _pin,
                  decoration: const InputDecoration(
                    labelText: 'Numeric password (PIN)',
                    helperText: 'Digits only, at least 4',
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: TextInputType.number,
                  obscureText: true,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  validator: (v) {
                    final t = v?.trim() ?? '';
                    if (t.isEmpty) return 'Enter a numeric PIN';
                    if (t.length < 4) return 'PIN must be at least 4 digits';
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _languageCode,
                  decoration: const InputDecoration(
                    labelText: 'Language',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final lang in supportedLanguages)
                      DropdownMenuItem(value: lang.code, child: Text(lang.label)),
                  ],
                  onChanged: (v) => setState(() => _languageCode = v!),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: _submitting ? null : _captureFace,
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52)),
                  icon: Icon(_photoBase64 == null
                      ? Icons.camera_alt
                      : Icons.check_circle),
                  label: Text(_photoBase64 == null
                      ? 'Capture face (for face login)'
                      : 'Face captured — tap to retake'),
                ),
                const SizedBox(height: 32),
                FilledButton(
                  onPressed: _submitting ? null : _submit,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                  ),
                  child: _submitting
                      ? const SizedBox(
                          height: 24,
                          width: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Register', style: TextStyle(fontSize: 18)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
