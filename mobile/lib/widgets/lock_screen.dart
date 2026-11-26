import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/app_lock.dart';

/// Full-screen cover shown while the app is locked. Drawn above the
/// navigator (see MaterialApp.builder), so every page and dialog is hidden.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  String? _message;
  Timer? _pending;

  @override
  void initState() {
    super.initState();
    // Ask straight away, and again whenever the app returns to the
    // foreground while locked; the button is there if the prompt is dismissed.
    AppLock.instance.promptRequests.addListener(_schedulePrompt);
    _schedulePrompt();
  }

  @override
  void dispose() {
    _pending?.cancel();
    AppLock.instance.promptRequests.removeListener(_schedulePrompt);
    super.dispose();
  }

  void _schedulePrompt() {
    // A short delay lets the Android activity finish resuming; a prompt
    // started earlier is silently cancelled by the system.
    _pending?.cancel();
    _pending = Timer(const Duration(milliseconds: 400), () {
      if (mounted && AppLock.instance.locked) _unlock();
    });
  }

  Future<void> _unlock() async {
    final result = await AppLock.instance.unlock();
    if (!mounted) return;
    setState(() {
      _message = switch (result) {
        UnlockResult.unavailable =>
          'Unlocking is not available right now. Try again in a moment.',
        UnlockResult.cancelled => null,
        _ => null,
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.lock_outline, size: 64, color: theme.colorScheme.primary),
              const SizedBox(height: 16),
              Text("People's App is locked", style: theme.textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text('Use your fingerprint, face or screen lock to continue.',
                  textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 24),
              FilledButton.icon(
                icon: const Icon(Icons.fingerprint),
                label: const Text('Unlock'),
                onPressed: _unlock,
              ),
              if (_message != null) ...[
                const SizedBox(height: 16),
                Text(_message!, textAlign: TextAlign.center,
                    style: TextStyle(color: theme.colorScheme.error)),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
