import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../constants.dart';
import '../data/api_client.dart';
import '../data/backend_service.dart';
import '../models/api/user_dto.dart';
import '../ui/theme.dart';
import 'worker_edit_screen.dart';

/// Manager view of the registered workers — searchable, tap a worker to edit or
/// deactivate them. Reached from the dashboard's "Manage workers" action.
class WorkerListScreen extends StatefulWidget {
  const WorkerListScreen({super.key});

  @override
  State<WorkerListScreen> createState() => _WorkerListScreenState();
}

class _WorkerListScreenState extends State<WorkerListScreen> {
  late BackendService _backend;
  bool _loading = true;
  bool _started = false;
  String? _error;
  List<UserDto> _workers = [];
  String _query = '';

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
      final workers = await _backend.listWorkers();
      if (!mounted) return;
      setState(() {
        _workers = workers;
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

  List<UserDto> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _workers;
    return _workers.where((w) {
      final hay = [
        w.name,
        w.employeeId ?? '',
        w.profession ?? '',
        '${w.phoneCountryCode ?? ''}${w.phoneNumber ?? ''}',
      ].join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  Future<void> _openEdit(UserDto worker) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => WorkerEditScreen(worker: worker)),
    );
    await _load(); // reflect edits/deactivations on return
  }

  String _langLabel(String code) => supportedLanguages
      .firstWhere((l) => l.code == code,
          orElse: () => supportedLanguages.first)
      .label;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Workers'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                hintText: 'Search by name, ID or phone',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return _ErrorView(message: _error!, onRetry: _load);
    }
    final items = _filtered;
    final scheme = Theme.of(context).colorScheme;
    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(children: [
          const SizedBox(height: 140),
          Icon(Icons.people_outline, size: 56, color: scheme.outline),
          const SizedBox(height: 12),
          Center(
            child: Text(
              _workers.isEmpty
                  ? 'No workers registered yet.'
                  : 'No workers match your search.',
              style: TextStyle(color: scheme.outline),
            ),
          ),
        ]),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
        itemCount: items.length,
        itemBuilder: (_, i) => _WorkerCard(
          worker: items[i],
          languageLabel: _langLabel(items[i].languageCode),
          onTap: () => _openEdit(items[i]),
        ),
      ),
    );
  }
}

class _WorkerCard extends StatelessWidget {
  final UserDto worker;
  final String languageLabel;
  final VoidCallback onTap;
  const _WorkerCard({
    required this.worker,
    required this.languageLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initials = worker.name.trim().isEmpty
        ? '?'
        : worker.name.trim()[0].toUpperCase();
    final phone = (worker.phoneNumber == null)
        ? null
        : '${worker.phoneCountryCode ?? ''} ${worker.phoneNumber}'.trim();
    final sub = [
      if (worker.employeeId != null) worker.employeeId!,
      if (worker.profession != null && worker.profession!.isNotEmpty)
        worker.profession!,
      languageLabel,
    ].join('  ·  ');

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                height: 46,
                width: 46,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  gradient: AawaazColors.sunset,
                  shape: BoxShape.circle,
                ),
                child: Text(initials,
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 18)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(worker.name,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 16)),
                    const SizedBox(height: 2),
                    Text(sub,
                        style:
                            TextStyle(color: scheme.outline, fontSize: 12.5)),
                    if (phone != null) ...[
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(Icons.phone_outlined,
                              size: 13, color: scheme.outline),
                          const SizedBox(width: 4),
                          Text(phone,
                              style: TextStyle(
                                  color: scheme.outline, fontSize: 12.5)),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: scheme.outline),
            ],
          ),
        ),
      ),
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
