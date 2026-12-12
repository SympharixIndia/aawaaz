import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/api_client.dart';
import '../data/backend_service.dart';
import '../models/api/request_dto.dart';
import '../models/query.dart';
import '../services/speech_input.dart';
import '../services/voice_service.dart';
import '../ui/formatting.dart';
import '../ui/kiosk_visuals.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'category_priorities_screen.dart';
import 'worker_list_screen.dart';

/// Dashboard status filter. Pending = open + in-progress (not resolved).
enum _Filter { all, pending, resolved }

/// Manager dashboard: the selected day's requests (backend-sorted by priority),
/// with per-request comment + status editing.
class ManagerDashboardScreen extends StatefulWidget {
  const ManagerDashboardScreen({super.key});

  @override
  State<ManagerDashboardScreen> createState() => _ManagerDashboardScreenState();
}

class _ManagerDashboardScreenState extends State<ManagerDashboardScreen> {
  late BackendService _backend;
  DateTime _date = DateTime.now();

  bool _loading = true;
  String? _error;
  List<RequestDto> _items = [];
  _Filter _filter = _Filter.all;
  String? _categoryFilter; // null = all categories
  bool _started = false;

  /// Category display order (safety/health first), used for the filter chips.
  static const List<String> _categoryOrder = [
    'safety', 'health', 'early_exit', 'leave', 'advance', 'other',
  ];

  bool _matchesStatus(RequestDto r, _Filter f) => switch (f) {
        _Filter.all => true,
        _Filter.pending => r.status != QueryStatus.resolved,
        _Filter.resolved => r.status == QueryStatus.resolved,
      };

  bool _matchesCategory(RequestDto r) =>
      _categoryFilter == null || r.categoryKey == _categoryFilter;

  /// Status count within the current category filter (so the two filters agree).
  int _countFor(_Filter f) =>
      _items.where((r) => _matchesStatus(r, f) && _matchesCategory(r)).length;

  /// Category count within the current status filter (null key = all categories).
  int _categoryCount(String? key) => _items
      .where((r) =>
          _matchesStatus(r, _filter) && (key == null || r.categoryKey == key))
      .length;

  /// Categories actually present in the day's data, in priority order.
  List<String> get _presentCategories {
    final present = _items.map((r) => r.categoryKey).toSet();
    return _categoryOrder.where(present.contains).toList();
  }

  List<RequestDto> get _filtered => _items
      .where((r) => _matchesStatus(r, _filter) && _matchesCategory(r))
      .toList();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _backend = context.read<BackendService>();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await _backend.listRequests(date: _date);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2024),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked != null) {
      _date = picked;
      _categoryFilter = null; // a new day may not have the same categories
      _load();
    }
  }

  static const _xlsxMime =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  /// Pick a from/to range (default = the selected day), download the .xlsx from the
  /// backend, and hand it to the OS share sheet (email / WhatsApp / save).
  Future<void> _export() async {
    final range = await showDateRangePicker(
      context: context,
      initialDateRange: DateTimeRange(start: _date, end: _date),
      firstDate: DateTime(2024),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (range == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(const SnackBar(content: Text('Preparing Excel…')));
    try {
      final bytes =
          await _backend.exportRequestsXlsx(from: range.start, to: range.end);
      final name = 'aawaaz-${_ymd(range.start)}_${_ymd(range.end)}.xlsx';
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$name');
      await file.writeAsBytes(bytes);
      if (!mounted) return;
      await Share.shareXFiles(
        [XFile(file.path, mimeType: _xlsxMime, name: name)],
        subject: 'Aawaaz export',
      );
    } on ApiException catch (e) {
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(const SnackBar(content: Text('Could not export.')));
      }
    }
  }

  static String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Manager dashboard'),
        actions: [
          IconButton(
            tooltip: 'Manage workers',
            icon: const Icon(Icons.people_alt_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const WorkerListScreen())),
          ),
          IconButton(
            tooltip: 'Export to Excel',
            icon: const Icon(Icons.file_download_outlined),
            onPressed: _export,
          ),
          IconButton(
            tooltip: 'Pick date',
            icon: const Icon(Icons.calendar_today),
            onPressed: _pickDate,
          ),
          IconButton(
            tooltip: 'Category priorities',
            icon: const Icon(Icons.tune),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const CategoryPrioritiesScreen())),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              children: [
                Text(
                  '${dateGroupLabel(_date)}  ·  ${_items.length} ${_items.length == 1 ? 'request' : 'requests'}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Spacer(),
                IconButton(
                    onPressed: _loading ? null : _load,
                    icon: const Icon(Icons.refresh)),
              ],
            ),
          ),
          if (!_loading && _error == null) _buildFilters(context),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildFilters(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    Widget statusPill(_Filter f, String label) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: _FilterChip(
            label: '$label  ${_countFor(f)}',
            selected: _filter == f,
            color: scheme.primary,
            onTap: () => setState(() => _filter = f),
          ),
        );

    Widget categoryPill(String? key, String label, IconData? icon) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: _FilterChip(
            label: '$label  ${_categoryCount(key)}',
            icon: icon,
            selected: _categoryFilter == key,
            color: scheme.tertiary,
            onTap: () => setState(() => _categoryFilter = key),
          ),
        );

    final categories = _presentCategories;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Status
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              statusPill(_Filter.all, 'All'),
              statusPill(_Filter.pending, 'Pending'),
              statusPill(_Filter.resolved, 'Resolved'),
            ]),
          ),
          // Category
          if (categories.isNotEmpty) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                categoryPill(null, 'All', null),
                for (final c in categories)
                  categoryPill(c, categoryLabel(c), categoryIcon(c)),
              ]),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return _ErrorView(message: _error!, onRetry: _load);
    }
    final items = _filtered;
    if (items.isEmpty) {
      final filtered = _filter != _Filter.all || _categoryFilter != null;
      final msg = filtered
          ? 'No requests match these filters.'
          : 'No requests for this day.';
      final scheme = Theme.of(context).colorScheme;
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(children: [
          const SizedBox(height: 160),
          Icon(Icons.inbox_outlined, size: 56, color: scheme.outline),
          const SizedBox(height: 12),
          Center(child: Text(msg, style: TextStyle(color: scheme.outline))),
        ]),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: items.length,
        itemBuilder: (context, i) => _RequestCard(
          request: items[i],
          onEdit: () => _editComment(items[i]),
        ),
      ),
    );
  }

  Future<void> _editComment(RequestDto r) async {
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _CommentSheet(request: r, backend: _backend),
    );
    // Always refresh after the sheet closes so an edit is reflected immediately.
    await _load();
  }
}

