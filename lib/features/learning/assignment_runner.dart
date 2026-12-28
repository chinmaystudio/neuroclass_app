import 'package:material_ui/material_ui.dart';

import 'learning_api.dart';
import 'learning_ui.dart';

class AssignmentRunner extends StatefulWidget {
  const AssignmentRunner({
    super.key,
    required this.service,
    required this.assignmentId,
    required this.language,
    required this.source,
    required this.hasSamples,
  });
  final LearningApi service;
  final String assignmentId, language;
  final String Function() source;
  final bool hasSamples;
  @override
  State<AssignmentRunner> createState() => _Runner();
}

class _Runner extends State<AssignmentRunner> {
  final stdin = TextEditingController();
  bool running = false;
  Json? output;
  String? error;
  @override
  void dispose() {
    stdin.dispose();
    super.dispose();
  }

  Future<void> execute(bool samples) async {
    if (running) return;
    final source = widget.source();
    if (source.trim().isEmpty) {
      setState(() => error = 'Enter source code before running.');
      return;
    }
    setState(() {
      running = true;
      error = null;
      output = null;
    });
    try {
      final result = await widget.service.runCode(
        widget.assignmentId,
        widget.language,
        source,
        samples: samples,
        stdin: stdin.text,
      );
      if (mounted) setState(() => output = result);
    } catch (e) {
      if (mounted) setState(() => error = learningError(e));
    } finally {
      if (mounted) setState(() => running = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final r = output, run = r?['run'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Test your code', style: Theme.of(c).textTheme.titleMedium),
            const Text(
              'Runs in the class sandbox. Running does not submit your assignment.',
            ),
            TextField(
              controller: stdin,
              maxLines: 3,
              minLines: 1,
              enabled: !running,
              maxLength: 8000,
              decoration: const InputDecoration(
                labelText: 'Custom input (stdin)',
                counterText: '',
              ),
            ),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.play_arrow),
                  onPressed: running ? null : () => execute(false),
                  label: const Text('Run with input'),
                ),
                if (widget.hasSamples)
                  OutlinedButton(
                    onPressed: running ? null : () => execute(true),
                    child: const Text('Run samples'),
                  ),
              ],
            ),
            if (running) const LinearProgressIndicator(),
            if (error != null) LearningProblem(error!),
            if (r != null && run is Map) ...[
              StatePill(labelOf(run['status'], 'Runner response')),
              SelectableText(
                labelOf(run['stdout'], '(no output)'),
                style: const TextStyle(fontFamily: 'monospace'),
              ),
              if (labelOf(run['stderr']).isNotEmpty)
                SelectableText(labelOf(run['stderr'])),
              if (labelOf(run['compileOutput']).isNotEmpty)
                SelectableText(labelOf(run['compileOutput'])),
            ],
            if (r != null && r['results'] is List) ...[
              Text('${r['passed']} of ${r['total']} sample cases passed'),
              for (final result in rowsOf(r['results']))
                ListTile(
                  dense: true,
                  leading: Icon(
                    result['passed'] == true ? Icons.check : Icons.close,
                  ),
                  title: Text(labelOf(result['status'])),
                  subtitle: Text(labelOf(result['stdout'], 'No output')),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
