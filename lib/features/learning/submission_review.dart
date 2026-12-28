import 'package:material_ui/material_ui.dart';

import 'learning_api.dart';
import 'learning_ui.dart';

class SubmissionRoster extends StatefulWidget {
  const SubmissionRoster({
    super.key,
    required this.service,
    required this.assignment,
  });
  final LearningApi service;
  final Json assignment;
  @override
  State<SubmissionRoster> createState() => _RosterState();
}

class _RosterState extends State<SubmissionRoster> {
  List<Json> roster = [];
  String? error;
  bool loading = true;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.service.roster(widget.assignment['id'].toString());
      if (mounted) {
        setState(() {
          roster = r;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = learningError(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: const Text('Submissions')),
    body: SafeArea(
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(18),
          children: [
            LearningHeader(
              'Review desk',
              labelOf(widget.assignment['title']),
              'Select a submitted response to inspect the work and give feedback.',
            ),
            if (loading) const LinearProgressIndicator(),
            if (error != null) LearningProblem(error!, retry: _load),
            if (!loading && error == null && roster.isEmpty)
              const Text('No enrolled students.'),
            for (final r in roster)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(labelOf(r['student']?['name'], 'Student')),
                  subtitle: Text(
                    labelOf(r['submission']?['status'], 'Not submitted'),
                  ),
                  trailing: r['submission'] == null
                      ? null
                      : const Icon(Icons.chevron_right),
                  onTap: r['submission'] == null
                      ? null
                      : () async {
                          await Navigator.push(
                            c,
                            MaterialPageRoute(
                              builder: (_) => _GradeView(
                                service: widget.service,
                                id: r['submission']['id'].toString(),
                              ),
                            ),
                          );
                          if (mounted) await _load();
                        },
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _GradeView extends StatefulWidget {
  const _GradeView({required this.service, required this.id});
  final LearningApi service;
  final String id;
  @override
  State<_GradeView> createState() => _GradeState();
}

class _GradeState extends State<_GradeView> {
  final score = TextEditingController(), feedback = TextEditingController();
  Json? record;
  bool busy = false, release = false;
  String? error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    score.dispose();
    feedback.dispose();
    super.dispose();
  }

  void apply(Json result) {
    record = result;
    final sub = objectOf(result['submission']);
    score.text = labelOf(sub['score']);
    feedback.text = labelOf(sub['feedback']);
    release = sub['status'] == 'returned';
  }

  Future<void> _load() async {
    try {
      final r = await widget.service.review(widget.id);
      if (mounted) {
        setState(() {
          apply(r);
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = learningError(e));
    }
  }

  Future<void> _grade() async {
    if (busy || record == null) return;
    final max = (record!['assignment']['totalMarks'] as num).toDouble();
    final n = double.tryParse(score.text);
    if (n == null || !n.isFinite || n < 0 || n > max) {
      setState(() => error = 'Enter a score from 0 to $max.');
      return;
    }
    final name = labelOf(record!['student']?['name'], 'this student');
    if (!await confirmLearning(
          context,
          release ? 'Return grade to $name?' : 'Save grade for $name?',
          release
              ? 'Your score and feedback will be visible to the student.'
              : 'The grade will be saved without returning it to the student.',
          'Confirm',
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final r = await widget.service.grade(
        widget.id,
        n,
        feedback.text,
        release,
      );
      if (!mounted) return;
      setState(() => apply(r));
      notice(context, release ? 'Grade returned.' : 'Grade saved.');
    } catch (e) {
      if (mounted) setState(() => error = learningError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final d = record, sub = d == null ? null : objectOf(d['submission']);
    return Scaffold(
      appBar: AppBar(title: const Text('Review work')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            if (d == null && error == null || busy)
              const LinearProgressIndicator(),
            if (error != null)
              LearningProblem(error!, retry: d == null ? _load : null),
            if (d != null && sub != null) ...[
              LearningHeader(
                'Submission · ${sub['status']}',
                labelOf(d['student']?['name'], 'Student'),
                labelOf(d['assignment']?['title'], 'Assignment'),
              ),
              if (sub['submittedAt'] != null)
                Text('Submitted ${localDate(sub['submittedAt'])}'),
              if (labelOf(sub['textResponse']).isNotEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: SelectableText(labelOf(sub['textResponse'])),
                  ),
                ),
              if (sub['code'] != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        StatePill(labelOf(sub['code']['language'])),
                        const SizedBox(height: 8),
                        SelectableText(
                          labelOf(sub['code']['source']),
                          style: const TextStyle(fontFamily: 'monospace'),
                        ),
                      ],
                    ),
                  ),
                ),
              for (final f in rowsOf(sub['files'] ?? []))
                ListTile(
                  leading: const Icon(Icons.attach_file),
                  title: Text(labelOf(f['name'])),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () async {
                    try {
                      await openSignedFile(
                        objectOf(
                          await widget.service.api.get(
                            '/api/v1/submissions/${widget.id}/files/${f['id']}/download',
                          ),
                        ),
                      );
                    } catch (e) {
                      if (c.mounted) notice(c, learningError(e));
                    }
                  },
                ),
              if (sub['finalScore'] != null)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.grading),
                    title: Text(
                      'Final score: ${sub['finalScore']} / ${d['assignment']['totalMarks']}',
                    ),
                    subtitle: Text(
                      (sub['penaltyPercent'] as num? ?? 0) > 0
                          ? 'Includes ${sub['penaltyPercent']}% late penalty.'
                          : 'Server-confirmed score.',
                    ),
                  ),
                ),
              if (sub['status'] != 'draft') ...[
                const Divider(height: 30),
                Text(
                  'Grade and feedback',
                  style: Theme.of(c).textTheme.titleLarge,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: score,
                  enabled: !busy,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Score out of ${d['assignment']['totalMarks']}',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: feedback,
                  enabled: !busy,
                  maxLength: 10000,
                  minLines: 3,
                  maxLines: 8,
                  decoration: const InputDecoration(
                    labelText: 'Feedback',
                    border: OutlineInputBorder(),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Return grade to student'),
                  value: release,
                  onChanged: busy ? null : (v) => setState(() => release = v),
                ),
                FilledButton(
                  onPressed: busy ? null : _grade,
                  child: Text(release ? 'Save and return grade' : 'Save grade'),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
