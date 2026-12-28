import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'learning_api.dart';
import 'learning_ui.dart';
import 'draft_queue.dart';
import 'draft_journal.dart';

import 'dart:convert';

import 'assignment_editor.dart';
import 'assignment_runner.dart';
import 'submission_review.dart';

class AssignmentDetail extends StatefulWidget {
  const AssignmentDetail({
    super.key,
    required this.service,
    required this.id,
    required this.isTeacher,
    this.draftStore,
  });
  final LearningApi service;
  final String id;
  final bool isTeacher;
  final DraftStore? draftStore;
  @override
  State<AssignmentDetail> createState() => _Detail();
}

class _Detail extends State<AssignmentDetail> with WidgetsBindingObserver {
  final pageScroll = ScrollController();
  final text = TextEditingController(),
      code = TextEditingController(),
      draft = DraftQueue();
  Json? _journalPending;
  Future<void>? _journalWriting;
  bool journalWarning = false, discardOnExit = false, confirmingLeave = false;
  DraftJournal? journal;
  Json? recovery;
  Timer? timer;
  Json? a, sub;
  String lang = 'python', draftState = '', message = '';
  String? error;
  bool load = true, busy = false, allowLeave = false, confirming = false;
  LearningApi get s => widget.service;
  String get route => s.assignment(widget.id);
  bool get editable =>
      !widget.isTeacher &&
      a?['status'] == 'published' &&
      (sub == null || sub?['status'] == 'draft');
  List<String> get languages => [
    for (final x in (a?['coding']?['languages'] as List? ?? [])) x.toString(),
  ];
  bool get useCode => ['coding', 'mixed'].contains(a?['assignmentType']);
  bool get useText =>
      ['text', 'mixed', 'document'].contains(a?['assignmentType']);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!widget.isTeacher) {
      try {
        final uid = s.api.workspaceUserId;
        if (uid != null) {
          final key =
              'nc:assignment-draft:v1:$uid:${s.classroomId}:${widget.id}';
          journal = widget.draftStore == null
              ? DraftJournal(key)
              : DraftJournal(key, storage: widget.draftStore!);
        }
      } catch (_) {
        /* No private storage without a signed-in identity. */
      }
      journalWarning = journal == null;
    }
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    _journalPending = null;
    // A role change/account switch can force disposal during a slow write.
    // Capture the latest in-memory edit under the already-bound account key.
    // Never recreate a copy that the user explicitly discarded.
    if (draft.dirty && !discardOnExit && journal != null) {
      final latest = snapshot();
      unawaited(journal!.write(latest).catchError((Object _) {}));
    }
    pageScroll.dispose();
    text.dispose();
    code.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && draft.dirty) {
      // Local recovery is still valuable if an unrelated cloud action is busy.
      unawaited(_stash());
      if (!busy) unawaited(_saveQuiet());
    }
  }

  Future<void> _load() async {
    if (draft.dirty) {
      await _stash();
      if (mounted) {
        setState(
          () => error = 'Save your edits before refreshing this assignment.',
        );
      }
      return;
    }
    try {
      final detail = await s.detail(widget.id);
      final mine = widget.isTeacher ? null : await s.mySubmission(widget.id);
      if (!mounted || draft.dirty) return;
      setState(() {
        a = detail;
        sub = mine;
        text.text = labelOf(mine?['textResponse']);
        lang = labelOf(
          mine?['code']?['language'],
          languages.isEmpty ? 'python' : languages.first,
        );
        code.text = labelOf(
          mine?['code']?['source'],
          labelOf(a?['coding']?['starterCode']?[lang]),
        );
        draft.reset();
        draftState = '';
        error = null;
      });
      if (journal != null) {
        try {
          final pending = await journal!.read();
          if (!mounted || draft.dirty) return;
          if (pending != null &&
              jsonEncode(pending) != jsonEncode(snapshot())) {
            setState(() => recovery = pending);
          } else if (pending != null) {
            await journal!.clearIfMatches(pending);
          }
        } catch (_) {
          if (mounted) setState(() => journalWarning = true);
        }
      }
    } catch (e) {
      if (mounted) setState(() => error = learningError(e));
    } finally {
      if (mounted) setState(() => load = false);
    }
  }

  Json snapshot() => {
    if (useText) 'textResponse': text.text,
    if (useCode) 'code': {'language': lang, 'source': code.text},
  };
  void _changed() {
    if (!editable || busy) return;
    draft.changed();
    setState(() => draftState = 'Not yet saved');
    // Start on the first edit; coalesce only while secure storage is busy.
    unawaited(_stash());
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 900), _saveQuiet);
  }

  Future<void> _stash() {
    if (journal == null || !draft.dirty || discardOnExit) {
      return Future<void>.value();
    }
    _journalPending = snapshot();
    return _ensureJournalDrain();
  }

  Future<void> _ensureJournalDrain() {
    return _journalWriting ??= _drainJournal().whenComplete(() async {
      _journalWriting = null;
      // An edit can arrive between the drain's final check and completion.
      if (_journalPending != null) await _ensureJournalDrain();
    });
  }

  Future<void> _drainJournal() async {
    while (_journalPending != null) {
      final next = _journalPending!;
      _journalPending = null;
      try {
        await journal!.write(next);
        if (mounted && journalWarning) setState(() => journalWarning = false);
      } catch (_) {
        if (mounted) setState(() => journalWarning = true);
      }
    }
  }

  Future<void> _save() async {
    timer?.cancel();
    if (!draft.dirty) return;
    if (mounted) setState(() => draftState = 'Saving…');
    try {
      await _stash();
      if (!mounted) {
        return;
      } // A disposed screen must not start a new cloud write.
      final sent = snapshot();
      await draft.flush(sent, (v) => s.saveDraft(widget.id, v));
      if (!draft.dirty) {
        try {
          await journal?.clearIfMatches(sent);
        } catch (_) {
          if (mounted) setState(() => journalWarning = true);
        }
      }
      if (mounted) {
        setState(
          () => draftState = draft.dirty ? 'Not yet saved' : 'Saved to class',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => draftState = 'Not saved. Your edits are still here.');
      }
      rethrow;
    }
  }

  Future<void> _saveQuiet() async {
    try {
      await _save();
    } catch (_) {
      /* form retains the unsaved local revision */
    }
  }

  Future<void> _act(Future<void> Function() fn) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) setState(() => error = learningError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _leave() async {
    if (busy || allowLeave || confirmingLeave || !draft.dirty) return;
    confirmingLeave = true;
    timer?.cancel();
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Unsaved draft'),
        content: const Text(
          'Save your edits to the class before leaving, or discard only the unsaved changes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, 'stay'),
            child: const Text('Stay'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, 'discard'),
            child: const Text('Discard'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, 'save'),
            child: const Text('Save & leave'),
          ),
        ],
      ),
    );
    confirmingLeave = false;
    if (!mounted) return;
    if (choice == null || choice == 'stay') {
      if (draft.dirty) {
        timer = Timer(const Duration(milliseconds: 900), _saveQuiet);
      }
      return;
    }
    if (choice == 'discard') {
      timer?.cancel();
      _journalPending = null;
      discardOnExit = true;
      try {
        // Do not delete a more recent draft written from a different view.
        await journal?.discardOwned();
      } catch (_) {
        discardOnExit = false;
        if (mounted) {
          setState(() {
            journalWarning = true;
            error =
                'Could not discard the encrypted copy. Retry or save first.';
          });
        }
        return;
      }
      if (!mounted) return;
      setState(() => allowLeave = true);
      Navigator.pop(context);
      return;
    }
    await _act(() async {
      await _save();
      if (mounted && !draft.dirty) {
        setState(() => allowLeave = true);
        Navigator.pop(context);
      }
    });
  }

  Future<void> _file(bool teacher) async {
    if (!teacher) await _save();
    if (!mounted) return;
    final exts = teacher
        ? [
            'pdf',
            'docx',
            'pptx',
            'xlsx',
            'txt',
            'md',
            'csv',
            'png',
            'jpg',
            'jpeg',
            'webp',
            'zip',
            'py',
            'js',
            'ts',
            'cpp',
            'c',
            'java',
            'ipynb',
          ]
        : [
            for (final x in (a?['acceptedFileTypes'] as List? ?? []))
              x.toString(),
          ];
    final file = await pickLearningFile(
      exts,
      (teacher ? 25 : (a?['maxFileSizeMb'] as num? ?? 10).toInt()) * 1048576,
    );
    if (file == null || !mounted) return;
    if (!await confirmLearning(
      context,
      'Attach this file?',
      file.name,
      'Attach',
    )) {
      return;
    }
    await s.addFile(widget.id, file, teacher: teacher);
    await _load();
  }

  Future<void> _status(String action) async {
    final wording = {
      'publish': 'This will make the assignment available to the class.',
      'unpublish': 'Students will no longer see this assignment as published.',
      'close': 'Students cannot submit new work while it is closed.',
      'reopen': 'This will reopen the assignment.',
      'archive': 'This will archive the assignment.',
      'delete': 'This permanently deletes the draft and its attachments.',
    };
    if (!await confirmLearning(
      context,
      '${action[0].toUpperCase()}${action.substring(1)} assignment?',
      wording[action] ?? 'Continue?',
      action.toUpperCase(),
    )) {
      return;
    }
    if (action == 'delete') {
      await s.deleteDraft(widget.id);
      if (mounted) Navigator.pop(context);
      return;
    }
    await s.status(widget.id, action);
    await _load();
  }

  Future<void> _confirmSubmit() async {
    if (busy || confirming) return;
    setState(() => confirming = true);
    try {
      final confirmed = await confirmLearning(
        context,
        'Submit this assignment?',
        'The app will save your latest edits first. A failed save will stop submission.',
        'Submit',
      );
      if (!mounted || !confirmed) return;
      await _act(_submitConfirmed);
    } finally {
      if (mounted) setState(() => confirming = false);
    }
  }

  Future<void> _submitConfirmed() async {
    await _save();
    if (!mounted) return;
    if (draft.dirty) {
      throw const FormatException(
        'Your draft is still changing. Please retry.',
      );
    }
    final result = await s.submit(widget.id);
    if (mounted) {
      setState(() {
        sub = result;
        message = 'The server confirmed your submission.';
        draftState = '';
      });
      FocusManager.instance.primaryFocus?.unfocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && pageScroll.hasClients) {
          unawaited(
            pageScroll.animateTo(
              pageScroll.position.minScrollExtent,
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOut,
            ),
          );
        }
      });
    }
  }

  Future<void> _edit() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AssignmentEditor(service: s, assignment: a),
      ),
    );
    if (mounted) await _load();
  }

  Widget _recoveryPanel(BuildContext c) {
    final saved = recovery!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Unsent edits on this device',
              style: Theme.of(c).textTheme.titleMedium,
            ),
            Text(
              editable ? 'Compare these edits with the cloud draft below.' : 'This assignment is no longer editable. Your unsent copy is preserved for reference.',
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('View unsent copy'),
              children: [
                if (saved.containsKey('textResponse'))
                  SelectableText(
                    labelOf(saved['textResponse'], '(empty response)'),
                  ),
                if (saved['code'] != null)
                  SelectableText(
                    labelOf(saved['code']['source'], '(empty source)'),
                    style: const TextStyle(fontFamily: 'monospace'),
                  ),
              ],
            ),
            Wrap(
              children: [
                if (editable)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                            if (!await confirmLearning(
                                  c,
                                  'Restore unsent edits?',
                                  'Restore this device’s text to the editor and autosave it to the class.',
                                  'Restore',
                                ) ||
                                !mounted) {
                              return;
                            }
                            setState(() {
                              if (saved.containsKey('textResponse')) {
                                text.text = labelOf(saved['textResponse']);
                              }
                              if (saved['code'] != null) {
                                code.text = labelOf(saved['code']['source']);
                                final l = labelOf(
                                  saved['code']['language'],
                                  lang,
                                );
                                if (languages.contains(l)) lang = l;
                              }
                              recovery = null;
                            });
                            _changed();
                          },
                    child: const Text('Restore edits'),
                  ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => _act(() async {
                          if (!await confirmLearning(
                            c,
                            'Discard the unsent copy?',
                            'Only the recovery copy on this device will be discarded. The cloud submission will not change.',
                            'Discard local copy',
                          )) {
                            return;
                          }
                          await journal?.clearIfMatches(saved);
                          if (mounted) setState(() => recovery = null);
                        }),
                  child: const Text('Keep cloud version'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _fileRow(Json file, String path, {bool removable = false}) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.attach_file),
    title: Text(labelOf(file['name'], 'Attachment')),
    trailing: Wrap(
      children: [
        IconButton(
          tooltip: 'Open secure file',
          icon: const Icon(Icons.download_outlined),
          onPressed: busy
              ? null
              : () => _act(
                  () async => openSignedFile(objectOf(await s.api.get(path))),
                ),
        ),
        if (removable)
          IconButton(
            tooltip: 'Remove attachment',
            icon: const Icon(Icons.delete_outline),
            onPressed: busy
                ? null
                : () => _act(() async {
                    if (!await confirmLearning(
                      context,
                      'Remove this attachment?',
                      labelOf(
                        file['name'],
                        'This file will be removed from the assignment.',
                      ),
                      'Remove',
                    )) {
                      return;
                    }
                    await _save();
                    if (!mounted) return;
                    final d = objectOf(
                      await s.api.delete(
                        path.substring(0, path.length - '/download'.length),
                      ),
                    );
                    if (d['deleted'] != true) {
                      throw const FormatException(
                        'Removal has not been confirmed. Refresh to check.',
                      );
                    }
                    await _load();
                  }),
          ),
      ],
    ),
  );
  @override
  Widget build(BuildContext c) {
    final d = a;
    final st = labelOf(d?['status']);
    final my = labelOf(sub?['status'], 'not started');
    return PopScope(
      canPop: allowLeave || (!busy && !draft.dirty),
      onPopInvokedWithResult: (popped, result) {
        if (!popped) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Assignment'),
          actions: [
            if (widget.isTeacher && d != null && st != 'archived')
              IconButton(
                tooltip: 'Edit assignment',
                onPressed: busy ? null : () => _act(_edit),
                icon: const Icon(Icons.edit_outlined),
              ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            controller: pageScroll,
            padding: const EdgeInsets.all(18),
            children: [
              if (load || busy) const LinearProgressIndicator(),
              if (error != null)
                LearningProblem(error!, retry: d == null ? _load : null),
              if (message.isNotEmpty)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.check_circle_outline),
                    title: Text(message),
                  ),
                ),
              if (d != null) ...[
                LearningHeader(
                  'Class assignment',
                  labelOf(d['title']),
                  labelOf(
                    d['description'],
                    'Read the instructions and review the submission requirements.',
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    StatePill(st),
                    StatePill(labelOf(d['assignmentType'])),
                    StatePill('${d['totalMarks']} marks'),
                  ],
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.schedule),
                  title: Text(localDate(d['dueAt'])),
                ),
                if (labelOf(d['instructions']).isNotEmpty) ...[
                  Text(
                    'Instructions',
                    style: Theme.of(c).textTheme.titleMedium,
                  ),
                  SelectableText(labelOf(d['instructions'])),
                  const SizedBox(height: 12),
                ],
                for (final f in rowsOf(d['attachments'] ?? []))
                  _fileRow(
                    f,
                    '$route/attachments/${f['id']}/download',
                    removable: widget.isTeacher && st == 'draft',
                  ),
                if (widget.isTeacher) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (st != 'archived')
                        OutlinedButton.icon(
                          onPressed: busy
                              ? null
                              : () => _act(() => _file(true)),
                          icon: const Icon(Icons.add_link),
                          label: const Text('Attach file'),
                        ),
                      for (final op
                          in (st == 'draft'
                              ? ['publish', 'delete']
                              : st == 'published'
                              ? ['close', 'unpublish', 'archive']
                              : st == 'closed'
                              ? ['reopen', 'archive']
                              : <String>[]))
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => _act(() => _status(op)),
                          child: Text(op[0].toUpperCase() + op.substring(1)),
                        ),
                    ],
                  ),
                  const Divider(height: 32),
                  FilledButton.icon(
                    onPressed: busy
                        ? null
                        : () => Navigator.push(
                            c,
                            MaterialPageRoute(
                              builder: (_) =>
                                  SubmissionRoster(service: s, assignment: d),
                            ),
                          ),
                    icon: const Icon(Icons.fact_check_outlined),
                    label: const Text('Review submissions'),
                  ),
                ] else ...[
                  const Divider(height: 28),
                  Text('Your work', style: Theme.of(c).textTheme.titleLarge),
                  Align(alignment: Alignment.centerLeft, child: StatePill(my)),
                  const SizedBox(height: 10),
                  if (recovery != null) _recoveryPanel(c),
                  if (useText)
                    TextField(
                      controller: text,
                      enabled: editable && !busy && recovery == null,
                      minLines: 3,
                      maxLines: 10,
                      maxLength: 100000,
                      onChanged: (_) => _changed(),
                      decoration: const InputDecoration(
                        labelText: 'Written response',
                        border: OutlineInputBorder(),
                        counterText: '',
                      ),
                    ),
                  if (useCode) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: languages.contains(lang) ? lang : null,
                      items: languages
                          .map(
                            (l) => DropdownMenuItem(value: l, child: Text(l)),
                          )
                          .toList(),
                      decoration: const InputDecoration(
                        labelText: 'Programming language',
                      ),
                      onChanged: editable && !busy && recovery == null
                          ? (v) {
                              if (v != null) {
                                lang = v;
                                _changed();
                              }
                            }
                          : null,
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: code,
                      enabled: editable && !busy && recovery == null,
                      minLines: 4,
                      maxLines: 14,
                      maxLength: 200000,
                      autocorrect: false,
                      enableSuggestions: false,
                      style: const TextStyle(fontFamily: 'monospace'),
                      onChanged: (_) => _changed(),
                      decoration: const InputDecoration(
                        labelText: 'Source code',
                        border: OutlineInputBorder(),
                        counterText: '',
                      ),
                    ),
                    if (editable)
                      AssignmentRunner(
                        service: s,
                        assignmentId: widget.id,
                        language: lang,
                        source: () => code.text,
                        hasSamples: (d['testCases'] as List? ?? []).isNotEmpty,
                      ),
                  ],
                  for (final f in rowsOf(sub?['files'] ?? []))
                    _fileRow(
                      f,
                      '$route/my-submission/files/${f['id']}/download',
                      removable: editable && recovery == null,
                    ),
                  if (editable &&
                      recovery == null &&
                      [
                        'file',
                        'document',
                        'mixed',
                      ].contains(d['assignmentType']))
                    OutlinedButton.icon(
                      icon: const Icon(Icons.attach_file),
                      label: const Text('Attach submission file'),
                      onPressed: busy ? null : () => _act(() => _file(false)),
                    ),
                  if (editable && recovery == null) ...[
                    const SizedBox(height: 8),
                    if (journalWarning)
                      const Text(
                        'Encrypted device recovery is unavailable. Keep this screen open until your cloud save is confirmed.',
                      ),
                    if (draftState.isNotEmpty)
                      Text(
                        draftState,
                        style: Theme.of(c).textTheme.labelMedium,
                      ),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: busy || !draft.dirty
                              ? null
                              : () => _act(_save),
                          child: const Text('Save draft'),
                        ),
                        FilledButton.icon(
                          icon: const Icon(Icons.send_outlined),
                          onPressed: busy || confirming ? null : _confirmSubmit,
                          label: const Text('Submit assignment'),
                        ),
                      ],
                    ),
                  ],
                  if (sub?['submittedAt'] != null)
                    Text('Submitted: ${localDate(sub!['submittedAt'])}'),
                  if (st == 'published' &&
                      d['allowResubmission'] == true &&
                      ['submitted', 'late'].contains(my))
                    OutlinedButton(
                      onPressed: busy
                          ? null
                          : () => _act(() async {
                              if (!await confirmLearning(
                                c,
                                'Reopen submission?',
                                'Your submitted work will become a draft until you submit again.',
                                'Reopen',
                              )) {
                                return;
                              }
                              await s.api.post(
                                '$route/my-submission/reopen',
                                body: {},
                              );
                              await _load();
                            }),
                      child: const Text('Reopen for editing'),
                    ),
                  if (my == 'returned')
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.grading),
                        title: Text(
                          'Returned · ${sub?['finalScore'] ?? '—'} / ${d['totalMarks']}',
                        ),
                        subtitle: Text(
                          labelOf(sub?['feedback'], 'No written feedback.'),
                        ),
                      ),
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