class _RequestCard extends StatelessWidget {
  final RequestDto request;
  final VoidCallback onEdit;
  const _RequestCard({required this.request, required this.onEdit});

  /// "EMP0007   ·   +91 9876543210" — whichever parts are present.
  String _who(RequestDto r) => [
        if (r.workerEmployeeId != null) r.workerEmployeeId!,
        if (r.workerPhoneNumber != null)
          '${r.workerPhoneCountryCode ?? ''} ${r.workerPhoneNumber}'.trim(),
      ].join('   ·   ');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = (request.translatedText?.isNotEmpty ?? false)
        ? request.translatedText!
        : request.originalText;
    final uColor = urgencyColor(request.urgency, scheme);

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: InkWell(
        onTap: onEdit,
        child: Container(
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: uColor, width: 6)),
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Ticket + worker ... status pill
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '#${request.id}  ${request.workerName ?? 'Worker #${request.workerId}'}',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        if (_who(request).isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(_who(request),
                              style: TextStyle(
                                  color: scheme.outline, fontSize: 12.5)),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _StatusPill(status: request.status),
                ],
              ),
              const SizedBox(height: 10),
              // Category · urgency · time
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Chip(
                    avatar: Icon(categoryIcon(request.categoryKey), size: 18),
                    label: Text(categoryLabel(request.categoryKey)),
                    visualDensity: VisualDensity.compact,
                  ),
                  Chip(
                    label: Text(urgencyLabel(request.urgency)),
                    visualDensity: VisualDensity.compact,
                    side: BorderSide(color: uColor),
                    labelStyle: TextStyle(color: uColor),
                    backgroundColor: Colors.transparent,
                  ),
                  if (request.createdAt != null)
                    Text(timeLabel(request.createdAt!.toLocal()),
                        style: TextStyle(color: scheme.outline, fontSize: 12)),
                ],
              ),
              const SizedBox(height: 10),
              Text(text, style: const TextStyle(fontSize: 15)),
              if (request.managerComment?.isNotEmpty ?? false) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.reply, size: 16, color: scheme.primary),
                      const SizedBox(width: 8),
                      Expanded(child: Text(request.managerComment!)),
                    ],
                  ),
                ),
              ],
              if (request.notifiedAt != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.phone_in_talk, size: 14, color: scheme.primary),
                    const SizedBox(width: 6),
                    Text('Worker called',
                        style: TextStyle(
                            color: scheme.primary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600)),
                  ],
                ),
              ],
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_note, size: 20),
                  label: const Text('Reply / update'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A rounded, tappable filter pill (optionally with a leading icon). Selected =
/// filled with [color]; unselected = light fill with the accent used for the icon.
class _FilterChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  const _FilterChip({
    required this.label,
    this.icon,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(30),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? color : AawaazColors.fill,
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: selected ? color : AawaazColors.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon,
                    size: 16, color: selected ? Colors.white : color),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  color: selected ? Colors.white : scheme.onSurface,
                  fontWeight: FontWeight.w600,
                  fontSize: 13.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small coloured pill showing a request's status at a glance.
class _StatusPill extends StatelessWidget {
  final QueryStatus status;
  const _StatusPill({required this.status});

  @override
  Widget build(BuildContext context) {
    final c = statusColor(status, Theme.of(context).colorScheme);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(statusIcon(status), size: 15, color: c),
          const SizedBox(width: 5),
          Text(statusLabel(status),
              style: TextStyle(
                  color: c, fontWeight: FontWeight.w600, fontSize: 12.5)),
        ],
      ),
    );
  }
}

