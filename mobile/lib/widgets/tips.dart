import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import 'ui.dart';

/// One-time explanations shown the first time you open a screen. They can be
/// turned off, or shown again, in Settings > Help & tips.
enum Tip {
  home(
    Icons.space_dashboard_rounded,
    'Your home base',
    [
      ('Today at a glance', 'Follow-ups, open promises and people drifting away, in the header.'),
      ('Morning briefing', 'Tap "Open today\'s briefing" for a short list of what needs you, '
          'or let it arrive as a notification each morning.'),
      ('Quick actions', 'Add a person, a note, a promise, or see your month in one tap.'),
    ],
  ),
  people(
    Icons.diversity_3_rounded,
    'Your people',
    [
      ('Coloured rings', 'Green: in touch. Amber: drifting. Red: needs attention. '
          'It compares your last contact with how often you want to be in touch.'),
      ('Import contacts', 'Use the contacts icon at the top to bring people in quickly.'),
      ('Search and sort', 'Filter by category, or sort by who you should contact next.'),
    ],
  ),
  profile(
    Icons.person_rounded,
    'A person\'s page',
    [
      ('Relationship ring', 'Tap the ring around their photo, then "Show more", '
          'to see how your relationship has changed over time.'),
      ('AI helpers', '"Before you meet" refreshes your memory; "Gift & plan ideas" and '
          '"Suggest with AI" use only what you\'ve saved about them.'),
      ('Add note', 'After you talk, add a note. Type, record your voice, scan a photo or '
          'import a call recording, and the AI picks out promises and dates for you.'),
    ],
  ),
  note(
    Icons.edit_note_rounded,
    'Writing a note',
    [
      ('Just write naturally', 'English, Hindi or Hinglish all work. Mention promises and dates '
          'the way you\'d say them: "I\'ll send it tomorrow".'),
      ('Voice, photo or call', 'Record a voice note, scan a screenshot, or import a call recording. '
          'The text lands in the note box for you to check.'),
      ('You stay in control', '"Analyze with AI" only suggests. Nothing is saved until you '
          'review and tap "Save confirmed".'),
    ],
  ),
  promises(
    Icons.task_alt_rounded,
    'Promises',
    [
      ('Never forget a promise', 'Everything you\'ve promised people, with reminders before '
          'it\'s due.'),
      ('Swipe through filters', 'Pending, overdue, upcoming, snoozed and completed.'),
      ('Quick actions', 'Use the menu on a promise to complete, snooze or reschedule it.'),
    ],
  ),
  search(
    Icons.auto_awesome_rounded,
    'Search & Ask AI',
    [
      ('Search', 'Find people and memories by any word.'),
      ('Ask AI', 'Ask in plain words, e.g. "Who has an interview next week?". Answers come '
          'only from your records, with facts and suggestions kept apart.'),
    ],
  ),
  settings(
    Icons.tune_rounded,
    'Make it yours',
    [
      ('Reminders and briefing', 'Choose when reminders and your morning briefing arrive.'),
      ('Privacy', 'Lock the app, back up with a password, or delete everything.'),
      ('Tips', 'Turn these tips off, or show them again, under "Help & tips".'),
    ],
  );

  final IconData icon;
  final String title;
  final List<(String, String)> points;
  const Tip(this.icon, this.title, this.points);
}

class Tips {
  static const _enabledKey = 'tips_enabled';
  static const _seenPrefix = 'tip_seen_';
  static bool _showing = false;

  static Future<bool> enabled() async =>
      (await const SettingsRepository().get(_enabledKey)) != 'false';

  static Future<void> setEnabled(bool on) => const SettingsRepository().set(_enabledKey, '$on');

  /// Shows every tip again (and turns tips on).
  static Future<void> reset() async {
    const repo = SettingsRepository();
    for (final t in Tip.values) {
      await repo.set('$_seenPrefix${t.name}', '');
    }
    await setEnabled(true);
  }

  static Future<bool> seen(Tip t) async =>
      (await const SettingsRepository().get('$_seenPrefix${t.name}')) == 'true';

  static Future<void> markSeen(Tip t) =>
      const SettingsRepository().set('$_seenPrefix${t.name}', 'true');
}

/// Shows [tip] if tips are on and it hasn't been shown before.
Future<void> showTipOnce(BuildContext context, Tip tip) async {
  if (Tips._showing || !await Tips.enabled() || await Tips.seen(tip)) return;
  if (!context.mounted) return;
  Tips._showing = true;
  await Tips.markSeen(tip);
  try {
    if (context.mounted) await showTip(context, tip);
  } finally {
    Tips._showing = false;
  }
}

/// Shows [tip] now, as a bottom sheet.
Future<void> showTip(BuildContext context, Tip tip) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    gradient: brandGradient(theme.colorScheme),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(tip.icon, color: Colors.white, size: 28),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('QUICK TIP',
                        style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.primary, letterSpacing: 1.2)),
                    Text(tip.title, style: theme.textTheme.headlineSmall),
                  ]),
                ),
              ]),
              const SizedBox(height: 18),
              for (final (title, body) in tip.points)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Icon(Icons.check_circle_rounded,
                          size: 20, color: theme.colorScheme.primary),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(title, style: theme.textTheme.titleSmall),
                        const SizedBox(height: 2),
                        Text(body, style: theme.textTheme.bodyMedium),
                      ]),
                    ),
                  ]),
                ),
              const SizedBox(height: 4),
              Row(children: [
                TextButton(
                  onPressed: () async {
                    await Tips.setEnabled(false);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text('Don\'t show tips'),
                ),
                const Spacer(),
                FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Got it')),
              ]),
              Text('You can turn tips on again in Settings > Help & tips.',
                  style: theme.textTheme.bodySmall),
            ]),
          ),
        );
      },
    );
