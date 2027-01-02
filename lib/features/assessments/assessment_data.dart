import 'dart:convert';

typedef ExamMap = Map<String, dynamic>;
ExamMap obj(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<ExamMap> rows(dynamic v) => v is List
    ? v.whereType<Map>().map((x) => Map<String, dynamic>.from(x)).toList()
    : <ExamMap>[];
ExamMap clone(ExamMap m) => obj(jsonDecode(jsonEncode(m)));
const questionTypes = {
  'mcq': 'Single choice',
  'multiple_select': 'Multiple select',
  'true_false': 'True / false',
  'short_answer': 'Short answer',
  'fill_blank': 'Fill in the blank',
  'long_answer': 'Written answer',
  'numerical': 'Numerical',
  'coding': 'Coding',
  'file_upload': 'File submission',
};
const codeLanguages = [
  'python',
  'javascript',
  'typescript',
  'c',
  'cpp',
  'java',
  'csharp',
  'go',
  'rust',
  'php',
  'ruby',
  'kotlin',
  'swift',
];
bool nativeListEligible(ExamMap test) {
  final req = obj(test['requirements']);
  return (req['desktopMode'] == null || req['desktopMode'] == 'online') &&
      (test['desktopMode'] == null || test['desktopMode'] == 'online') &&
      req['browserOnly'] != true &&
      test['proctored'] == false &&
      req['camera'] == false &&
      req['identity'] == false &&
      req['fullscreen'] == false;
}

bool nativeExamEligible(ExamMap state) {
  final test = obj(state['test']);
  if (test['allowBackNavigation'] == false ||
      obj(test['security'])['singleDevice'] == true ||
      obj(test['security'])['watermark'] == true) {
    return false; // No cross-device navigation cursor on this API.
  }
  final security = obj(test['security']);
  if (security['desktopMode'] != null && security['desktopMode'] != 'online') {
    return false;
  }
  // Missing policies are not permission to silently skip them on a native device.
  return [
    'requireCamera',
    'requireIdentityVerification',
    'requireFullscreen',
    'liveProctoring',
    'blockClipboard',
    'tabSwitchDetection',
  ].every((k) => security[k] == false);
}

// Older submission receipts used answerRevisions. Verify the attempt binding
// whenever the API supplies it and keep a missing revision map unconfirmed.
ExamMap? receiptRevisions(ExamMap receipt, String attempt) {
  if (receipt.containsKey('attemptId') && receipt['attemptId'] != attempt) {
    return null;
  }
  final revisions = receipt['revisions'] ?? receipt['answerRevisions'];
  if (revisions is! Map || revisions.values.any((v) => v is! int || v < 0)) {
    return null;
  }
  return obj(revisions);
}

bool sameAnswer(dynamic a, dynamic b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && sameAnswer(a[k], b[k]));
  }
  if (a is List && b is List) {
    return a.length == b.length &&
        List.generate(a.length, (i) => sameAnswer(a[i], b[i])).every((v) => v);
  }
  return a == b;
}

const finishedStates = {'submitted', 'auto_submitted', 'evaluated', 'flagged'};
ExamMap newQuestion([String type = 'mcq']) => {
  'type': type,
  'prompt': '',
  'marks': 1,
  'negativeMarks': 0,
  'options': type == 'true_false'
      ? [
          {'text': 'True', 'isCorrect': true},
          {'text': 'False', 'isCorrect': false},
        ]
      : [
          {'text': '', 'isCorrect': false},
          {'text': '', 'isCorrect': false},
        ],
  'acceptedAnswers': <String>[],
  'caseSensitive': false,
  'partialCredit': false,
  'numericTolerance': 0,
  'coding': {
    'languages': ['python'],
    'starterCode': <String, String>{},
    'timeLimitMs': 3000,
    'memoryLimitMb': 256,
  },
  'testCases': <ExamMap>[],
};
ExamMap aiCandidate(ExamMap g) {
  final opts = (g['options'] is List ? g['options'] as List : [])
      .map((x) => x.toString().trim())
      .where((s) => s.isNotEmpty)
      .toList();
  final answer = (g['correctAnswer'] ?? '').toString().trim();
  final q = newQuestion(
    opts.length >= 2
        ? 'mcq'
        : (answer.isNotEmpty && answer.length <= 120
              ? 'short_answer'
              : 'long_answer'),
  );
  q['prompt'] = (g['text'] ?? g['question'] ?? '').toString().trim();
  q['marks'] = num.tryParse('${g['marks']}') ?? 1;
  q['explanation'] = g['explanation'];
  if (opts.length >= 2) {
    q['options'] = opts
        .map(
          (o) => {
            'text': o,
            'isCorrect':
                answer.isNotEmpty && o.toLowerCase() == answer.toLowerCase(),
          },
        )
        .toList();
  } else if (answer.isNotEmpty) {
    q['acceptedAnswers'] = [answer];
    q['modelAnswer'] = answer;
  }
  return q;
}