class _CommentSheet extends StatefulWidget {
  final RequestDto request;
  final BackendService backend;
  const _CommentSheet({required this.request, required this.backend});

  @override
  State<_CommentSheet> createState() => _CommentSheetState();
}

class _CommentSheetState extends State<_CommentSheet> {
  late final TextEditingController _comment =
      TextEditingController(text: widget.request.managerComment ?? '');
  late QueryStatus _status = widget.request.status;
  bool _saving = false;
  String? _error;

  // Voice dictation (English): speak the decision → transcript → parse into comment + status.
  final _voice = VoiceService();
  late final SpeechInput _speech = SpeechInput(_voice, widget.backend);
  final ValueNotifier<double> _level = ValueNotifier(0);
  bool _listening = false; // mic open
  bool _parsing = false; // transcript → /api/disposition
  String? _voiceNote; // "Filled from your voice · status set to …"

  bool get _busy => _saving || _listening || _parsing;

  @override
  void dispose() {
    _comment.dispose();
    _voice.dispose();
    _level.dispose();
    super.dispose();
  }

  Future<void> _dictate() async {
    if (_busy) return;
    setState(() {
      _listening = true;
      _voiceNote = null;
      _error = null;
    });
    final text = await _speech.listen(
      lang: 'en-IN',
      onLevel: (l) => _level.value = l,
    );
    if (!mounted) return;
    _level.value = 0;
    setState(() => _listening = false);
    if (text.isEmpty) {
      setState(() => _voiceNote = "Didn't catch that — please try again.");
      return;
    }
    setState(() => _parsing = true);
    try {
      final d = await widget.backend.parseDisposition(text);
      if (!mounted) return;
      setState(() {
        _comment.text = d.comment.isNotEmpty ? d.comment : text;
        if (d.status != null) _status = d.status!;
        _voiceNote = d.status != null
            ? 'Filled from your voice · status set to ${statusLabel(d.status!)}'
            : 'Filled from your voice';
        _parsing = false;
      });
    } on ApiException catch (_) {
      // Parser unavailable → just drop the transcript into the field to edit.
      if (!mounted) return;
      setState(() {
        _comment.text = text;
        _voiceNote = 'Filled from your voice';
        _parsing = false;
      });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    try {
      await widget.backend.updateRequest(
        widget.request.id,
        status: _status,
        managerComment: _comment.text.trim().isEmpty ? null : _comment.text.trim(),
      );
      if (!mounted) return;
      navigator.pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 44,
              height: 5,
              margin: const EdgeInsets.only(bottom: 18),
              decoration: BoxDecoration(
                color: AawaazColors.line,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
          Text('Reply to #${widget.request.id}',
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          TextField(
            controller: _comment,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Comment (played back to the worker)',
            ),
          ),
          const SizedBox(height: 12),
          _voiceControl(scheme),
          if (_voiceNote != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.auto_awesome, size: 14, color: scheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(_voiceNote!,
                      style: TextStyle(
                          color: scheme.primary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          Text('Status',
              style: TextStyle(
                  color: scheme.outline,
                  fontWeight: FontWeight.w600,
                  fontSize: 13)),
          const SizedBox(height: 8),
          SegmentedButton<QueryStatus>(
            segments: [
              for (final s in QueryStatus.values)
                ButtonSegment(value: s, label: Text(statusLabel(s))),
            ],
            selected: {_status},
            onSelectionChanged: (set) => setState(() => _status = set.first),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: scheme.error)),
          ],
          const SizedBox(height: 20),
          GradientButton(
            label: 'Save reply',
            icon: Icons.send_rounded,
            loading: _saving,
            onPressed: _busy ? null : _save,
          ),
        ],
      ),
    );
  }

  Widget _voiceControl(ColorScheme scheme) {
    if (_listening) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
        decoration: BoxDecoration(
          color: scheme.secondaryContainer.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(Icons.mic, color: scheme.secondary),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 40,
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: VoiceWave(
                    level: _level,
                    color: scheme.secondary,
                    gradient: AawaazColors.coralGradient,
                    bars: 7,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text('Listening…',
                style: TextStyle(
                    color: scheme.outline, fontWeight: FontWeight.w600)),
          ],
        ),
      );
    }
    if (_parsing) {
      return Row(
        children: [
          const SizedBox(
              width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 12),
          Text('Understanding…', style: TextStyle(color: scheme.outline)),
        ],
      );
    }
    return OutlinedButton.icon(
      onPressed: _busy ? null : _dictate,
      icon: const Icon(Icons.mic_none),
      label: const Text('Speak reply (English)'),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off, size: 48),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
