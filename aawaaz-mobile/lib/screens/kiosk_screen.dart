import 'package:flutter/material.dart';

import '../constants.dart';
import 'manager_login_screen.dart';

/// Always-on worker kiosk (V6). Workers are identified by face and served by
/// voice — there are no worker-facing buttons.
///
/// V6-0 is the navigation shell only: it shows the idle "scanning" state and a
/// deliberately discreet manager affordance (top-right). The always-on face
/// loop, voice greeting, and intent routing land in later V6 steps.
class KioskScreen extends StatelessWidget {
  const KioskScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.face_retouching_natural,
                      size: 120, color: theme.colorScheme.primary),
                  const SizedBox(height: 24),
                  Text(
                    AppConstants.appName,
                    style: theme.textTheme.displaySmall
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    "Every worker's voice, on record",
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(color: theme.colorScheme.outline),
                  ),
                  const SizedBox(height: 48),
                  // Placeholder idle state; the camera loop is wired in V6-3.
                  Text(
                    'Scanning…',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(color: theme.colorScheme.outline),
                  ),
                ],
              ),
            ),
            // Discreet manager access — intentionally not a worker-facing button.
            Positioned(
              top: 4,
              right: 4,
              child: IconButton(
                icon: Icon(Icons.admin_panel_settings_outlined,
                    color: theme.colorScheme.outlineVariant),
                tooltip: 'Manager',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ManagerLoginScreen()),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
