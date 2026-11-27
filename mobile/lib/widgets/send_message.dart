import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/person.dart';
import 'common.dart';

String? _digits(Person p) {
  final d = p.phone?.replaceAll(RegExp(r'[^\d+]'), '');
  return (d == null || d.isEmpty) ? null : d;
}

/// Opens WhatsApp or the SMS app with [text] filled in. You still press send.
Future<void> openMessage(BuildContext context, Person person, String text,
    {required bool whatsapp}) async {
  final digits = _digits(person);
  if (digits == null) return;
  final uri = whatsapp
      ? Uri.parse('https://wa.me/${digits.replaceAll('+', '')}?text=${Uri.encodeComponent(text)}')
      : Uri.parse('sms:$digits?body=${Uri.encodeComponent(text)}');
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    showSnack(context, whatsapp ? 'WhatsApp is not installed.' : 'No SMS app found.');
  }
}

/// Copy / WhatsApp / SMS buttons for an AI-drafted message.
class SendMessageButtons extends StatelessWidget {
  final Person person;
  final String text;
  const SendMessageButtons({super.key, required this.person, required this.text});

  @override
  Widget build(BuildContext context) {
    final hasPhone = _digits(person) != null;
    return Wrap(spacing: 8, children: [
      TextButton.icon(
        icon: const Icon(Icons.copy, size: 18),
        label: const Text('Copy'),
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: text));
          if (context.mounted) showSnack(context, 'Message copied.');
        },
      ),
      if (hasPhone) ...[
        TextButton.icon(
          icon: const Icon(Icons.chat, size: 18),
          label: const Text('WhatsApp'),
          onPressed: () => openMessage(context, person, text, whatsapp: true),
        ),
        TextButton.icon(
          icon: const Icon(Icons.sms_outlined, size: 18),
          label: const Text('SMS'),
          onPressed: () => openMessage(context, person, text, whatsapp: false),
        ),
      ],
    ]);
  }
}