String? questionProblem(ExamMap q) {
  final t = q['type'];
  if (!questionTypes.containsKey(t)) return 'Unknown question type.';
  if ((q['prompt'] ?? '').toString().trim().isEmpty) return 'Enter a question.';
  if (q['prompt'].toString().length > 20000) {
    return 'Keep the question under 20,001 characters.';
  }
  final m = num.tryParse('${q['marks']}'),
      neg = num.tryParse('${q['negativeMarks'] ?? 0}');
  if (m == null ||
      !m.isFinite ||
      m < 0 ||
      m > 1000 ||
      neg == null ||
      !neg.isFinite ||
      neg < 0 ||
      neg > m) {
    return 'Check the marks and negative marks.';
  }
  if (['mcq', 'multiple_select', 'true_false'].contains(t)) {
    final o = rows(q['options']),
        n = o.where((x) => x['isCorrect'] == true).length;
    if (o.length < 2 ||
        o.length > 12 ||
        o.any((x) => (x['text'] ?? '').toString().trim().isEmpty)) {
      return 'Enter 2–12 nonempty options.';
    }
    if (n == 0 || (t != 'multiple_select' && n != 1)) {
      return 'Select the correct answer(s).';
    }
  }
  if (['short_answer', 'fill_blank'].contains(t) &&
      (q['acceptedAnswers'] is! List ||
          (q['acceptedAnswers'] as List).isEmpty)) {
    return 'Add at least one accepted answer.';
  }
  if (['short_answer', 'fill_blank'].contains(t)) {
    final a = q['acceptedAnswers'] as List;
    if (a.length > 20 ||
        a.any(
          (x) => x.toString().trim().isEmpty || x.toString().length > 2000,
        )) {
      return 'Use 1–20 nonempty accepted answers, up to 2,000 characters each.';
    }
  }
  if (t == 'numerical' &&
      (q['numericAnswer'] is! num ||
          !(q['numericAnswer'] as num).isFinite ||
          q['numericTolerance'] is! num ||
          !(q['numericTolerance'] as num).isFinite ||
          (q['numericTolerance'] as num) > 1e9 ||
          (q['numericTolerance'] as num) < 0)) {
    return 'Check the numerical answer and tolerance.';
  }
  if (t == 'coding') {
    final c = obj(q['coding']), tc = rows(q['testCases']);
    final cpu = c.containsKey('timeLimitMs') ? c['timeLimitMs'] : 3000,
        mem = c.containsKey('memoryLimitMb') ? c['memoryLimitMb'] : 256;
    if (cpu is! int ||
        cpu < 500 ||
        cpu > 10000 ||
        mem is! int ||
        mem < 32 ||
        mem > 512) {
      return 'Check the allowed coding time and memory limits.';
    }
    if (c['languages'] is! List || (c['languages'] as List).isEmpty) {
      return 'Select a programming language.';
    }
    if (tc.any(
      (x) =>
          (x['input'] ?? '').toString().length > 65536 ||
          (x['expectedOutput'] ?? '').toString().length > 65536,
    )) {
      return 'Keep each case input and output at or below 65,536 characters.';
    }
    if (tc.isEmpty || tc.length > 50) return 'Add 1–50 test cases.';
    if (tc.any(
      (x) =>
          x['weight'] is! num ||
          !(x['weight'] as num).isFinite ||
          (x['weight'] as num) <= 0 ||
          (x['weight'] as num) > 100,
    )) {
      return 'Each case weight must be greater than zero and at most 100.';
    }
  }
  return null;
}

