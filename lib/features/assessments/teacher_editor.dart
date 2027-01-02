part of 'assessment_screen.dart';

class _TeacherEditor extends StatefulWidget {
  final NeuroApi api;
  final String classroom;
  final String? id;
  const _TeacherEditor(this.api, this.classroom, {this.id});
  @override
  State<_TeacherEditor> createState() => _TeacherEditorState();
}

class _TeacherEditorState extends State<_TeacherEditor> {
  String? id, error;
  bool loading = false, working = false, changed = false, listDirty = false;
  int version = 0;
  bool loaded = false;
  bool creationUnconfirmed = false;
  ExamMap meta = {
    'title': '',
    'description': '',
    'instructions': '',
    'subject': '',
    'durationMinutes': 45,
    'passingMarks': null,
    'examMode': 'standard',
    'status': 'draft',
    'config': {'attemptLimit': 1, 'allowBackNavigation': true},
    'security': {
      'requireFullscreen': true,
      'tabSwitchDetection': true,
      'blockClipboard': true,
    },
  };
  List<ExamMap> qs = [];
  bool get locked =>
      meta['questionsLocked'] == true || meta['status'] != 'draft';
  @override
  void initState() {
    super.initState();
    id = widget.id;
    loaded = id == null;
    if (id != null) reload();
  }

