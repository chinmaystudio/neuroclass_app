part of 'assessment_screen.dart';

class _QuestionEditor extends StatefulWidget {
  final ExamMap initial;
  final NeuroApi api;
  final String? testId;
  const _QuestionEditor(this.initial, {required this.api, this.testId});
  @override
  State<_QuestionEditor> createState() => _QState();
}

class _QState extends State<_QuestionEditor> {
  late ExamMap q;
  String? error;
  int epoch = 0;
  @override
  void initState() {
    super.initState();
    q = clone(widget.initial);
    q['options'] = rows(q['options']);
    q['testCases'] = rows(q['testCases']);
    q['coding'] = obj(q['coding']);
  }

  Widget input(
    String key,
    String title,
    dynamic value,
    ValueChanged<String> on, {
    int lines = 1,
    bool num = false,
  }) => Padding(
    padding: const EdgeInsets.only(top: 9),
    child: TextFormField(
      key: ValueKey('$epoch:$key'),
      initialValue: '${value ?? ''}',
      maxLines: lines,
      keyboardType: num
          ? const TextInputType.numberWithOptions(decimal: true, signed: true)
          : null,
      decoration: InputDecoration(
        labelText: title,
        border: const OutlineInputBorder(),
      ),
      onChanged: on,
    ),
  );
  Widget changeBool(String key, String label) => SwitchListTile.adaptive(
    title: Text(label),
    value: q[key] == true,
    onChanged: (v) => setState(() => q[key] = v),
  );
  void type(String t) {
    setState(() {
      final old = q;
      q = newQuestion(t)
        ..['prompt'] = old['prompt']
        ..['marks'] = old['marks']
        ..['negativeMarks'] = old['negativeMarks'];
      if (old['id'] != null) q['id'] = old['id'];
      q['options'] = rows(q['options']);
      q['testCases'] = rows(q['testCases']);
      epoch++;
      error = null;
    });
  }

  void save() {
    final issue = questionProblem(q);
    if (issue != null) {
      setState(() => error = issue);
      return;
    }
    Navigator.pop(context, questionPayload(q));
  }

