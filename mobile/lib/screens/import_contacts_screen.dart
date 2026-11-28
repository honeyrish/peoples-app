import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../services/call_history.dart' show phoneKey;
import '../services/fuzzy.dart';
import '../services/follow_up.dart';
import '../widgets/common.dart';

/// Pick people from the phone's contacts (read-only). Copies name, phone and
/// email; nothing is written back to your contacts.
class ImportContactsScreen extends StatefulWidget {
  const ImportContactsScreen({super.key});

  @override
  State<ImportContactsScreen> createState() => _ImportContactsScreenState();
}

class _Candidate {
  final String name;
  final String? phone;
  final String? email;
  final bool alreadyAdded;
  bool selected = false;
  _Candidate(this.name, this.phone, this.email, this.alreadyAdded);
}

class _ImportContactsScreenState extends State<ImportContactsScreen> {
  late final Future<List<_Candidate>?> _future = _load();
  String _query = '';
  bool _saving = false;

  /// Null when permission was refused.
  Future<List<_Candidate>?> _load() async {
    final status = await FlutterContacts.permissions.request(PermissionType.read);
    if (status != PermissionStatus.granted && status != PermissionStatus.limited) return null;
    final contacts = await FlutterContacts.getAll(
        properties: {ContactProperty.name, ContactProperty.phone, ContactProperty.email});
    final existing = await const PeopleRepository().list();
    final names = {for (final p in existing) p.name.trim().toLowerCase()};
    final phones = {for (final p in existing) if (phoneKey(p.phone) != null) phoneKey(p.phone)!};
    final out = <_Candidate>[];
    for (final c in contacts) {
      final name = (c.displayName ?? '').trim();
      if (name.isEmpty) continue;
      final phone = c.phones.isEmpty ? null : c.phones.first.number;
      final email = c.emails.isEmpty ? null : c.emails.first.address;
      // Same number, or the same name apart from spelling ("Rahul" / "Rahool").
      final added = names.contains(name.toLowerCase()) ||
          (phoneKey(phone) != null && phones.contains(phoneKey(phone))) ||
          findDuplicates(name, phone, existing, strict: true).isNotEmpty;
      out.add(_Candidate(name, phone, email, added));
    }
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  Future<void> _import(List<_Candidate> all) async {
    final chosen = all.where((c) => c.selected).toList();
    if (chosen.isEmpty) return;
    setState(() => _saving = true);
    final now = DateTime.now();
    final freq = SettingsRepository.defaultFrequencyDays;
    for (final c in chosen) {
      await const PeopleRepository().insert(Person(
        name: c.name,
        phone: c.phone,
        email: c.email,
        contactFrequencyDays: freq,
        nextFollowUpAt: FollowUpScheduler.next(
          lastContact: null,
          frequencyDays: freq,
          availability: SettingsRepository.prefs.availability,
          now: now,
        ),
        createdAt: now,
        updatedAt: now,
      ));
    }
    if (!mounted) return;
    showSnack(context, 'Added ${chosen.length} ${chosen.length == 1 ? 'person' : 'people'}.');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<_Candidate>?>(
      future: _future,
      builder: (context, snap) {
        final all = snap.data;
        final selected = all?.where((c) => c.selected).length ?? 0;
        return Scaffold(
          appBar: AppBar(
            title: Text(selected == 0 ? 'Import from contacts' : '$selected selected'),
            actions: [
              if (selected > 0)
                TextButton(
                  onPressed: _saving ? null : () => _import(all!),
                  child: const Text('Add'),
                ),
            ],
          ),
          body: () {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (all == null) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Contacts permission was not given. You can allow it in '
                      "Android settings > Apps > People's App > Permissions.",
                      textAlign: TextAlign.center),
                ),
              );
            }
            final shown = all
                .where((c) => _query.isEmpty || nameMatchScore(_query, c.name) > 0)
                .toList();
            return Column(children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search contacts',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => _query = v.trim()),
                ),
              ),
              Expanded(
                child: shown.isEmpty
                    ? const EmptyHint('No contacts found.')
                    : ListView.builder(
                        itemCount: shown.length,
                        itemBuilder: (context, i) {
                          final c = shown[i];
                          return CheckboxListTile(
                            value: c.alreadyAdded || c.selected,
                            onChanged: c.alreadyAdded
                                ? null
                                : (v) => setState(() => c.selected = v ?? false),
                            title: Text(c.name),
                            subtitle: Text(c.alreadyAdded
                                ? 'Already in the app'
                                : [if (c.phone != null) c.phone!, if (c.email != null) c.email!]
                                    .join(' · ')),
                          );
                        },
                      ),
              ),
            ]);
          }(),
        );
      },
    );
  }
}
