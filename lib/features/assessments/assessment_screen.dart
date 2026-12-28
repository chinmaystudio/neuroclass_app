import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/neuro_api.dart';
import 'assessment_data.dart';
part 'teacher_editor.dart';
part 'question_editor.dart';
part 'attempt_screen.dart';
part 'result_screen.dart';

const _v = '/api/v1';
Future<T?> _open<T>(BuildContext c, Widget w) =>
    Navigator.of(c).push<T>(MaterialPageRoute(builder: (_) => w));
void _toast(BuildContext c, String s) {
  if (c.mounted) {
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(s)));
  }
}

Future<bool> _confirm(
  BuildContext c,
  String title,
  String msg,
  String action,
) async =>
    await showDialog<bool>(
      context: c,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text(msg),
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
Future<void> _web(BuildContext c, bool teacher) async {
  try {
    final ok = await launchUrl(
      Uri.parse(
        'https://neuroclass.pages.dev/${teacher ? 'teacher/tests' : 'student/tests'}',
      ),
      mode: LaunchMode.externalApplication,
    );
    if (!ok) throw StateError('No browser is available.');
  } catch (e) {
    if (c.mounted) {
      _toast(
        c,
        'Could not open the web portal. Go to neuroclass.pages.dev in your browser.',
      );
    }
  }
}

String _date(dynamic x) {
  final dt = DateTime.tryParse('$x')?.toLocal();
  if (dt == null) return 'Not set';
  String pad(int x) => x.toString().padLeft(2, '0');
  return '${dt.year}-${pad(dt.month)}-${pad(dt.day)} ${pad(dt.hour)}:${pad(dt.minute)}';
}

class _Issue extends StatelessWidget {
  final String message;
  final VoidCallback? retry;
  const _Issue(this.message, {this.retry});
  @override
  Widget build(BuildContext context) => Card(
    color: Theme.of(context).colorScheme.errorContainer,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message, semanticsLabel: 'Error. $message'),
          if (retry != null)
            TextButton(onPressed: retry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}

/// Read-only entry to an existing item's results; never starts an attempt.
Widget assessmentResultScreen({
  required NeuroApi api,
  required String testId,
  required bool isTeacher,
  String? ownAttemptId,
  String? testTitle,
}) {
  if (isTeacher) {
    return _TeacherResults(api, {
      'id': testId,
      'title': testTitle ?? 'Assessment results',
    });
  }
  if (ownAttemptId != null && ownAttemptId.trim().isNotEmpty) {
    return _StudentResult(api, ownAttemptId);
  }
  return Scaffold(
    appBar: AppBar(title: const Text('Assessment result')),
    body: const Padding(
      padding: EdgeInsets.all(16),
      child: Text(
        'No submitted attempt is available. Open your classroom assessments to see your attempts.',
      ),
    ),
  );
}

class AssessmentScreen extends StatefulWidget {
  final NeuroApi api;
  final String classroomId;
  final bool isTeacher;
  final String? classroomName;
  const AssessmentScreen({
    super.key,
    required this.api,
    required this.classroomId,
    required this.isTeacher,
    this.classroomName,
  });
  @override
  State<AssessmentScreen> createState() => _AssessmentState();
}

class _AssessmentState extends State<AssessmentScreen> {
  late Future<ExamMap> data;
  bool working = false;
  String filter = 'All';
  @override
  void initState() {
    super.initState();
    data = load();
  }

  @override
  void didUpdateWidget(covariant AssessmentScreen old) {
    super.didUpdateWidget(old);
    if (old.classroomId != widget.classroomId || old.api != widget.api) {
      data = load();
      filter = 'All';
    }
  }

  Future<ExamMap> load() async =>
      obj(await widget.api.get('$_v/classrooms/${widget.classroomId}/tests'));
  Future<void> refresh() async {
    final f = load();
    if (mounted) setState(() => data = f);
    try {
      await f;
    } catch (_) {
      /* FutureBuilder shows retry */
    }
  }

  Future<void> act(Future<void> Function() task) async {
    if (working) return;
    setState(() => working = true);
    try {
      await task();
    } catch (e) {
      if (mounted) _toast(context, '$e');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> teacherAction(ExamMap t, String action) async {
    if (action == 'edit') {
      await _open(
        context,
        _TeacherEditor(widget.api, widget.classroomId, id: t['id'].toString()),
      );
      if (mounted) await refresh();
      return;
    }
    if (action == 'results' || action == 'monitor') {
      await _open(
        context,
        _TeacherResults(widget.api, t, monitor: action == 'monitor'),
      );
      return;
    }
    final verb = {
      'publish': 'Publish',
      'unpublish': 'Unpublish',
      'duplicate': 'Duplicate as draft',
      'delete': 'Permanently delete draft',
      'close': 'Close',
      'reopen': 'Reopen',
      'archive': 'Archive',
      'release': 'Release results',
      'withhold': 'Withhold results',
    }[action]!;
    if (!await _confirm(
      context,
      '$verb?',
      action == 'release'
          ? 'Eligible students will be able to view their evaluated marks. The server may notify the class by email.'
          : action == 'publish'
          ? 'Students can access the test according to its schedule. The server may notify enrolled students by email.'
          : action == 'delete'
          ? 'This permanently removes the draft and its questions. It cannot be undone. The server refuses deletion if any attempts exist.'
          : 'This changes “${t['title']}” in this classroom.',
      verb,
    )) {
      return;
    }
    if (action == 'delete') {
      await widget.api.delete('$_v/tests/${t['id']}');
      if (mounted) await refresh();
      return;
    }
    await widget.api.post(
      '$_v/tests/${t['id']}/${action == 'release' || action == 'withhold' ? 'release-results' : action}',
      body: action == 'release' || action == 'withhold'
          ? {'released': action == 'release'}
          : <String, dynamic>{},
    );
    if (mounted) await refresh();
  }

  Future<void> studentStart(ExamMap t) async {
    if (!nativeListEligible(t)) {
      await _web(context, false);
      return;
    }
    final resume = t['openAttemptId'] != null;
    if (!await _confirm(
      context,
      resume ? 'Resume exam?' : 'Start timed attempt?',
      '${t['instructions'] ?? ''}\n\n${t['durationMinutes']} minutes · ${t['totalMarks']} marks. Use one device. New attempts start the server timer. If the server requires browser-only checks, continue this same attempt in the web portal. Only server-confirmed answers count. Unconfirmed edits are retained on this device when encrypted storage is available.',
      resume ? 'Resume' : 'Start attempt',
    )) {
      return;
    }
    final s = obj(
      resume
          ? await widget.api.get('$_v/attempts/${t['openAttemptId']}')
          : await widget.api.post('$_v/tests/${t['id']}/attempts', body: {}),
    );
    if (!mounted) return;
    await _open(context, _AttemptPage(widget.api, s));
    if (mounted) await refresh();
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.classroomName == null
            ? 'Assessments'
            : '${widget.classroomName} · Tests',
      ),
      actions: [
        IconButton(
          tooltip: 'Refresh tests',
          onPressed: working ? null : refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: FutureBuilder<ExamMap>(
      future: data,
      builder: (c, s) {
        if (s.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (s.hasError) {
          return _Issue('Could not load tests. ${s.error}', retry: refresh);
        }
        final teacher = widget.isTeacher && s.data?['role'] == 'teacher';
        final all = rows(s.data?['tests']);
        final filters = teacher
            ? ['All', 'draft', 'published', 'closed', 'archived']
            : ['All', 'active', 'scheduled', 'ended'];
        final tests = all
            .where(
              (t) =>
                  filter == 'All' ||
                  (teacher ? t['status'] : t['availability']) == filter,
            )
            .toList();
        return RefreshIndicator(
          onRefresh: refresh,
          child: ListView(
            padding: const EdgeInsets.all(16),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              // Keep the action lock across confirmation, but do not animate a
              // loading bar behind a dialog or while the student takes the exam.
              if (working && ModalRoute.isCurrentOf(c) != false)
                const LinearProgressIndicator(),
              Text(
                teacher ? 'Assessment studio' : 'Your assessments',
                style: Theme.of(c).textTheme.headlineSmall,
              ),
              Text(
                teacher
                    ? 'Build a draft, check the answer keys, then publish.'
                    : 'Your teacher controls the schedule, attempts and result release.',
              ),
              if (teacher)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: FilledButton.icon(
                    onPressed: working
                        ? null
                        : () => act(() async {
                            await _open(
                              c,
                              _TeacherEditor(widget.api, widget.classroomId),
                            );
                            if (mounted) await refresh();
                          }),
                    icon: const Icon(Icons.add),
                    label: const Text('Create a test'),
                  ),
                ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final f in filters)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(f),
                          selected: filter == f,
                          onSelected: (_) => setState(() => filter = f),
                        ),
                      ),
                  ],
                ),
              ),
              if (tests.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 36),
                  child: Text('No assessments in this view.'),
                ),
              for (final t in tests)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t['title']?.toString() ?? 'Untitled test',
                          style: Theme.of(c).textTheme.titleMedium,
                        ),
                        Text(
                          '${t['availability'] ?? t['status']} · ${t['durationMinutes']} min · ${t['totalMarks']} marks',
                        ),
                        if (t['scheduledStart'] != null)
                          Text('Opens ${_date(t['scheduledStart'])}'),
                        if (t['scheduledEnd'] != null)
                          Text('Closes ${_date(t['scheduledEnd'])}'),
                        if (!teacher)
                          Text(
                            'Attempts used: ${t['attemptsUsed'] ?? 0} / ${t['attemptLimit'] ?? 1}${nativeListEligible(t) ? '' : ' · Browser exam'}',
                          ),
                        if (teacher)
                          Wrap(
                            spacing: 6,
                            children: [
                              TextButton(
                                onPressed: working
                                    ? null
                                    : () => act(() => teacherAction(t, 'edit')),
                                child: const Text('Open editor'),
                              ),
                              TextButton(
                                onPressed: working
                                    ? null
                                    : () => act(
                                        () => teacherAction(t, 'results'),
                                      ),
                                child: const Text('Gradebook'),
                              ),
                              PopupMenuButton<String>(
                                enabled: !working,
                                tooltip: 'Assessment actions',
                                onSelected: (a) =>
                                    act(() => teacherAction(t, a)),
                                itemBuilder: (_) => [
                                  for (final a in [
                                    'monitor',
                                    'duplicate',
                                    if (t['status'] == 'draft') 'delete',
                                    if (t['status'] == 'draft') 'publish',
                                    if (t['status'] == 'published') ...[
                                      'unpublish',
                                      'close',
                                    ],
                                    if (t['status'] == 'closed') 'reopen',
                                    if (t['status'] != 'archived') 'archive',
                                    t['resultsReleased'] == true
                                        ? 'withhold'
                                        : 'release',
                                  ])
                                    PopupMenuItem(
                                      value: a,
                                      child: Text(
                                        {
                                              'monitor': 'Live monitor',
                                              'duplicate': 'Duplicate draft',
                                              'release': 'Release results',
                                              'withhold': 'Withhold results',
                                            }[a] ??
                                            a,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          )
                        else
                          Wrap(
                            spacing: 6,
                            children: [
                              if (t['canStart'] == true ||
                                  t['openAttemptId'] != null)
                                FilledButton.tonal(
                                  onPressed: working
                                      ? null
                                      : () => act(() => studentStart(t)),
                                  child: Text(
                                    !nativeListEligible(t)
                                        ? 'Open browser exam'
                                        : t['openAttemptId'] != null
                                        ? 'Resume'
                                        : 'Start',
                                  ),
                                ),
                              if (nativeListEligible(t) &&
                                  t['canStart'] == true)
                                TextButton(
                                  onPressed: working
                                      ? null
                                      : () => _web(c, false),
                                  child: const Text('Use web instead'),
                                ),
                              if (t['lastAttemptId'] != null)
                                TextButton(
                                  onPressed: working
                                      ? null
                                      : () => _open(
                                          c,
                                          _StudentResult(
                                            widget.api,
                                            t['lastAttemptId'].toString(),
                                          ),
                                        ),
                                  child: const Text('View result'),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}
