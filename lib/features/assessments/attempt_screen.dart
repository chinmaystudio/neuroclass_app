part of 'assessment_screen.dart';

class _AttemptPage extends StatefulWidget {
  final NeuroApi api;
  final ExamMap state;
  const _AttemptPage(this.api, this.state);
  @override
  State<_AttemptPage> createState() => _AttemptState();
}

class _AttemptState extends State<_AttemptPage> with WidgetsBindingObserver {
  late ExamMap state;
  late NativeAnswerQueue queue;
  int index = 0, epoch = 0;
  bool working = false, saving = false, allowExit = false, checking = false;
  final _secure = const FlutterSecureStorage();
  String? draftKey;
  bool restoring = true, storageWarn = false;
  Future<void>? _writes;
  bool _storeDirty = false;
  String? message;
  String saveNote = 'No unsaved changes';
  Timer? debounce, tick, beat;
  DateTime? origin, deadline;
  final elapsed = Stopwatch();
  String get attempt => obj(state['attempt'])['id'].toString();
  String get status => obj(state['attempt'])['status']?.toString() ?? '';
  bool get eligible => nativeExamEligible(state);
  bool get done => finishedStates.contains(status);
  bool get expired =>
      deadline != null &&
      origin != null &&
      !deadline!.isAfter(origin!.add(elapsed.elapsed));
  @override
  void initState() {
    super.initState();
    state = widget.state;
    queue = NativeAnswerQueue(
      (id, v) async => obj(
        await widget.api.put('$_v/attempts/$attempt/answers/$id', body: v),
      ),
    )..seed(obj(state['answers']));
    anchor(state);
    WidgetsBinding.instance.addObserver(this);
    final uid = widget.api.client.auth.currentUser?.id;
    if (uid != null) draftKey = 'nc:exam:v1:$uid:$attempt';
    unawaited(restore());
    tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && !done && eligible) setState(() {});
    });
    beat = Timer.periodic(const Duration(seconds: 20), (_) => heartbeat());
  }

  Future<void> restore() async {
    try {
      if (draftKey != null && (eligible || done)) {
        final raw = await _secure.read(key: draftKey!);
        if (raw != null && mounted) {
          final cache = obj(jsonDecode(raw));
          queue.restore(cache);
          epoch++;
          if (queue.pending.isNotEmpty) {
            saveNote = done
                ? 'The server confirms submission. Unacknowledged edits remain on this device.'
                : queue.conflicts.isEmpty
                ? 'Unsaved answers restored from this device'
                : 'Restored edits conflict with the saved copy';
          }
        }
      }
    } catch (_) {
      storageWarn = true;
    } finally {
      if (mounted) setState(() => restoring = false);
    }
  }

  Future<void> persist() {
    if (draftKey == null) return Future.value();
    _storeDirty = true;
    return _writes ??= _persistLatest().whenComplete(() => _writes = null);
  }

  Future<void> _persistLatest() async {
    while (_storeDirty) {
      _storeDirty = false;
      final key = draftKey!;
      try {
        if (queue.pending.isEmpty) {
          await _secure.delete(key: key);
        } else {
          await _secure.write(key: key, value: jsonEncode(queue.snapshot()));
        }
      } catch (_) {
        if (mounted && !storageWarn) setState(() => storageWarn = true);
      }
    }
  }

  Future<void> resolve(String id, bool keep) async {
    if (keep &&
        !await _confirm(
          context,
          'Replace saved answer?',
          'The server has a different response for this question. Use the edited answer shown on this device instead?',
          'Use local answer',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      queue.resolve(id, keep);
      epoch++;
      message = null;
    });
    await persist();
    if (keep && queue.conflicts.isEmpty) await flush();
  }

  void anchor(ExamMap s) {
    origin = DateTime.tryParse('${s['serverTime']}');
    deadline = DateTime.tryParse('${obj(s['attempt'])['expiresAt']}');
    elapsed
      ..reset()
      ..start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      unawaited(heartbeat());
    } else if (s == AppLifecycleState.paused && eligible && !done) {
      unawaited(flush());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    debounce?.cancel();
    tick?.cancel();
    beat?.cancel();
    elapsed.stop();
    super.dispose();
  }

  void finished(ExamMap a) {
    if (!mounted) return;
    setState(() {
      state = {
        ...state,
        'attempt': {...obj(state['attempt']), ...a},
      };
      saveNote = queue.pending.isEmpty
          ? 'Submission confirmed by server.'
          : 'Submission confirmed; some edits were not acknowledged.';
      message = null;
    });
    debounce?.cancel();
    beat?.cancel();
  }

  Future<void> heartbeat() async {
    if (!eligible || done || checking || working || status != 'in_progress') {
      return;
    }
    checking = true;
    try {
      final r = obj(
        await widget.api.post(
          '$_v/attempts/$attempt/heartbeat',
          body: {
            'cameraStatus': 'not_required',
            'fullscreen': false,
            'visible':
                WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed,
          },
        ),
      );
      if (!mounted) return;
      if (finishedStates.contains(r['status'])) {
        finished({'status': r['status']});
        return;
      }
      if (r['serverTime'] != null) {
        origin = DateTime.tryParse('${r['serverTime']}');
        if (r['expiresAt'] != null) {
          deadline = DateTime.tryParse('${r['expiresAt']}');
        }
        elapsed
          ..reset()
          ..start();
      }
      if (mounted) setState(() {});
    } catch (_) {
      /* Timer is anchored to the last confirmed server time; no fabricated receipt. */
    } finally {
      checking = false;
    }
  }

  void edit(String id, dynamic response, {bool? mark}) {
    if (working || expired || done) return;
    queue.edit(id, response, marked: mark);
    setState(() {
      saveNote = 'Unsaved changes';
      message = null;
    });
    unawaited(persist());
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 650), () => flush());
  }

  Future<bool> flush() async {
    debounce?.cancel();
    if (!mounted) return false;
    if (queue.pending.isEmpty) return true;
    setState(() {
      saving = true;
      saveNote = 'Saving…';
    });
    try {
      await queue.flush();
      await persist();
      if (mounted) {
        setState(
          () => saveNote = queue.pending.isEmpty
              ? 'Cloud save confirmed'
              : 'More changes to save',
        );
      }
      return queue.pending.isEmpty;
    } catch (e) {
      if (mounted) {
        setState(() {
          saveNote = 'Not saved — keep this screen open';
          message = '$e';
        });
      }
      return false;
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> reload() async {
    if (working) return;
    if (!mounted) return;
    setState(() => working = true);
    try {
      debounce?.cancel();
      await queue.waitForStartedSave();
      final cached = queue.snapshot();
      final next = obj(await widget.api.get('$_v/attempts/$attempt'));
      if (!mounted) return;
      setState(() {
        state = next;
        if (!finishedStates.contains(obj(next['attempt'])['status'])) {
          queue = NativeAnswerQueue(
            (id, v) async => obj(
              await widget.api.put(
                '$_v/attempts/$attempt/answers/$id',
                body: v,
              ),
            ),
          )..seed(obj(next['answers']));
          queue.restore(cached);
        }
        epoch++;
        message = null;
        saveNote = done && queue.pending.isNotEmpty
            ? 'The server confirms submission; some local edits were not acknowledged.'
            : queue.conflicts.isNotEmpty
            ? 'Review the local and server answers below.'
            : queue.pending.isNotEmpty
            ? 'Local edits retained. Retry saving.'
            : 'Saved copy loaded';
        anchor(next);
      });
      await persist();
    } catch (e) {
      if (mounted) setState(() => message = '$e');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> submit() async {
    if (working || done) return;
    if (!await _confirm(
          context,
          'Submit exam?',
          'Your saved responses will be final. The app will verify them against the server before submitting.',
          'Submit',
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      working = true;
      message = null;
    });
    try {
      if (!await flush()) return;
      final snapshot = obj(await widget.api.get('$_v/attempts/$attempt'));
      final a = obj(snapshot['attempt']);
      if (finishedStates.contains(a['status'])) {
        finished(a);
        return;
      }
      if (a['status'] != 'in_progress' || !nativeExamEligible(snapshot)) {
        throw StateError(
          'Unable to verify that this native attempt is still open.',
        );
      }
      if (!queue.agreesWith(obj(snapshot['answers']))) {
        throw StateError(
          'The saved answers differ from this screen. Review the server copy before submitting.',
        );
      }
      final result = obj(
        await widget.api.post('$_v/attempts/$attempt/submit', body: {}),
      );
      if (result['attemptId'] != attempt ||
          !finishedStates.contains(result['status']) ||
          result['submittedAt'] == null) {
        throw StateError(
          'No server receipt yet. Check the attempt status before retrying.',
        );
      }
      final receipt = obj(result['receipt']);
      final revisions = receipt['answerRevisions'];
      final matched = revisions is Map
          ? queue.retainReceiptDisagreements(obj(revisions))
          : null;
      if (matched == false) await persist();
      finished({
        'status': result['status'],
        'submittedAt': result['submittedAt'],
      });
      if (mounted && matched != true) {
        setState(
          () => saveNote = matched == null
              ? 'The server confirmed submission without a per-answer receipt.'
              : 'Submission confirmed, but the receipt differs from this device. Contact your teacher. Do not resubmit.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => message = 'Submission is not confirmed: $e');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> move(int next) async {
    if (working || next < 0 || next >= rows(state['questions']).length) return;
    if (await flush() && mounted) setState(() => index = next);
  }

  String clock() {
    if (deadline == null || origin == null) return 'Server timer';
    final s = deadline!
        .difference(origin!.add(elapsed.elapsed))
        .inSeconds
        .clamp(0, 999999);
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')} remaining';
  }

  @override
  Widget build(BuildContext c) {
    final a = obj(state['attempt']), t = obj(state['test']);
    final qs = rows(state['questions']);
    final canEdit = !expired && !done && !working && !restoring;
    return PopScope(
      canPop: allowExit || (!working && !saving && queue.pending.isEmpty),
      onPopInvokedWithResult: (ok, res) async {
        if (ok || working || saving) return;
        if (await _confirm(
              c,
              'Leave without saving?',
              'Only confirmed cloud saves count. Local recovery may be unavailable on another device. The server timer continues.',
              'Leave',
            ) &&
            mounted) {
          setState(() => allowExit = true);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) Navigator.pop(context);
          });
        }
      },
      child: Scaffold(
        appBar: AppBar(title: Text('${t['title'] ?? 'Exam'}')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (done) ...[
              const Icon(Icons.task_alt, size: 48),
              Text(
                'Submission confirmed',
                style: Theme.of(c).textTheme.headlineSmall,
              ),
              if (a['submittedAt'] != null)
                Text('Server receipt: ${_date(a['submittedAt'])}'),
              Text(saveNote),
              FilledButton(
                onPressed: () => _open(c, _StudentResult(widget.api, attempt)),
                child: const Text('View result'),
              ),
            ] else if (!eligible || status != 'in_progress') ...[
              Text(
                'Continue in the web exam',
                style: Theme.of(c).textTheme.titleLarge,
              ),
              const Text(
                'This exam requires browser setup, restricted navigation, or security checks that this native screen cannot perform. Use the same account in the web portal and resume the existing test. If your phone cannot provide the required checks, use a supported desktop browser.',
              ),
              FilledButton(
                onPressed: () => _web(c, false),
                child: const Text('Open web tests'),
              ),
            ] else ...[
              if (restoring) const LinearProgressIndicator(),
              if (storageWarn)
                const Text(
                  'Encrypted draft storage is unavailable. Keep this screen open until cloud save is confirmed.',
                ),
              for (final k in queue.conflicts.keys)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Saved-answer conflict: question ${qs.indexWhere((q) => q['id'] == k) + 1}',
                        ),
                        Text(
                          'Server copy: ${_response(queue.conflicts[k]?['response'], qs.firstWhere((q) => q['id'] == k, orElse: () => {}))}',
                        ),
                        Text(
                          'Local edit: ${_response(queue.pending[k]?['response'], qs.firstWhere((q) => q['id'] == k, orElse: () => {}))}',
                        ),
                        Wrap(
                          children: [
                            TextButton(
                              onPressed: working
                                  ? null
                                  : () => resolve(k, false),
                              child: const Text('Keep server copy'),
                            ),
                            TextButton(
                              onPressed: working
                                  ? null
                                  : () => resolve(k, true),
                              child: const Text('Use local edit'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              Text(clock(), style: Theme.of(c).textTheme.titleMedium),
              Text(saveNote, semanticsLabel: 'Answer save status: $saveNote'),
              if (message != null)
                _Issue(message!, retry: working ? null : () => flush()),
              if (working || saving) const LinearProgressIndicator(),
              if (expired)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        const Text(
                          'Time has elapsed. Only the server can confirm final submission. Check the saved attempt.',
                        ),
                        OutlinedButton(
                          onPressed: working ? null : reload,
                          child: const Text('Check server status'),
                        ),
                      ],
                    ),
                  ),
                ),
              if (qs.isNotEmpty && index < qs.length) ...[
                Text(
                  'Question ${index + 1} of ${qs.length}',
                  style: Theme.of(c).textTheme.labelLarge,
                ),
                Text(
                  '${qs[index]['prompt']}',
                  style: Theme.of(c).textTheme.titleLarge,
                ),
                Text(
                  '${questionTypes[qs[index]['type']] ?? 'Question'} · ${qs[index]['marks']} marks',
                ),
                _AnswerView(
                  key: ValueKey('$epoch-${qs[index]['id']}'),
                  api: widget.api,
                  attempt: attempt,
                  q: qs[index],
                  value: obj(queue.answers[qs[index]['id']])['response'],
                  enabled: canEdit,
                  onChange: (v) => edit(qs[index]['id'].toString(), v),
                ),
                CheckboxListTile(
                  title: const Text('Mark for review'),
                  value:
                      queue.answers[qs[index]['id']]?['markedForReview'] ==
                      true,
                  onChanged: !canEdit
                      ? null
                      : (v) => edit(
                          qs[index]['id'].toString(),
                          queue.answers[qs[index]['id']]?['response'],
                          mark: v,
                        ),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    if (t['allowBackNavigation'] != false)
                      OutlinedButton(
                        onPressed: index > 0 && canEdit
                            ? () => move(index - 1)
                            : null,
                        child: const Text('Previous'),
                      ),
                    if (index + 1 < qs.length)
                      FilledButton(
                        onPressed: canEdit ? () => move(index + 1) : null,
                        child: const Text('Save and next'),
                      ),
                  ],
                ),
              ] else
                const Text(
                  'No questions were returned. Reload the saved copy.',
                ),
              const Divider(),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: working || saving ? null : reload,
                    child: const Text('Reload saved copy'),
                  ),
                  if (!expired)
                    FilledButton.icon(
                      onPressed: working || restoring || qs.isEmpty
                          ? null
                          : submit,
                      icon: const Icon(Icons.send),
                      label: const Text('Submit exam'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AnswerView extends StatefulWidget {
  final NeuroApi api;
  final String attempt;
  final ExamMap q;
  final dynamic value;
  final bool enabled;
  final bool teacher;
  final ValueChanged<dynamic> onChange;
  const _AnswerView({
    super.key,
    required this.api,
    required this.attempt,
    required this.q,
    required this.value,
    required this.enabled,
    this.teacher = false,
    required this.onChange,
  });
  @override
  State<_AnswerView> createState() => _AnswerState();
}

class _AnswerState extends State<_AnswerView> {
  late String lang, source;
  final codeDrafts = <String, String>{};
  String stdin = '', output = '';
  bool running = false;
  @override
  void initState() {
    super.initState();
    final coding = obj(widget.q['coding']),
        langs = (coding['languages'] as List? ?? []);
    lang =
        obj(widget.value)['language']?.toString() ??
        (langs.isEmpty ? 'python' : langs.first.toString());
    source =
        obj(widget.value)['source']?.toString() ??
        obj(coding['starterCode'])[lang]?.toString() ??
        '';
  }

  Future<void> run(String mode) async {
    if (!widget.enabled || running) return;
    setState(() {
      running = true;
      output = '';
    });
    try {
      final r = obj(
        await widget.api.post(
          '$_v/code/run',
          body: {
            'contextType': widget.teacher ? 'teacher_question' : 'test_attempt',
            'contextId': widget.attempt,
            'questionId': widget.q['id'],
            'language': lang,
            'source': source,
            'mode': mode,
            if (mode == 'custom') 'stdin': stdin,
          },
        ),
      );
      if (mounted) {
        setState(() {
          if (mode == 'custom') {
            final x = obj(r['run']);
            output =
                '${x['status'] ?? 'No status'}\n${x['stdout'] ?? ''}\n${x['stderr'] ?? ''}\n${x['compileOutput'] ?? ''}';
          } else {
            output =
                '${r['passed'] ?? 0}/${r['total'] ?? 0} cases passed\n${r['compileError'] ?? ''}\n${rows(r['results']).where((x) => x['hidden'] != true).map((x) => "${x['passed'] == true ? 'Passed' : 'Not passed'} · ${x['status']}\nExpected: ${x['expectedOutput'] ?? ''}\nOutput: ${x['stdout'] ?? ''}").join('\n')}';
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => output = 'Runner did not provide a verdict: $e');
      }
    } finally {
      if (mounted) setState(() => running = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final q = widget.q, t = q['type'], v = obj(widget.value);
    if (['mcq', 'multiple_select', 'true_false'].contains(t)) {
      final selected = (v['optionIds'] as List? ?? []);
      return Column(
        children: [
          for (final o in rows(q['options']))
            CheckboxListTile(
              value: selected.contains(o['id']),
              title: Text('${o['text']}'),
              onChanged: !widget.enabled
                  ? null
                  : (checked) {
                      final ids = t == 'multiple_select'
                          ? [
                              ...selected.where((x) => x != o['id']),
                              if (checked == true) o['id'],
                            ]
                          : [if (checked == true) o['id']];
                      widget.onChange({'optionIds': ids});
                    },
            ),
        ],
      );
    }
    if (t == 'file_upload') {
      return const Text(
        'File submissions are collected through classroom assignments, not this exam screen. Ask your teacher where to upload the file.',
      );
    }
    if (t == 'coding') {
      final langs = (obj(q['coding'])['languages'] as List? ?? [])
          .map((x) => x.toString())
          .toList();
      return Column(
        children: [
          DropdownButtonFormField<String>(
            initialValue: langs.contains(lang) ? lang : null,
            decoration: const InputDecoration(labelText: 'Language'),
            items: [
              for (final x in langs) DropdownMenuItem(value: x, child: Text(x)),
            ],
            onChanged: widget.enabled
                ? (x) {
                    if (x == null) return;
                    codeDrafts[lang] = source;
                    setState(() {
                      lang = x;
                      source =
                          codeDrafts[x] ??
                          obj(obj(q['coding'])['starterCode'])[x]?.toString() ??
                          '';
                    });
                    widget.onChange({'language': lang, 'source': source});
                  }
                : null,
          ),
          TextFormField(
            key: ValueKey('source-$lang'),
            initialValue: source,
            enabled: widget.enabled,
            minLines: 7,
            maxLines: 18,
            autocorrect: false,
            enableSuggestions: false,
            style: const TextStyle(fontFamily: 'monospace'),
            decoration: const InputDecoration(
              labelText: 'Source code',
              border: OutlineInputBorder(),
            ),
            onChanged: (x) {
              source = x;
              widget.onChange({'language': lang, 'source': source});
            },
          ),
          TextFormField(
            enabled: widget.enabled,
            decoration: const InputDecoration(labelText: 'Custom input'),
            onChanged: (x) => stdin = x,
          ),
          if (rows(obj(q['coding'])['sampleTestCases']).isNotEmpty)
            ExpansionTile(
              title: const Text('Sample input and expected output'),
              children: [
                for (final tc in rows(obj(q['coding'])['sampleTestCases']))
                  ListTile(
                    title: Text('Input: ${tc['input']}'),
                    subtitle: Text('Expected: ${tc['expectedOutput']}'),
                  ),
              ],
            ),
          Wrap(
            spacing: 8,
            children: [
              if (widget.teacher)
                OutlinedButton(
                  onPressed: widget.enabled && !running
                      ? () => run('all')
                      : null,
                  child: const Text('Check all saved cases'),
                ),
              OutlinedButton(
                onPressed: widget.enabled && !running
                    ? () => run('samples')
                    : null,
                child: const Text('Run samples'),
              ),
              OutlinedButton(
                onPressed: widget.enabled && !running
                    ? () => run('custom')
                    : null,
                child: const Text('Run custom input'),
              ),
            ],
          ),
          if (running) const LinearProgressIndicator(),
          if (output.isNotEmpty) SelectableText(output),
        ],
      );
    }
    final numerical = t == 'numerical';
    return TextFormField(
      enabled: widget.enabled,
      initialValue: '${v[numerical ? 'value' : 'text'] ?? ''}',
      minLines: t == 'long_answer' ? 5 : 1,
      maxLines: t == 'long_answer' ? 16 : 1,
      keyboardType: numerical
          ? const TextInputType.numberWithOptions(decimal: true, signed: true)
          : null,
      decoration: const InputDecoration(
        labelText: 'Your answer',
        border: OutlineInputBorder(),
      ),
      onChanged: (x) => widget.onChange({numerical ? 'value' : 'text': x}),
    );
  }
}
