import 'package:material_ui/material_ui.dart';

import '../../theme/neuro_icons.dart';
import '../../theme/neuro_theme.dart';
import 'home_source.dart';

class HomeProgressSummary extends StatelessWidget {
  const HomeProgressSummary({
    super.key,
    required this.items,
    required this.teacher,
  });
  final List<HomeExam> items;
  final bool teacher;
  @override
  Widget build(BuildContext c) {
    final released = items
        .where((x) => x.percentage?.isFinite ?? false)
        .toList();
    final completed = items.where((x) => x.lastAttemptId != null).length;
    String total(int? Function(HomeExam) f) => items.every((x) => f(x) != null)
        ? items.fold<int>(0, (n, x) => n + (f(x) ?? 0)).toString()
        : '—';
    final stats = <({String label, String value})>[];
    if (teacher) {
      stats.addAll([
        (label: 'Tests', value: '${items.length}'),
        (label: 'Active attempts', value: total((x) => x.active)),
        (label: 'Pending review', value: total((x) => x.pendingReview)),
      ]);
    } else {
      final values = released.map((x) => x.percentage!.toDouble()).toList();
      stats.addAll([
        (label: 'Submitted tests', value: '$completed'),
        (
          label: 'Average released',
          value: values.isEmpty
              ? '—'
              : '${(values.reduce((a, b) => a + b) / values.length).round()}%',
        ),
        (
          label: 'Highest released',
          value: values.isEmpty
              ? '—'
              : '${values.reduce((a, b) => a > b ? a : b).round()}%',
        ),
      ]);
    }
    final t = Theme.of(c).textTheme, p = NeuroPalette.of(c);
    final latest = released.where((x) => x.submittedAt != null).toList()
      ..sort((a, b) => b.submittedAt!.compareTo(a.submittedAt!));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (ctx, b) {
            final cols = b.maxWidth > 560
                ? 3
                : b.maxWidth > 290
                ? 2
                : 1;
            final width = (b.maxWidth - 8 * (cols - 1)) / cols;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final stat in stats)
                  SizedBox(
                    width: width,
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(stat.label, style: t.bodySmall),
                            const SizedBox(height: 4),
                            Text(stat.value, style: t.titleLarge),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        Text(
          teacher ? 'Counts cover tests returned for this classroom.' : 'Percentages use the latest published result for each submitted test. Pending results do not count as zero.',
          style: t.bodySmall,
        ),
        if (!teacher && latest.isNotEmpty) ...[
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      NeuroIcon(NeuroGlyph.chart, color: p.brandInk, size: 19),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Recent released results',
                          style: t.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  for (final x in latest.take(5))
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Semantics(
                        label: '${x.title}, ${x.percentage}% released result',
                        child: ExcludeSemantics(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      x.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: t.bodySmall,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${x.percentage!.round()}%',
                                    style: t.labelLarge,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              LinearProgressIndicator(
                                value:
                                    (x.percentage!.clamp(0, 100).toDouble()) /
                                    100,
                                backgroundColor: p.brandSoft,
                                color: p.brand,
                                minHeight: 5,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
