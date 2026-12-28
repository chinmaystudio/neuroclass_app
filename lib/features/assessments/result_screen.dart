part of 'assessment_screen.dart';

class _TeacherResults extends StatefulWidget {
  final NeuroApi api;
  final ExamMap test;
  final bool monitor;
  const _TeacherResults(this.api, this.test, {this.monitor = false});
  @override
  State<_TeacherResults> createState() => _ResultsState();
}

class _ResultsState extends State<_TeacherResults> {
  ExamMap? data;
  String? error;
  bool busy = false;
  DateTime? checked;
  Timer? monitorTimer;
  @override
  void initState() {
    super.initState();
    load();
    if (widget.monitor) {
      monitorTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        if (mounted &&
            ModalRoute.of(context)?.isCurrent == true &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed) {
          unawaited(load());
        }
      });
    }
  }

  @override
  void dispose() {
    monitorTimer?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final v = obj(
        await widget.api.get(
          '$_v/tests/${widget.test['id']}/${widget.monitor ? 'monitor' : 'results'}',
        ),
      );
      if (mounted) {
        setState(() {
          data = v;
          checked = DateTime.now();
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final d = data ?? {}, m = obj(d['metrics']);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.monitor ? 'Exam monitor' : 'Gradebook'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: busy ? null : load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              (obj(data?['test'])['title'] ??
                      widget.test['title'] ??
                      'Assessment results')
                  .toString(),
              style: Theme.of(c).textTheme.titleLarge,
            ),
            if (checked != null)
              Text(
                'Checked ${_date(checked!.toIso8601String())}. Pull to refresh.',
              ),
            if (busy) const LinearProgressIndicator(),
            if (error != null) _Issue(error!, retry: load),
            if (data != null && !widget.monitor)
              Wrap(
                spacing: 8,
                children: [
                  for (final k in {
                    'enrolled': 'Enrolled',
                    'started': 'Started',
                    'submitted': 'Submitted',
                    'pendingManualReview': 'Awaiting review',
                    'average': 'Average (%)',
                  }.entries)
                    if (m[k.key] != null)
                      Chip(label: Text('${k.value}: ${m[k.key]}')),
                ],
              ),
            if (widget.monitor)
              const Text(
                'Signals are for instructor review. They do not establish cheating.',
              ),
            if (data != null && rows(d['attempts']).isEmpty)
              const Text('No attempts to display.'),
            for (final a in rows(d['attempts']))
              Card(
                child: ListTile(
                  title: Text(
                    obj(a['student'])['name']?.toString() ?? 'Student',
                  ),
                  subtitle: Text(
                    widget.monitor
                        ? '${a['status']} · ${a['online'] == true ? 'Online' : 'Not recently active'} · ${a['warningCount'] ?? 0} warnings'
                        : '${a['status']} · Score: ${a['score'] ?? 'pending'} / ${a['maxScore'] ?? '—'}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await _open(c, _Review(widget.api, a['id'].toString()));
                    if (mounted) await load();
                  },
                ),
              ),
            if (!widget.monitor && rows(d['perQuestion']).isNotEmpty)
              ExpansionTile(
                title: const Text('Question statistics'),
                children: [
                  for (final q in rows(d['perQuestion']))
                    ListTile(
                      title: Text(q['prompt'].toString()),
                      subtitle: Text(
                        'Answered: ${q['answeredCount']} · Average: ${q['averageMarks']}',
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _Review extends StatefulWidget {
  final NeuroApi api;
  final String id;
  const _Review(this.api, this.id);
  @override
  State<_Review> createState() => _ReviewState();
}

class _ReviewState extends State<_Review> {
  ExamMap? data;
  String? error;
  bool busy = false;
  int v = 0;
  final marks = <String, String>{}, comments = <String, String>{};
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => busy = true);
    try {
      final d = obj(await widget.api.get('$_v/attempts/${widget.id}/review'));
      if (mounted) {
        setState(() {
          data = d;
          marks.clear();
          comments.clear();
          v++;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> grade(bool finalize) async {
    if (data == null || busy) return;
    final grades = <ExamMap>[];
    for (final q in rows(data!['questions'])) {
      final id = q['id'].toString();
      if (!marks.containsKey(id) && !comments.containsKey(id)) continue;
      final a = obj(q['answer']);
      final n = num.tryParse(
        marks[id] ?? '${a['manualScore'] ?? a['awardedMarks'] ?? ''}',
      );
      if (n == null ||
          !n.isFinite ||
          n > (q['marks'] as num) ||
          n < -(q['negativeMarks'] as num? ?? 0)) {
        setState(() => error = 'Enter valid marks for each edited question.');
        return;
      }
      grades.add({
        'questionId': id,
        'manualScore': n,
        'feedback': comments[id] ?? a['feedback'],
      });
    }
    if (finalize) {
      final edited = grades.map((g) => g['questionId']).toSet();
      final incomplete = rows(data!['questions']).any((q) {
        final a = obj(q['answer']);
        return !edited.contains(q['id']) &&
            (q['answer'] == null ||
                a['needsManualReview'] == true ||
                a['awardedMarks'] == null);
      });
      if (incomplete) {
        setState(
          () => error = 'Enter a score for each outstanding question before finalizing. No grades were sent.',
        );
        return;
      }
    }
    if (grades.isEmpty && !finalize) {
      setState(() => error = 'No grade changes to save.');
      return;
    }
    if (!await _confirm(
      context,
      finalize ? 'Finalize evaluation?' : 'Save these marks?',
      finalize
          ? 'The server will finalize only if every question is ready. Immediate-release tests may show the result to the student.'
          : 'These marks and feedback will be saved for this attempt.',
      finalize ? 'Finalize' : 'Save',
    )) {
      return;
    }
    setState(() => busy = true);
    try {
      await widget.api.post(
        '$_v/attempts/${widget.id}/grade',
        body: {'grades': grades, 'finalize': finalize},
      );
      if (mounted) {
        await load();
        if (mounted && error == null) {
          _toast(context, 'Grade changes confirmed.');
        }
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final d = data ?? {}, a = obj(d['attempt']);
    final open = ['in_progress', 'calibrating'].contains(a['status']);
    return Scaffold(
      appBar: AppBar(title: const Text('Review attempt')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (busy) const LinearProgressIndicator(),
          if (error != null) _Issue(error!, retry: data == null ? load : null),
          if (data != null) ...[
            Text(
              obj(d['student'])['name']?.toString() ?? 'Student',
              style: Theme.of(c).textTheme.headlineSmall,
            ),
            Text('${a['status']} · Attempt ${a['attemptNumber'] ?? 1}'),
            for (final q in rows(d['questions']))
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        q['prompt'].toString(),
                        style: Theme.of(c).textTheme.titleMedium,
                      ),
                      SelectableText(
                        'Response: ${_response(obj(q['answer'])['response'], q)}',
                      ),
                      Text(
                        'Awarded: ${obj(q['answer'])['awardedMarks'] ?? 'pending'} / ${q['marks']}',
                      ),
                      if (!open) ...[
                        TextFormField(
                          key: ValueKey('m-$v-${q['id']}'),
                          initialValue:
                              '${obj(q['answer'])['manualScore'] ?? ''}',
                          enabled: !busy,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Manual score',
                          ),
                          onChanged: (x) => marks[q['id'].toString()] = x,
                        ),
                        TextFormField(
                          key: ValueKey('f-$v-${q['id']}'),
                          initialValue: '${obj(q['answer'])['feedback'] ?? ''}',
                          enabled: !busy,
                          decoration: const InputDecoration(
                            labelText: 'Feedback',
                          ),
                          onChanged: (x) => comments[q['id'].toString()] = x,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            if (!open)
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: busy ? null : () => grade(false),
                    child: const Text('Save review'),
                  ),
                  FilledButton(
                    onPressed: busy ? null : () => grade(true),
                    child: const Text('Finalize evaluation'),
                  ),
                ],
              ),
            ExpansionTile(
              title: const Text('Proctoring signals'),
              children: [
                const ListTile(title: Text('Signals require human review.')),
                for (final e in rows(obj(d['proctoring'])['events']))
                  ListTile(
                    title: Text('${e['event_type'] ?? 'Signal'}'),
                    subtitle: Text(
                      '${e['review_status'] ?? 'pending'} · ${_date(e['occurred_at'])}',
                    ),
                  ),
              ],
            ),
            OutlinedButton(
              onPressed: () => _web(c, true),
              child: const Text('More review options on web'),
            ),
          ],
        ],
      ),
    );
  }
}

String _response(dynamic raw, ExamMap q) {
  if (raw == null) return 'Not answered';
  final r = obj(raw);
  if (r.containsKey('optionIds')) {
    final ids = r['optionIds'] as List? ?? [];
    return rows(q['options'])
        .where((o) => ids.contains(o['id']))
        .map((o) => o['text'])
        .join(', ');
  }
  return '${r['text'] ?? r['value'] ?? r['source'] ?? (r['files'] is List ? '${(r['files'] as List).length} attachment(s)' : 'No response')}';
}

class _StudentResult extends StatefulWidget {
  final NeuroApi api;
  final String id;
  const _StudentResult(this.api, this.id);
  @override
  State<_StudentResult> createState() => _StudentResultState();
}

class _StudentResultState extends State<_StudentResult> {
  ExamMap? data;
  String? error;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => busy = true);
    try {
      final d = obj(await widget.api.get('$_v/attempts/${widget.id}/result'));
      if (mounted) {
        setState(() {
          data = d;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> appeal() async {
    String reason = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Request a review'),
        content: TextField(
          maxLines: 4,
          maxLength: 4000,
          decoration: const InputDecoration(
            labelText: 'Reason (at least 5 characters)',
          ),
          onChanged: (v) => reason = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Send request'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (reason.trim().length < 5) {
      _toast(context, 'Enter at least five characters.');
      return;
    }
    setState(() => busy = true);
    try {
      await widget.api.post(
        '$_v/attempts/${widget.id}/appeal',
        body: {'reason': reason.trim()},
      );
      if (mounted) _toast(context, 'Review request received.');
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final d = data ?? {};
    return Scaffold(
      appBar: AppBar(title: const Text('Assessment result')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (busy) const LinearProgressIndicator(),
          if (error != null) _Issue(error!, retry: load),
          if (data != null) ...[
            Text(
              '${obj(d['test'])['title'] ?? 'Test'}',
              style: Theme.of(c).textTheme.headlineSmall,
            ),
            Text('Status: ${d['status']}'),
            if (d['submittedAt'] != null)
              Text('Submitted ${_date(d['submittedAt'])}'),
            if (d['resultsReleased'] == true) ...[
              Text(
                '${d['score']} / ${d['maxScore']} marks',
                style: Theme.of(c).textTheme.titleLarge,
              ),
              for (final q in rows(d['breakdown']))
                Card(
                  child: ListTile(
                    title: Text('${q['prompt']}'),
                    subtitle: Text(
                      'Your answer: ${_response(q['response'], q)}\n${q['awardedMarks'] ?? 'pending'} / ${q['marks']} marks${q['feedback'] != null ? '\n${q['feedback']}' : ''}',
                    ),
                  ),
                ),
            ] else
              const Text(
                'Your score has not been released or evaluation is still pending.',
              ),
            OutlinedButton(
              onPressed: busy ? null : appeal,
              child: const Text('Request teacher review'),
            ),
          ],
        ],
      ),
    );
  }
}
