import 'package:flutter/material.dart';

import 'manager_dashboard_screen.dart';
import 'registration_screen.dart';

/// Manager home (V6): the two things a manager can do — register a worker on
/// their behalf (face capture included) and open the dashboard. Shown after a
/// successful manager login.
class ManagerHomeScreen extends StatelessWidget {
  const ManagerHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Manager')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _BigButton(
                icon: Icons.person_add,
                label: 'Register worker',
                primary: true,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const RegistrationScreen()),
                ),
              ),
              const SizedBox(height: 16),
              _BigButton(
                icon: Icons.dashboard,
                label: 'Dashboard',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                      builder: (_) => const ManagerDashboardScreen()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BigButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool primary;
  final VoidCallback onPressed;

  const _BigButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.primary = false,
  });

  @override
  Widget build(BuildContext context) {
    final style = FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(72),
      textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
    );
    final child = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [Icon(icon, size: 28), const SizedBox(width: 12), Text(label)],
    );
    return primary
        ? FilledButton(onPressed: onPressed, style: style, child: child)
        : FilledButton.tonal(onPressed: onPressed, style: style, child: child);
  }
}