  Future<void> reload() async {
    setState(() => loading = true);
    try {
      final d = obj(await widget.api.get('$_v/tests/$id'));
      if (mounted) {
        setState(() {
          loaded = true;
          meta = d;
          qs = rows(d['questions']);
          changed = listDirty = false;
          error = null;
          version++;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> run(Future<void> Function() fn) async {
    if (working) return;
    setState(() {
      working = true;
      error = null;
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  void set(String key, dynamic v) {
    meta[key] = v;
    if (!changed) setState(() => changed = true);
  }

  void nested(String key, String field, dynamic v) {
    final m = obj(meta[key]);
    m[field] = v;
    set(key, m);
    setState(() {});
  }

  Widget field(
    String label,
    String key, {
    int lines = 1,
    bool number = false,
  }) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: TextFormField(
      key: ValueKey('$version-$key'),
      enabled:
          !working &&
          (!locked ||
              [
                'title',
                'description',
                'subject',
                'instructions',
              ].contains(key)),
      initialValue: '${meta[key] ?? ''}',
      maxLines: lines,
      keyboardType: number
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      onChanged: (v) {
        set(key, number ? (v.isEmpty ? null : num.tryParse(v)) : v);
      },
    ),
  );
  Future<void> pickTime(String key) async {
    final now = DateTime.now(),
        prev = DateTime.tryParse('${meta[key]}')?.toLocal();
    final dt = await showDatePicker(
      context: context,
      initialDate: prev ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (dt == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(prev ?? now),
    );
    if (time != null) {
      setState(
        () => set(
          key,
          DateTime(
            dt.year,
            dt.month,
            dt.day,
            time.hour,
            time.minute,
          ).toUtc().toIso8601String(),
        ),
      );
    }
  }

  Future<void> edit([int? index]) async {
    final q = await _open<ExamMap>(
      context,
      _QuestionEditor(
        index == null ? newQuestion() : clone(qs[index]),
        api: widget.api,
        testId: id,
      ),
    );
    if (q != null && mounted) {
      setState(() {
        if (index == null) {
          qs.add(q);
        } else {
          qs[index] = q;
        }
        listDirty = changed = true;
      });
    }
  }

  Future<void> save() async {
    final title = '${meta['title'] ?? ''}'.trim(),
        duration = meta['durationMinutes'];
    if (title.length < 3 || title.length > 250) {
      throw const FormatException('Title must have 3–250 characters.');
    }
    if (duration is! num ||
        duration.toInt() != duration ||
        duration < 1 ||
        duration > 600) {
      throw const FormatException('Duration must be 1–600 whole minutes.');
    }
    final start = DateTime.tryParse('${meta['scheduledStart']}'),
        end = DateTime.tryParse('${meta['scheduledEnd']}');
    if (start != null && end != null && !end.isAfter(start)) {
      throw const FormatException('Closing time must be after opening time.');
    }
    for (final row in [
      ('config', 'submissionGraceSeconds', 0, 120),
      ('security', 'identityRecheckSeconds', 30, 1800),
      ('security', 'warningEscalationThreshold', 1, 50),
      ('security', 'evidenceRetentionDays', 1, 365),
    ]) {
      final map = obj(meta[row.$1]);
      if (map.containsKey(row.$2)) {
        final value = map[row.$2];
        if (value is! int || value < row.$3 || value > row.$4) {
          throw FormatException(
            'Check ${row.$2}: enter a whole number from ${row.$3} to ${row.$4}.',
          );
        }
      }
    }
    if (listDirty) {
      for (var i = 0; i < qs.length; i++) {
        final gap = questionProblem(qs[i]);
        if (gap != null) throw FormatException('Question ${i + 1}: $gap');
      }
    }
    final payload = <String, dynamic>{
      for (final k in [
        'title',
        'description',
        'instructions',
        'subject',
        'scheduledStart',
        'scheduledEnd',
        'passingMarks',
      ])
        k: meta[k],
      if (!locked) ...{
        'durationMinutes': duration.toInt(),
        'examMode': meta['examMode'] ?? 'standard',
        'config': obj(meta['config']),
        'security': obj(meta['security']),
      },
    };
    if (id == null) {
      if (creationUnconfirmed) {
        throw StateError(
          'Return to the test list to verify whether the draft already exists.',
        );
      }
      creationUnconfirmed = true;
      late ExamMap r;
      try {
        r = obj(
          await widget.api.post(
            '$_v/classrooms/${widget.classroom}/tests',
            body: payload,
          ),
        );
      } on ApiException catch (e) {
        if (e.statusCode >= 400 && e.statusCode < 500) {
          creationUnconfirmed = false;
        }
        rethrow;
      }
      if (r['id'] is! String) {
        throw StateError(
          'No test ID returned; check the test list before retrying.',
        );
      }
      id = r['id'];
      creationUnconfirmed = false;
    } else {
      await widget.api.patch('$_v/tests/$id', body: payload);
    }
    if (listDirty && !locked) {
      await widget.api.put(
        '$_v/tests/$id/questions',
        body: qs.map(questionPayload).toList(),
      );
    }
    if (!mounted) return;
    await reload();
    if (mounted && error == null) {
      _toast(context, 'Draft changes saved to NeuroClass.');
    }
  }

  Future<void> ai() async {
    final result = await _open<List<ExamMap>>(
      context,
      _AiDrafts(widget.api, '${meta['subject'] ?? ''}'),
    );
    if (!mounted || result == null || result.isEmpty) return;
    setState(() {
      qs.addAll(result);
      changed = listDirty = true;
    });
  }

  Widget policy(
    String key,
    String title,
    List<String> values,
    String fallback,
  ) => DropdownButtonFormField<String>(
    initialValue: obj(meta['security'])[key]?.toString() ?? fallback,
    decoration: InputDecoration(labelText: title),
    items: [
      for (final value in values)
        DropdownMenuItem(
          value: value,
          child: Text(
            key == 'fullscreenExitPolicy'
                ? const {
                        'flag': 'Warn and continue',
                        'pause': 'Pause until return',
                        'auto_submit': 'Auto-submit the exam',
                      }[value] ??
                      value
                : value.replaceAll('_', ' '),
          ),
        ),
    ],
    onChanged: locked || working ? null : (v) => nested('security', key, v),
  );
  Widget numberSetting(
    String group,
    String key,
    String title,
    int def,
    int min,
    int max,
  ) => TextFormField(
    key: ValueKey('$version-$group-$key'),
    enabled: !locked && !working,
    initialValue: '${obj(meta[group])[key] ?? def}',
    decoration: InputDecoration(labelText: '$title ($min–$max)'),
    keyboardType: TextInputType.number,
    onChanged: (v) {
      final map = obj(meta[group]);
      map[key] = int.tryParse(v);
      set(group, map);
    },
  );
  Widget flag(String group, String key, String label, {bool def = false}) =>
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        value: obj(meta[group])[key] as bool? ?? def,
        title: Text(label),
        onChanged: locked || working ? null : (v) => nested(group, key, v),
      );
  @override
  Widget build(BuildContext c) => PopScope(
    canPop: !changed && !working,
    onPopInvokedWithResult: (ok, res) async {
      if (ok || working) return;
      if (await _confirm(
            c,
            'Discard unsaved edits?',
            'Only the last saved draft will remain.',
            'Discard',
          ) &&
          mounted) {
        setState(() => changed = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.pop(context);
        });
      }
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(id == null ? 'Create assessment' : 'Assessment editor'),
        actions: [
          TextButton(
            onPressed:
                working ||
                    loading ||
                    !loaded ||
                    creationUnconfirmed ||
                    meta['status'] == 'archived'
                ? null
                : () => run(save),
            child: const Text('Save'),
          ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : !loaded
          ? _Issue(error ?? 'Test details unavailable.', retry: reload)
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (working) const LinearProgressIndicator(),
                if (creationUnconfirmed && !working)
                  const Text(
                    'Creation is not confirmed. Return to the list and refresh before creating another test.',
                  ),
                if (error != null)
                  _Issue(error!, retry: id != null && !changed ? reload : null),
                if (locked)
                  const Text(
                    'Question structure is read-only once published or attempted. Duplicate as a draft to make changes.',
                  ),
                field('Test title', 'title'),
                field('Subject', 'subject'),
                field('Description', 'description', lines: 2),
                field('Instructions for students', 'instructions', lines: 3),
                field('Duration in minutes', 'durationMinutes', number: true),
                field('Passing marks (optional)', 'passingMarks', number: true),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: meta['examMode'] as String? ?? 'standard',
                  decoration: const InputDecoration(labelText: 'Exam mode'),
                  items: const [
                    DropdownMenuItem(
                      value: 'standard',
                      child: Text('Standard'),
                    ),
                    DropdownMenuItem(
                      value: 'coding',
                      child: Text('Coding exam'),
                    ),
                  ],
                  onChanged: locked || working
                      ? null
                      : (v) => setState(() => set('examMode', v)),
                ),
                ExpansionTile(
                  title: const Text('Schedule and marking'),
                  children: [
                    for (final kv in {
                      'scheduledStart': 'Opens',
                      'scheduledEnd': 'Closes',
                    }.entries)
                      ListTile(
                        title: Text(kv.value),
                        subtitle: Text(_date(meta[kv.key])),
                        onTap: working ? null : () => pickTime(kv.key),
                        trailing: IconButton(
                          tooltip: 'Clear time',
                          onPressed: working
                              ? null
                              : () => setState(() => set(kv.key, null)),
                          icon: const Icon(Icons.clear),
                        ),
                      ),
                    DropdownButtonFormField<int>(
                      initialValue:
                          (obj(meta['config'])['attemptLimit'] as num?)
                              ?.toInt() ??
                          1,
                      decoration: const InputDecoration(
                        labelText: 'Attempt limit',
                      ),
                      items: [
                        for (var i = 1; i <= 10; i++)
                          DropdownMenuItem(value: i, child: Text('$i')),
                      ],
                      onChanged: locked || working
                          ? null
                          : (v) => nested('config', 'attemptLimit', v),
                    ),
                    for (final e in {
                      'shuffleQuestions': 'Shuffle questions',
                      'shuffleOptions': 'Shuffle choices',
                      'negativeMarking': 'Enable negative marks',
                      'allowBackNavigation': 'Allow previous questions',
                      'releaseResultsImmediately':
                          'Release evaluated marks immediately',
                      'showCorrectAnswers': 'Show answer keys after release',
                    }.entries)
                      flag(
                        'config',
                        e.key,
                        e.value,
                        def: e.key == 'allowBackNavigation',
                      ),
                  ],
                ),
                ExpansionTile(
                  title: const Text('Exam security'),
                  subtitle: const Text(
                    'Browser-only controls require the web exam',
                  ),
                  children: [
                    const Text(
                      'Camera identity, fullscreen, clipboard and tab monitoring cannot be enforced by this native exam screen. Students using these policies continue on the web. Monitoring signals are not proof of misconduct.',
                    ),
                    for (final e in {
                      'requireCamera': 'Require camera',
                      'requireIdentityVerification':
                          'Require identity verification',
                      'liveProctoring': 'Enable live proctoring',
                      'requireFullscreen': 'Require fullscreen',
                      'tabSwitchDetection': 'Detect tab switching',
                      'blockClipboard': 'Restrict clipboard',
                    }.entries)
                      flag(
                        'security',
                        e.key,
                        e.value,
                        def: [
                          'requireFullscreen',
                          'tabSwitchDetection',
                          'blockClipboard',
                        ].contains(e.key),
                      ),
                    if (obj(meta['security'])['requireFullscreen'] !=
                        false) ...[
                      policy(
                        'fullscreenExitPolicy',
                        'When a student exits full screen',
                        ['flag', 'pause', 'auto_submit'],
                        'flag',
                      ),
                      if (obj(meta['security'])['fullscreenExitPolicy'] ==
                          'auto_submit')
                        const Text(
                          'The first recorded exit ends the attempt, even if accidental. Only answers saved on the server count.',
                        ),
                    ],
                  ],
                ),
                ExpansionTile(
                  title: const Text('Advanced policy settings'),
                  children: [
                    flag(
                      'security',
                      'livenessCheck',
                      'Require liveness during identity verification',
                      def: true,
                    ),
                    policy(
                      'proctoringFailurePolicy',
                      'Identity service failure',
                      ['block', 'warn', 'manual_review'],
                      'warn',
                    ),
                    policy('cameraDisconnectPolicy', 'Camera disconnect', [
                      'flag',
                      'pause',
                    ], 'flag'),
                    numberSetting(
                      'config',
                      'submissionGraceSeconds',
                      'In-flight save grace (seconds)',
                      20,
                      0,
                      120,
                    ),
                    numberSetting(
                      'security',
                      'identityRecheckSeconds',
                      'Identity recheck (seconds)',
                      180,
                      30,
                      1800,
                    ),
                    numberSetting(
                      'security',
                      'warningEscalationThreshold',
                      'Warning review threshold',
                      5,
                      1,
                      50,
                    ),
                    numberSetting(
                      'security',
                      'evidenceRetentionDays',
                      'Evidence retention (days)',
                      30,
                      1,
                      365,
                    ),
                  ],
                ),
                const Divider(),
                Text(
                  'Questions (${qs.length})',
                  style: Theme.of(c).textTheme.titleLarge,
                ),
                if (qs.isEmpty)
                  const Text('Add questions to the draft before publishing.'),
                for (var i = 0; i < qs.length; i++)
                  Card(
                    child: ListTile(
                      title: Text('${i + 1}. ${qs[i]['prompt']}'),
                      subtitle: Text(
                        '${questionTypes[qs[i]['type']]} · ${qs[i]['marks']} marks',
                      ),
                      onTap: locked || working ? null : () => edit(i),
                      trailing: locked
                          ? null
                          : PopupMenuButton<String>(
                              onSelected: (v) async {
                                if (v == 'remove' &&
                                    !await _confirm(
                                      c,
                                      'Remove draft question?',
                                      'This takes effect only when you save.',
                                      'Remove',
                                    )) {
                                  return;
                                }
                                if (mounted) {
                                  setState(() {
                                    if (v == 'remove') {
                                      qs.removeAt(i);
                                    } else {
                                      final q = qs.removeAt(i);
                                      qs.insert(i + (v == 'up' ? -1 : 1), q);
                                    }
                                    changed = listDirty = true;
                                  });
                                }
                              },
                              itemBuilder: (_) => [
                                if (i > 0)
                                  const PopupMenuItem(
                                    value: 'up',
                                    child: Text('Move up'),
                                  ),
                                if (i + 1 < qs.length)
                                  const PopupMenuItem(
                                    value: 'down',
                                    child: Text('Move down'),
                                  ),
                                const PopupMenuItem(
                                  value: 'remove',
                                  child: Text('Remove'),
                                ),
                              ],
                            ),
                    ),
                  ),
                if (!locked)
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: working ? null : () => edit(),
                        icon: const Icon(Icons.add),
                        label: const Text('Add question'),
                      ),
                      OutlinedButton.icon(
                        onPressed: working ? null : ai,
                        icon: const Icon(Icons.auto_awesome),
                        label: const Text('AI suggestions'),
                      ),
                    ],
                  ),
                const SizedBox(height: 20),
              ],
            ),
    ),
  );
}

class _AiDrafts extends StatefulWidget {
  final NeuroApi api;
  final String subject;
  const _AiDrafts(this.api, this.subject);
  @override
  State<_AiDrafts> createState() => _AiState();
}

class _AiState extends State<_AiDrafts> {
  String topic = '', difficulty = 'Medium';
  int count = 5;
  bool busy = false;
  String? error;
  List<ExamMap> qs = [];
  final selected = <int>{};
  Future<void> generate() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final r = obj(
        await widget.api.post(
          '/api/ai/generate-test',
          body: {
            'topic': topic.trim(),
            'subject': widget.subject.trim().isEmpty
                ? 'General'
                : widget.subject,
            'difficulty': difficulty,
            'questionCount': count,
            'durationMins': 30,
            'totalMarks': count * 2,
          },
        ),
      );
      final generated = rows(obj(r['test'])['questions'])
          .map(aiCandidate)
          .where((q) => q['prompt'].toString().isNotEmpty)
          .toList();
      if (generated.isEmpty) throw StateError('No usable questions returned.');
      if (mounted) {
        setState(() {
          qs = generated;
          selected.clear();
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: const Text('AI question suggestions')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Nothing is published automatically. Select suggestions, then review each answer key in the editor.',
        ),
        TextField(
          decoration: const InputDecoration(labelText: 'Topic'),
          onChanged: (v) => setState(() => topic = v),
        ),
        DropdownButtonFormField<String>(
          initialValue: difficulty,
          items: [
            for (final x in ['Easy', 'Medium', 'Hard'])
              DropdownMenuItem(value: x, child: Text(x)),
          ],
          onChanged: (v) => setState(() => difficulty = v!),
          decoration: const InputDecoration(labelText: 'Difficulty'),
        ),
        DropdownButtonFormField<int>(
          initialValue: count,
          decoration: const InputDecoration(labelText: 'Number of suggestions'),
          items: [
            for (final i in [1, 3, 5, 10, 15, 20])
              DropdownMenuItem(value: i, child: Text('$i')),
          ],
          onChanged: (v) => setState(() => count = v!),
        ),
        FilledButton(
          onPressed: busy || topic.trim().length < 2 ? null : generate,
          child: Text(busy ? 'Generating…' : 'Generate'),
        ),
        if (error != null) _Issue(error!),
        for (var i = 0; i < qs.length; i++)
          CheckboxListTile(
            value: selected.contains(i),
            onChanged: (v) => setState(() {
              if (v == true) {
                selected.add(i);
              } else {
                selected.remove(i);
              }
            }),
            title: Text(qs[i]['prompt'].toString()),
            subtitle: Text(questionProblem(qs[i]) ?? 'Review before saving'),
          ),
        if (qs.isNotEmpty)
          FilledButton(
            onPressed: selected.isEmpty
                ? null
                : () => Navigator.pop(c, [
                    for (var i = 0; i < qs.length; i++)
                      if (selected.contains(i)) qs[i],
                  ]),
            child: Text('Add ${selected.length} to draft'),
          ),
      ],
    ),
  );
}