  @override
  Widget build(BuildContext c) {
    final t = q['type'].toString(),
        options = q['options'] as List,
        cases = q['testCases'] as List,
        coding = q['coding'] as Map;
    final langs = (coding['languages'] as List?) ?? <dynamic>[];
    final starter = obj(coding['starterCode']);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Question editor'),
        actions: [
          TextButton(onPressed: save, child: const Text('Use question')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (error != null) _Issue(error!),
          DropdownButtonFormField<String>(
            initialValue: t,
            decoration: const InputDecoration(labelText: 'Question type'),
            items: [
              for (final e in questionTypes.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) {
              if (v != null && v != t) type(v);
            },
          ),
          input(
            'prompt',
            'Question',
            q['prompt'],
            (v) => q['prompt'] = v,
            lines: 3,
          ),
          Row(
            children: [
              Expanded(
                child: input(
                  'marks',
                  'Marks',
                  q['marks'],
                  (v) => q['marks'] = double.tryParse(v),
                  num: true,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: input(
                  'negative',
                  'Negative marks',
                  q['negativeMarks'],
                  (v) => q['negativeMarks'] = double.tryParse(v),
                  num: true,
                ),
              ),
            ],
          ),
          if (['mcq', 'true_false', 'multiple_select'].contains(t)) ...[
            const Text('Answer options · check the correct answer(s)'),
            for (var i = 0; i < options.length; i++)
              Row(
                children: [
                  Checkbox(
                    value: options[i]['isCorrect'] == true,
                    semanticLabel: 'Option ${i + 1} is correct',
                    onChanged: (v) => setState(() {
                      if (t != 'multiple_select') {
                        for (final o in options) {
                          o['isCorrect'] = false;
                        }
                      }
                      options[i]['isCorrect'] = v == true;
                    }),
                  ),
                  Expanded(
                    child: t == 'true_false'
                        ? Text(options[i]['text'].toString())
                        : input(
                            'opt$i',
                            'Option ${i + 1}',
                            options[i]['text'],
                            (v) => options[i]['text'] = v,
                          ),
                  ),
                  if (t != 'true_false')
                    IconButton(
                      tooltip: 'Remove option',
                      onPressed: options.length > 2
                          ? () => setState(() {
                              options.removeAt(i);
                              epoch++;
                            })
                          : null,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                ],
              ),
            if (t != 'true_false')
              TextButton(
                onPressed: options.length >= 12
                    ? null
                    : () => setState(
                        () => options.add({'text': '', 'isCorrect': false}),
                      ),
                child: const Text('Add option'),
              ),
            if (t == 'multiple_select')
              changeBool('partialCredit', 'Allow partial credit'),
          ],
          if (['short_answer', 'fill_blank'].contains(t)) ...[
            input(
              'accepted',
              'Accepted answers (one per line)',
              (q['acceptedAnswers'] as List? ?? []).join('\n'),
              (v) => q['acceptedAnswers'] = v
                  .split('\n')
                  .map((x) => x.trim())
                  .where((x) => x.isNotEmpty)
                  .toList(),
              lines: 3,
            ),
            changeBool('caseSensitive', 'Case-sensitive match'),
          ],
          if (t == 'numerical') ...[
            input(
              'numeric',
              'Correct number',
              q['numericAnswer'],
              (v) => q['numericAnswer'] = num.tryParse(v),
              num: true,
            ),
            input(
              'tol',
              'Tolerance',
              q['numericTolerance'],
              (v) => q['numericTolerance'] = num.tryParse(v),
              num: true,
            ),
          ],
          if (t == 'long_answer' || t == 'file_upload')
            input(
              'model',
              'Model answer or marking notes',
              q['modelAnswer'],
              (v) => q['modelAnswer'] = v,
              lines: 4,
            ),
          if (t == 'file_upload')
            const Text(
              'The current exam API has no question-file upload endpoint. Use a classroom assignment to collect the actual file.',
            ),
          if (t == 'coding') ...[
            if (widget.testId != null &&
                widget.initial['id'] != null &&
                widget.initial['type'] == 'coding')
              OutlinedButton.icon(
                icon: const Icon(Icons.play_arrow),
                label: const Text('Check saved cases with reference code'),
                onPressed: () => _open(
                  c,
                  Scaffold(
                    appBar: AppBar(title: const Text('Reference solution')),
                    body: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        const Text(
                          'This runs against saved cases, not unsaved edits. Your reference program is not added to the student question.',
                        ),
                        _AnswerView(
                          api: widget.api,
                          attempt: widget.testId!,
                          q: widget.initial,
                          value: null,
                          enabled: true,
                          teacher: true,
                          onChange: (_) {},
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 12),
            const Text('Allowed languages'),
            Wrap(
              spacing: 5,
              children: [
                for (final lang in codeLanguages)
                  FilterChip(
                    label: Text(lang),
                    selected: langs.contains(lang),
                    onSelected: (v) => setState(() {
                      coding['languages'] = [
                        ...langs.where((x) => x != lang),
                        if (v) lang,
                      ];
                    }),
                  ),
              ],
            ),
            for (final l in langs)
              input('starter-$l', 'Starter code · $l', starter[l], (v) {
                coding['starterCode'] = {
                  ...obj(coding['starterCode']),
                  '$l': v,
                };
              }, lines: 3),
            input(
              'cpu',
              'Time limit (500–10000 ms)',
              coding['timeLimitMs'] ?? 3000,
              (v) => coding['timeLimitMs'] = int.tryParse(v),
              num: true,
            ),
            input(
              'mem',
              'Memory (32–512 MB)',
              coding['memoryLimitMb'] ?? 256,
              (v) => coding['memoryLimitMb'] = int.tryParse(v),
              num: true,
            ),
            Text(
              'Test cases · ${cases.length}',
              style: Theme.of(c).textTheme.titleMedium,
            ),
            for (var i = 0; i < cases.length; i++)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text('Case ${i + 1}')),
                          IconButton(
                            tooltip: 'Remove case',
                            onPressed: () => setState(() {
                              cases.removeAt(i);
                              epoch++;
                            }),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                      input(
                        'in$i',
                        'Standard input',
                        cases[i]['input'],
                        (v) => cases[i]['input'] = v,
                        lines: 2,
                      ),
                      input(
                        'out$i',
                        'Expected output',
                        cases[i]['expectedOutput'],
                        (v) => cases[i]['expectedOutput'] = v,
                        lines: 2,
                      ),
                      input(
                        'w$i',
                        'Weight',
                        cases[i]['weight'],
                        (v) => cases[i]['weight'] = num.tryParse(v),
                        num: true,
                      ),
                      SwitchListTile.adaptive(
                        value: cases[i]['isHidden'] == true,
                        title: const Text('Hidden from students'),
                        onChanged: (v) =>
                            setState(() => cases[i]['isHidden'] = v),
                      ),
                    ],
                  ),
                ),
              ),
            OutlinedButton(
              onPressed: cases.length >= 50
                  ? null
                  : () => setState(
                      () => cases.add({
                        'input': '',
                        'expectedOutput': '',
                        'isHidden': cases.isNotEmpty,
                        'weight': 1,
                      }),
                    ),
              child: const Text('Add test case'),
            ),
          ],
          input(
            'explanation',
            'Explanation (optional)',
            q['explanation'],
            (v) => q['explanation'] = v,
            lines: 2,
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: save,
            child: const Text('Use question in draft'),
          ),
        ],
      ),
    );
  }
}