ExamMap questionPayload(ExamMap source) {
  final q = clone(source), t = q['type'];
  if (t != 'coding') {
    q.remove('coding');
    q['testCases'] = [];
  }
  if (!['mcq', 'multiple_select', 'true_false'].contains(t)) q['options'] = [];
  if (!['short_answer', 'fill_blank'].contains(t)) q['acceptedAnswers'] = [];
  return q;
}

/// Only the API's positive, matching revision ACK can retire a local edit.
class NativeAnswerQueue {
  final Future<ExamMap> Function(String, ExamMap) send;
  final Map<String, ExamMap> answers = {}, pending = {};
  final Map<String, int> committed = {};
  final Map<String, ExamMap> conflicts = {};
  Future<void>? _inFlight;
  NativeAnswerQueue(this.send);
  void seed(ExamMap saved) {
    for (final e in saved.entries) {
      final row = obj(e.value);
      answers[e.key] = {
        'response': row['response'],
        'markedForReview': row['markedForReview'] == true,
      };
      committed[e.key] = (row['revision'] as num?)?.toInt() ?? 0;
    }
  }

  void edit(String id, dynamic value, {bool? marked}) {
    final prev = answers[id];
    final entry = {
      'response': value,
      'markedForReview': marked ?? (prev?['markedForReview'] == true),
    };
    answers[id] = entry;
    pending[id] = entry;
  }

  ExamMap snapshot() => {
    'pending': pending,
    'base': {for (final k in pending.keys) k: committed[k] ?? 0},
    'conflicts': conflicts.keys.toList(),
  };
  void restore(ExamMap cache) {
    for (final kv in obj(cache['pending']).entries) {
      final id = kv.key,
          entry = obj(kv.value),
          remote = answers[id],
          rev = committed[id] ?? 0,
          old = obj(cache['base'])[id] ?? 0;
      if (remote != null && sameAnswer(entry, remote)) continue;
      if (old != rev || (cache['conflicts'] as List? ?? []).contains(id)) {
        conflicts[id] = remote ?? {'response': null, 'markedForReview': false};
      }
      edit(id, entry['response'], marked: entry['markedForReview'] == true);
    }
  }

  void resolve(String id, bool useLocal) {
    final server = conflicts.remove(id);
    if (server == null) return;
    if (!useLocal) {
      pending.remove(id);
      if ((committed[id] ?? 0) == 0) {
        answers.remove(id);
      } else {
        answers[id] = server;
      }
    }
  }

  Future<void> waitForStartedSave() async {
    try {
      await _inFlight;
    } catch (_) {
      /* caller will reconcile explicitly */
    }
  }

  Future<void> flush() =>
      _inFlight ??= _drain().whenComplete(() => _inFlight = null);
  Future<void> _drain() async {
    if (conflicts.isNotEmpty) {
      throw StateError('Resolve the saved-answer conflict first.');
    }
    while (pending.isNotEmpty) {
      final id = pending.keys.first,
          e = pending[id]!,
          base = committed[id] ?? 0,
          next = base + 1;
      final ack = await send(id, {
        ...e,
        'baseRevision': base,
        'revision': next,
      });
      if (ack['saved'] != true || ack['revision'] != next) {
        throw StateError(
          'Server did not confirm this edit. Keep this screen open; review or reload the saved copy.',
        );
      }
      committed[id] = next;
      if (identical(e, pending[id])) pending.remove(id);
    }
  }

  bool retainReceiptDisagreements(ExamMap serverRevisions) {
    var matches = serverRevisions.length == committed.length;
    for (final e in committed.entries) {
      if (serverRevisions[e.key] != e.value) {
        matches = false;
        final local = answers[e.key];
        if (local != null) pending[e.key] = local;
      }
    }
    return matches;
  }

  bool agreesWith(ExamMap server) =>
      answers.length == server.length &&
      answers.entries.every((kv) {
        final r = obj(server[kv.key]);
        return r['revision'] == committed[kv.key] &&
            sameAnswer(kv.value['response'], r['response']) &&
            (kv.value['markedForReview'] == true) ==
                (r['markedForReview'] == true);
      });
}
