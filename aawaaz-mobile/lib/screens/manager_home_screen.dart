import 'package:flutter/material.dart';

import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'manager_dashboard_screen.dart';
import 'registration_screen.dart';

/// Manager home (V6): the two things a manager can do — register a worker on
/// their behalf (face capture included) and open the dashboard. Shown after a
/// successful manager login.
class ManagerHomeScreen extends StatelessWidget {
  const ManagerHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Manager')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Image.asset('assets/branding/aawaaz-logo.png',
                  height: 56, fit: BoxFit.contain),
              const SizedBox(height: 24),
              Text('Welcome',
                  style: theme.textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                'What would you like to do?',
                style: theme.textTheme.titleMedium
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
              const SizedBox(height: 28),
              HeroActionCard(
                icon: Icons.person_add_alt_1,
                title: 'Register worker',
                subtitle: 'Add a new worker and capture their face',
                gradient: AawaazColors.coralGradient,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const RegistrationScreen()),
                ),
              ),
              const SizedBox(height: 16),
              HeroActionCard(
                icon: Icons.dashboard_rounded,
                title: 'Dashboard',
                subtitle: "View and reply to today's requests",
                gradient: AawaazColors.blueGradient,
                onTap: () => Navigator.of(context).push(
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
