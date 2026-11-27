import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../data/database.dart';
import '../models/person.dart';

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

class PersonAvatar extends StatelessWidget {
  final Person person;
  final double radius;
  const PersonAvatar(this.person, {super.key, this.radius = 20});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final photo = person.profileImagePath;
    if (photo != null && File(photo).existsSync()) {
      return CircleAvatar(
        radius: radius,
        backgroundImage: FileImage(File(photo)),
      );
    }
    return CircleAvatar(
      radius: radius,
      backgroundColor: scheme.primaryContainer,
      foregroundColor: scheme.onPrimaryContainer,
      child: Text(person.initials, style: TextStyle(fontSize: radius * 0.8)),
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
