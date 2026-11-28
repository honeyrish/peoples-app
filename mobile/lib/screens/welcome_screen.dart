import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../widgets/ui.dart';

/// First-launch tour: what the app does, in four swipeable pages.
/// Shown once; replay it from Settings > Help & tips.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  static const _seenKey = 'welcome_seen';

  static Future<bool> seen() async =>
      (await const SettingsRepository().get(_seenKey)) == 'true';

  static Future<void> markSeen() =>
      const SettingsRepository().set(_seenKey, 'true');

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _Page {
  final IconData icon;
  final IconData accent;
  final String title;
  final String body;
  const _Page(this.icon, this.accent, this.title, this.body);
}

const _pages = [
  _Page(
    Icons.diversity_3_rounded,
    Icons.favorite_rounded,
    'Remember the people who matter',
    'Keep what you know about friends, family and colleagues in one private place: what they\'re '
        'up to, what you talked about, and what\'s coming up in their lives.',
  ),
  _Page(
    Icons.edit_note_rounded,
    Icons.auto_awesome_rounded,
    'Just write, or just talk',
    'After a chat, type a quick note, record your voice, scan a screenshot or import a call. '
        'The AI picks out promises, dates and details, and you approve what gets saved.',
  ),
  _Page(
    Icons.notifications_active_rounded,
    Icons.task_alt_rounded,
    'Never drop a promise',
    'Gentle reminders for promises, follow-ups and birthdays, a morning briefing, and coloured '
        'rings that show who you\'re drifting away from.',
  ),
  _Page(
    Icons.lock_rounded,
    Icons.shield_rounded,
    'Private by design',
    'Everything stays on this phone. AI features send only what they need to your own server, '
        'which stores nothing. Lock the app and back up with a password any time.',
  ),
];

class _WelcomeScreenState extends State<WelcomeScreen> {
  final _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    await WelcomeScreen.markSeen();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final last = _page == _pages.length - 1;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finish();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: heroBars(context, gradientBottom: true),
        child: Scaffold(
          body: Container(
            decoration: BoxDecoration(
              gradient: brandGradient(theme.colorScheme),
            ),
            child: SafeArea(
              child: Column(
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _finish,
                      child: Text(
                        'Skip',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: PageView.builder(
                      controller: _controller,
                      itemCount: _pages.length,
                      onPageChanged: (i) => setState(() => _page = i),
                      itemBuilder: (context, i) => _PageView(_pages[i]),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < _pages.length; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          width: i == _page ? 26 : 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(
                              alpha: i == _page ? 1 : 0.4,
                            ),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: theme.colorScheme.primary,
                          minimumSize: const Size(0, 56),
                        ),
                        onPressed: last
                            ? _finish
                            : () => _controller.nextPage(
                                duration: const Duration(milliseconds: 350),
                                curve: Curves.easeOutCubic,
                              ),
                        child: Text(last ? 'Get started' : 'Next'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PageView extends StatelessWidget {
  final _Page page;
  const _PageView(this.page);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 200,
            height: 200,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: 200,
                  height: 200,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.10),
                  ),
                ),
                Container(
                  width: 140,
                  height: 140,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.16),
                  ),
                ),
                Icon(page.icon, size: 72, color: Colors.white),
                Positioned(
                  right: 30,
                  top: 30,
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      page.accent,
                      size: 24,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 40),
          Text(
            page.title,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineMedium?.copyWith(
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            page.body,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: Colors.white.withValues(alpha: 0.9),
            ),
          ),
        ],
      ),
    );
  }
}
