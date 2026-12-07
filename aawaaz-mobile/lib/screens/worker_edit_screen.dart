import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../constants.dart';
import '../data/api_client.dart';
import '../data/backend_service.dart';
import '../models/api/user_dto.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'face_capture_screen.dart';

/// Edit a worker's details, reset their PIN, re-capture their face, or deactivate
/// them (soft-delete). Fields are pre-filled from [worker]; a blank PIN / skipped
/// re-capture leaves those unchanged.
class WorkerEditScreen extends StatefulWidget {
  final UserDto worker;
  const WorkerEditScreen({super.key, required this.worker});

  @override
  State<WorkerEditScreen> createState() => _WorkerEditScreenState();
}

class _WorkerEditScreenState extends State<WorkerEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _username =
      TextEditingController(text: widget.worker.username);
  late final TextEditingController _name =
      TextEditingController(text: widget.worker.name);
  late final TextEditingController _profession =
      TextEditingController(text: widget.worker.profession ?? '');
  late final TextEditingController _phoneCode =
      TextEditingController(text: widget.worker.phoneCountryCode ?? '+91');
  late final TextEditingController _phone =
      TextEditingController(text: widget.worker.phoneNumber ?? '');
  final _pin = TextEditingController();
  late String _languageCode = widget.worker.languageCode;
  String? _photoBase64; // set only if the manager re-captures the face
  bool _saving = false;

  @override
  void dispose() {
    _username.dispose();
    _name.dispose();
    _profession.dispose();
    _phoneCode.dispose();
    _phone.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _captureFace() async {
    final photo = await Navigator.of(context).push<String>(
      MaterialPageRoute(
          builder: (_) => const FaceCaptureScreen(title: "Re-capture the worker's face")),
    );
    if (photo != null && photo.isNotEmpty) {
      setState(() => _photoBase64 = photo);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _saving) return;
    setState(() => _saving = true);

    final backend = context.read<BackendService>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final updated = await backend.updateWorker(
        widget.worker.id,
        name: _name.text.trim(),
        profession: _profession.text.trim(),
        languageCode: _languageCode,
        phoneCountryCode: _phoneCode.text.trim(),
        phoneNumber: _phone.text.trim(),
        username: _username.text.trim(),
        password: _pin.text.trim().isEmpty ? null : _pin.text.trim(),
        photoBase64: _photoBase64,
      );
      if (!mounted) return;
      messenger.showSnackBar(
          SnackBar(content: Text('${updated.name} updated.')));
      navigator.pop();
    } on ApiException catch (e) {
      if (!mounted) return;
      final msg = e.statusCode == 409
          ? 'That username is already taken.'
          : e.message;
      messenger.showSnackBar(SnackBar(content: Text(msg)));
      setState(() => _saving = false);
    }
  }

  Future<void> _deactivate() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Deactivate worker?'),
        content: Text(
            '${widget.worker.name} will no longer be able to log in or use the kiosk. '
            'Their request history is kept. This can only be undone by an admin.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Deactivate'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    final backend = context.read<BackendService>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await backend.deleteWorker(widget.worker.id);
      if (!mounted) return;
      messenger.showSnackBar(
          SnackBar(content: Text('${widget.worker.name} deactivated.')));
      navigator.pop();
    } on ApiException catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Edit worker')),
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
                    if (widget.worker.employeeId != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          children: [
                            Icon(Icons.badge_outlined,
                                size: 18, color: scheme.primary),
                            const SizedBox(width: 8),
                            Text(widget.worker.employeeId!,
                                style: TextStyle(
                                    color: scheme.primary,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.5)),
                          ],
                        ),
                      ),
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
                            const SectionLabel('Login & security',
                                icon: Icons.lock_outline),
                            TextFormField(
                              controller: _username,
                              decoration: const InputDecoration(
                                labelText: 'Username',
                                prefixIcon: Icon(Icons.alternate_email),
                              ),
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? 'Enter a username'
                                  : null,
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _pin,
                              decoration: const InputDecoration(
                                labelText: 'Reset PIN',
                                helperText: 'Leave blank to keep the current PIN',
                                prefixIcon: Icon(Icons.pin_outlined),
                              ),
                              keyboardType: TextInputType.number,
                              obscureText: true,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly
                              ],
                              validator: (v) {
                                final t = v?.trim() ?? '';
                                if (t.isNotEmpty && t.length < 4) {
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
                    _FaceRecaptureTile(
                      recaptured: _photoBase64 != null,
                      onTap: _saving ? null : _captureFace,
                    ),
                    const SizedBox(height: 24),
                    GradientButton(
                      label: 'Save changes',
                      icon: Icons.check_rounded,
                      loading: _saving,
                      onPressed: _saving ? null : _save,
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _saving ? null : _deactivate,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: scheme.error,
                        side: BorderSide(color: scheme.error),
                      ),
                      icon: const Icon(Icons.person_off_outlined),
                      label: const Text('Deactivate worker'),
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

/// Optional face re-capture tile — mirrors the registration tile's captured state.
class _FaceRecaptureTile extends StatelessWidget {
  final bool recaptured;
  final VoidCallback? onTap;
  const _FaceRecaptureTile({required this.recaptured, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = recaptured ? scheme.primary : scheme.outline;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: recaptured
              ? scheme.primaryContainer.withValues(alpha: 0.5)
              : AawaazColors.fill,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: recaptured ? scheme.primary : AawaazColors.line,
            width: recaptured ? 1.5 : 1,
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
                recaptured ? Icons.check_circle : Icons.camera_alt_outlined,
                color: color,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    recaptured ? 'New face captured' : 'Re-capture face',
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    recaptured
                        ? 'Tap to retake'
                        : 'Optional — leave to keep the current face',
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
