import 'package:material_ui/material_ui.dart';

import '../services/backup_crypto.dart';

enum BackupDestination { file, share }

class ExportChoice {
  /// Null means an unencrypted backup.
  final String? password;
  final BackupDestination destination;
  const ExportChoice(this.password, this.destination);
}

/// Asks how to export: with or without a password, saved to a file or shared
/// to another app (Google Drive, email, ...).
Future<ExportChoice?> showExportDialog(BuildContext context) =>
    showDialog<ExportChoice>(context: context, builder: (_) => const _ExportDialog());

class _ExportDialog extends StatefulWidget {
  const _ExportDialog();

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _encrypt = true;
  bool _show = false;
  String? _passwordError;
  String? _confirmError;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _submit(BackupDestination dest) {
    if (_encrypt) {
      final pw = _password.text;
      setState(() {
        _passwordError = pw.length < BackupCrypto.minPasswordLength
            ? 'Use at least ${BackupCrypto.minPasswordLength} characters.'
            : null;
        _confirmError = _passwordError == null && pw != _confirm.text
            ? "The passwords don't match."
            : null;
      });
      if (_passwordError != null || _confirmError != null) return;
    }
    Navigator.pop(context, ExportChoice(_encrypt ? _password.text : null, dest));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Export all data'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('The backup contains everything you saved about people: names, notes, '
              'memories, promises and dates.'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Protect with a password'),
            subtitle: const Text('Recommended, especially for cloud storage'),
            value: _encrypt,
            onChanged: (v) => setState(() {
              _encrypt = v;
              _passwordError = _confirmError = null;
            }),
          ),
          if (_encrypt) ...[
            TextField(
              controller: _password,
              obscureText: !_show,
              autofillHints: const [AutofillHints.newPassword],
              decoration: InputDecoration(
                labelText: 'Password',
                errorText: _passwordError,
                suffixIcon: IconButton(
                  tooltip: _show ? 'Hide password' : 'Show password',
                  icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _show = !_show),
                ),
              ),
            ),
            TextField(
              controller: _confirm,
              obscureText: !_show,
              decoration: InputDecoration(labelText: 'Repeat password', errorText: _confirmError),
            ),
            const SizedBox(height: 8),
            Text("If you forget this password, the backup can't be opened. Nobody can recover it.",
                style: theme.textTheme.bodySmall),
          ] else
            Text('Without a password, anyone who gets the file can read it.',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(
          onPressed: () => _submit(BackupDestination.share),
          child: const Text('Share / Drive'),
        ),
        FilledButton(
          onPressed: () => _submit(BackupDestination.file),
          child: const Text('Save file'),
        ),
      ],
    );
  }
}

/// Asks for the password of an encrypted backup. Null if cancelled.
Future<String?> askBackupPassword(BuildContext context, {String? error}) =>
    showDialog<String>(context: context, builder: (_) => _PasswordDialog(error: error));

class _PasswordDialog extends StatefulWidget {
  final String? error;
  const _PasswordDialog({this.error});

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Encrypted backup'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (widget.error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(widget.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          TextField(
            controller: _controller,
            autofocus: true,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Backup password'),
            onSubmitted: (v) => Navigator.pop(context, v),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, _controller.text),
            child: const Text('Unlock'),
          ),
        ],
      );
}

/// Shows a blocking progress dialog while [task] runs.
Future<T> withProgress<T>(BuildContext context, String label, Future<T> Function() task) async {
  final nav = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(children: [
          const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3)),
          const SizedBox(width: 20),
          Expanded(child: Text(label)),
        ]),
      ),
    ),
  );
  try {
    return await task();
  } finally {
    nav.pop();
  }
}
