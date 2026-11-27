import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../data/database.dart';
import '../models/person.dart';
import '../services/insights_local.dart';

/// Re-runs [reload] whenever any repository writes data.
mixin RefreshOnDataChange<T extends StatefulWidget> on State<T> {
  void reload();

  @override
  void initState() {
    super.initState();
    dataChanged.addListener(_onChanged);
    reload();
  }

  void _onChanged() {
    if (mounted) reload();
  }

  @override
  void dispose() {
    dataChanged.removeListener(_onChanged);
    super.dispose();
  }
}

/// Runs [action] once input has paused for [delay] (e.g. search-as-you-type),
/// instead of querying the database on every keystroke.
class Debouncer {
  final Duration delay;
  Timer? _timer;
  Debouncer([this.delay = const Duration(milliseconds: 250)]);

  void call(VoidCallback action) {
    _timer?.cancel();
    _timer = Timer(delay, action);
  }

  void dispose() => _timer?.cancel();
}

String formatDate(DateTime? d) => d == null ? '—' : DateFormat.yMMMd().format(d);
String formatDateTime(DateTime? d) =>
    d == null ? '—' : DateFormat.yMMMd().add_jm().format(d);

/// "today", "tomorrow", "in 3 days", "2 days ago", else a date.
String relativeDay(DateTime d, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final diff = DateTime(d.year, d.month, d.day).difference(today).inDays;
  if (diff == 0) return 'today';
  if (diff == 1) return 'tomorrow';
  if (diff == -1) return 'yesterday';
  if (diff > 1 && diff < 7) return 'in $diff days';
  if (diff < -1 && diff > -7) return '${-diff} days ago';
  return formatDate(d);
}

/// Colour for a relationship-health level (green / amber / red).
Color healthColor(HealthLevel level, ColorScheme scheme) => switch (level) {
      HealthLevel.good => const Color(0xFF2E9E5B),
      HealthLevel.fading => const Color(0xFFE0A000),
      HealthLevel.attention => const Color(0xFFD64545),
      HealthLevel.unknown => scheme.outlineVariant,
    };

/// A stable, friendly colour per name, so avatars without photos differ.
Color _avatarColor(String name) {
  const palette = [
    Color(0xFF3F6E8C), Color(0xFF7A5AF8), Color(0xFFE07A2E), Color(0xFF2E9E5B),
    Color(0xFFB4406A), Color(0xFF1F8A9E), Color(0xFF8C6D1F), Color(0xFF5865C9),
  ];
  var h = 0;
  for (final c in name.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return palette[h % palette.length];
}

class PersonAvatar extends StatelessWidget {
  final Person person;
  final double radius;

  /// When set, a coloured ring shows how in-touch you are.
  final Health? health;
  const PersonAvatar(this.person, {super.key, this.radius = 20, this.health});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final photo = person.profileImagePath;
    final Widget avatar = photo != null && File(photo).existsSync()
        ? CircleAvatar(radius: radius, backgroundImage: FileImage(File(photo)))
        : CircleAvatar(
            radius: radius,
            backgroundColor: _avatarColor(person.name).withValues(alpha: 0.18),
            foregroundColor: _avatarColor(person.name),
            child: Text(person.initials,
                style: TextStyle(
                    fontSize: radius * 0.72, fontWeight: FontWeight.w600, fontFamily: 'Poppins')),
          );
    final h = health;
    if (h == null) return avatar;
    return Semantics(
      label: 'Relationship: ${h.label}',
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: healthColor(h.level, scheme), width: radius > 30 ? 4 : 3),
        ),
        child: avatar,
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  const SectionHeader(this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 8, 4),
        child: Row(
          children: [
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.titleMedium),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      );
}

class EmptyHint extends StatelessWidget {
  final String text;
  const EmptyHint(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(text,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );
}

Future<bool> confirm(BuildContext context, String title, String message,
    {String action = 'Delete'}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
      ],
    ),
  );
  return ok ?? false;
}

void showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
