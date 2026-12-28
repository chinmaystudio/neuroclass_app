import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/neuro_api.dart';

String learningError(Object e) {
  if (e is ApiException) return e.message;
  if (e is FormatException) return e.message.toString();
  return 'Could not reach NeuroClass. Check your connection and try again.';
}

void notice(BuildContext context, String s) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
Future<bool> confirmLearning(
  BuildContext c,
  String title,
  String message,
  String action,
) async =>
    await showDialog<bool>(
      context: c,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;
String localDate(Object? raw) {
  final d = DateTime.tryParse(raw?.toString() ?? '')?.toLocal();
  if (d == null) return 'No due date';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${d.day} ${months[d.month - 1]} ${d.year}, ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

class LearningHeader extends StatelessWidget {
  const LearningHeader(this.eyebrow, this.title, this.caption, {super.key});
  final String eyebrow, title, caption;
  @override
  Widget build(BuildContext c) {
    final t = Theme.of(c);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            eyebrow.toUpperCase(),
            style: t.textTheme.labelSmall?.copyWith(
              color: t.colorScheme.primary,
              letterSpacing: 1.6,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            style: t.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            caption,
            style: t.textTheme.bodyMedium?.copyWith(
              color: t.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class LearningProblem extends StatelessWidget {
  const LearningProblem(this.message, {this.retry, super.key});
  final String message;
  final VoidCallback? retry;
  @override
  Widget build(BuildContext c) => Card(
    color: Theme.of(c).colorScheme.errorContainer,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          const Icon(Icons.info_outline),
          const SizedBox(width: 12),
          Expanded(child: Text(message)),
          if (retry != null)
            TextButton(onPressed: retry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}

class StatePill extends StatelessWidget {
  const StatePill(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext c) {
    final t = Theme.of(c);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: t.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 10),
        child: Text(
          text.replaceAll('_', ' '),
          style: t.textTheme.labelSmall?.copyWith(
            color: t.colorScheme.onSecondaryContainer,
          ),
        ),
      ),
    );
  }
}

Future<void> openWebWorkspace(BuildContext c, bool teacher) async {
  final path = teacher ? '/teacher' : '/student';
  if (!await launchUrl(
        Uri.https('neuroclass.pages.dev', path),
        mode: LaunchMode.externalApplication,
      ) &&
      c.mounted) {
    notice(c, 'The web workspace could not be opened.');
  }
}
