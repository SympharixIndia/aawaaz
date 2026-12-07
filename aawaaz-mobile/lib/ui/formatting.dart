import 'package:flutter/material.dart';

import '../models/category.dart';
import '../models/query.dart';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Date-only key for grouping queries (ignores time).
DateTime dateKey(DateTime d) => DateTime(d.year, d.month, d.day);

/// "Today" / "Yesterday" / "27 Nov 2026" for a date-group header.
String dateGroupLabel(DateTime d) {
  final today = dateKey(DateTime.now());
  final k = dateKey(d);
  final diff = today.difference(k).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  return '${k.day} ${_months[k.month - 1]} ${k.year}';
}

String timeLabel(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  return '$h:$m ${d.hour < 12 ? 'AM' : 'PM'}';
}

String urgencyLabel(Urgency u) => switch (u) {
      Urgency.high => 'High',
      Urgency.normal => 'Normal',
      Urgency.low => 'Low',
    };

Color urgencyColor(Urgency u, ColorScheme scheme) => switch (u) {
      Urgency.high => scheme.error,
      Urgency.normal => scheme.primary,
      Urgency.low => scheme.outline,
    };

String statusLabel(QueryStatus s) => switch (s) {
      QueryStatus.open => 'Open',
      QueryStatus.inProgress => 'In progress',
      QueryStatus.resolved => 'Resolved',
    };

/// Colour for a status pill, drawn from the Sunset palette so the manager scans
/// new vs in-progress vs resolved at a glance (coral = new/hot, purple = working,
/// blue = settled/done).
Color statusColor(QueryStatus s, ColorScheme scheme) => switch (s) {
      QueryStatus.open => const Color(0xFFFF7582), // coral — needs attention
      QueryStatus.inProgress => const Color(0xFF725A7A), // purple — in progress
      QueryStatus.resolved => const Color(0xFF355C7D), // blue — settled
    };

IconData statusIcon(QueryStatus s) => switch (s) {
      QueryStatus.open => Icons.fiber_new,
      QueryStatus.inProgress => Icons.hourglass_bottom,
      QueryStatus.resolved => Icons.check_circle,
    };

/// Display label for a category key (categories are a fixed, known set).
String categoryLabel(String key) => switch (key) {
      'safety' => 'Safety',
      'health' => 'Health',
      'early_exit' => 'Early exit',
      'leave' => 'Leave',
      'advance' => 'Salary advance',
      _ => 'Other',
    };

/// Icon for a category key, so the UI reads at a glance for low-literacy users.
IconData categoryIcon(String key) => switch (key) {
      'safety' => Icons.warning_amber_rounded,
      'health' => Icons.healing,
      'early_exit' => Icons.logout,
      'leave' => Icons.event_busy,
      'advance' => Icons.currency_rupee,
      _ => Icons.help_outline,
    };
