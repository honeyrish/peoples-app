import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../models/records.dart';
import '../widgets/common.dart';
import '../widgets/connections.dart';
import '../widgets/ui.dart';
import 'person_profile_screen.dart';

/// Who knows whom: everyone with connections, drawn as a map. Pinch to zoom,
/// tap someone to open them.
class NetworkScreen extends StatefulWidget {
  const NetworkScreen({super.key});

  @override
  State<NetworkScreen> createState() => _NetworkScreenState();
}

class _NetworkData {
  final List<Person> people;
  final List<PersonLink> links;
  final Map<int?, Person> byId;
  _NetworkData(this.people, this.links, this.byId);
}

class _NetworkScreenState extends State<NetworkScreen> with RefreshOnDataChange {
  late Future<_NetworkData> _future;

  @override
  void reload() => setState(() => _future = _load());

  Future<_NetworkData> _load() async {
    final everyone = await const PeopleRepository().list();
    final links = await const PersonLinkRepository().all();
    final byId = {for (final p in everyone) p.id: p};
    final ids = {for (final l in links) ...[l.personId, l.otherPersonId]};
    final people = [for (final p in everyone) if (ids.contains(p.id)) p];
    // Most connected first, so they sit evenly around the circle.
    final degree = <int?, int>{};
    for (final l in links) {
      degree[l.personId] = (degree[l.personId] ?? 0) + 1;
      degree[l.otherPersonId] = (degree[l.otherPersonId] ?? 0) + 1;
    }
    people.sort((a, b) => (degree[b.id] ?? 0).compareTo(degree[a.id] ?? 0));
    return _NetworkData(people, links, byId);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Who knows whom')),
      body: FutureBuilder<_NetworkData>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final d = snap.data!;
          if (d.links.isEmpty) {
            return const EmptyState(
              icon: Icons.hub_rounded,
              title: 'No connections yet',
              message: 'Open someone\'s profile and tap + next to "Connections" to link people '
                  'who know each other: family, friends, colleagues, who introduced whom.',
            );
          }
          return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            Panel(
              padding: EdgeInsets.zero,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: SizedBox(height: 380, child: _Map(d)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Text('Pinch to zoom. Tap someone to open their profile.',
                  style: Theme.of(context).textTheme.bodySmall),
            ),
            SectionTitle('All connections',
                subtitle: d.links.length == 1 ? '1 link' : '${d.links.length} links'),
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(children: [
                for (final l in d.links)
                  if ((d.byId[l.personId], d.byId[l.otherPersonId]) case (final a?, final b?))
                    ListTile(
                      leading: SizedBox(
                        width: 52,
                        child: Stack(children: [
                          PersonAvatar(a, radius: 16),
                          Positioned(left: 18, child: PersonAvatar(b, radius: 16)),
                        ]),
                      ),
                      title: Text(describeLink(l, d.byId)),
                      onTap: () => Navigator.push(context,
                          MaterialPageRoute(builder: (_) => PersonProfileScreen(personId: a.id!))),
                    ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
              child: Text(
                'Tip: Ask AI knows these too. Try "Who could introduce me to someone at Infosys?"',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ]);
        },
      ),
    );
  }
}

class _Map extends StatelessWidget {
  final _NetworkData d;
  const _Map(this.d);

  static const _node = 46.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      // Room for everyone: the circle grows with the number of people.
      final n = d.people.length;
      final radius = math.max(110.0, n * (_node + 18) / (2 * math.pi));
      final size = Size(math.max(box.maxWidth, 2 * radius + 120), math.max(box.maxHeight, 2 * radius + 120));
      final center = Offset(size.width / 2, size.height / 2);
      final pos = <int?, Offset>{};
      for (var i = 0; i < n; i++) {
        final angle = -math.pi / 2 + 2 * math.pi * i / n;
        pos[d.people[i].id] = n == 1 ? center : center + Offset(math.cos(angle), math.sin(angle)) * radius;
      }
      final scheme = Theme.of(context).colorScheme;
      return InteractiveViewer(
        constrained: false,
        minScale: 0.4,
        maxScale: 2.5,
        boundaryMargin: const EdgeInsets.all(80),
        child: SizedBox.fromSize(
          size: size,
          child: Stack(children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _EdgePainter(
                  [
                    for (final l in d.links)
                      if (pos[l.personId] != null && pos[l.otherPersonId] != null)
                        (pos[l.personId]!, pos[l.otherPersonId]!, l.label),
                  ],
                  scheme.primary,
                  Theme.of(context).textTheme.labelSmall!.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ),
            for (final p in d.people)
              Positioned(
                left: pos[p.id]!.dx - 45,
                top: pos[p.id]!.dy - _node / 2,
                width: 90,
                child: GestureDetector(
                  onTap: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => PersonProfileScreen(personId: p.id!))),
                  child: Column(children: [
                    DecoratedBox(
                      // Opaque, so the lines stop at the edge of the photo.
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: scheme.surfaceContainerLowest,
                        border: Border.all(color: scheme.surfaceContainerLowest, width: 3),
                      ),
                      child: PersonAvatar(p, radius: _node / 2 - 3),
                    ),
                    const SizedBox(height: 2),
                    Text(p.name.split(' ').first,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium),
                  ]),
                ),
              ),
          ]),
        ),
      );
    });
  }
}

class _EdgePainter extends CustomPainter {
  final List<(Offset, Offset, String)> edges;
  final Color color;
  final TextStyle labelStyle;
  _EdgePainter(this.edges, this.color, this.labelStyle);

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color.withValues(alpha: 0.45)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    for (final (a, b, label) in edges) {
      canvas.drawLine(a, b, line);
      final tp = TextPainter(
        text: TextSpan(text: label, style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 90);
      final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
      final rect = Rect.fromCenter(center: mid, width: tp.width + 10, height: tp.height + 4);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(8)),
          Paint()..color = color.withValues(alpha: 0.12));
      tp.paint(canvas, mid - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_EdgePainter old) => old.edges != edges || old.color != color;
}
