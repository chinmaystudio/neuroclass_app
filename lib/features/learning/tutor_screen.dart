import 'package:material_ui/material_ui.dart';

import 'learning_api.dart';
import 'learning_ui.dart';

class TutorScreen extends StatefulWidget {
  const TutorScreen({super.key, required this.service});
  final LearningApi service;
  @override
  State<TutorScreen> createState() => _TutorState();
}

class _TutorState extends State<TutorScreen> {
  final input = TextEditingController(), scroll = ScrollController();
  List<Json> threads = [], messages = [];
  String? current, error;
  bool loading = true, sending = false;
  int epoch = 0;
  @override
  void initState() {
    super.initState();
    _history();
  }

  @override
  void dispose() {
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> _history() async {
    final run = ++epoch;
    try {
      final data = await widget.service.threads();
      final id = data.isEmpty ? null : data.first['id'].toString();
      final msgs = id == null ? <Json>[] : await widget.service.messages(id);
      if (mounted && run == epoch) {
        setState(() {
          threads = data;
          current = id;
          messages = msgs;
          error = null;
        });
      }
    } catch (e) {
      if (mounted && run == epoch) {
        setState(
          () => error =
              'History unavailable. You can try again or start a new question.',
        );
      }
    } finally {
      if (mounted && run == epoch) setState(() => loading = false);
    }
  }

  Future<void> _switch(String? id) async {
    if (sending || loading) return;
    final run = ++epoch;
    setState(() => loading = true);
    try {
      final msgs = id == null ? <Json>[] : await widget.service.messages(id);
      if (mounted && run == epoch) {
        setState(() {
          current = id;
          messages = msgs;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = learningError(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _pick() async {
    final value = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.add_comment_outlined),
              title: const Text('Start a new conversation'),
              onTap: () => Navigator.pop(c, ''),
            ),
            for (final t in threads)
              ListTile(
                title: Text(labelOf(t['title'], 'Class conversation')),
                subtitle: Text(localDate(t['created_at'])),
                selected: t['id'] == current,
                onTap: () => Navigator.pop(c, t['id'].toString()),
              ),
          ],
        ),
      ),
    );
    if (value != null && mounted) await _switch(value.isEmpty ? null : value);
  }

  Future<void> _send() async {
    final question = input.text.trim();
    if (question.isEmpty || loading || sending) return;
    setState(() {
      sending = true;
      error = null;
    });
    try {
      final res = await widget.service.ask(question, current);
      if (!mounted) return;
      final answer = objectOf(res['answer']);
      final tid = res['threadId'].toString();
      setState(() {
        if (!threads.any((t) => t['id'] == tid)) {
          threads = [
            {
              'id': tid,
              'title': question,
              'created_at': DateTime.now().toIso8601String(),
            },
            ...threads,
          ];
        }
        current = tid;
        messages = [
          ...messages,
          {'role': 'user', 'content': question},
          {
            'role': 'assistant',
            'content': answer['answer'],
            'citations': answer['citations'],
            'confidence': answer['confidence'],
            'answer_state': answer['answerState'],
            'id': res['assistantMessageId'],
          },
        ];
        input.clear();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && scroll.hasClients) {
          scroll.animateTo(
            scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
          );
        }
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => error =
              'No answer confirmed. Check conversation history before retrying; your question is still here. ${learningError(e)}',
        );
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(
      title: const Text('Classroom tutor'),
      actions: [
        IconButton(
          tooltip: 'Conversation history',
          icon: const Icon(Icons.history),
          onPressed: sending || loading ? null : _pick,
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          if (loading || sending) const LinearProgressIndicator(),
          if (error != null)
            LearningProblem(error!, retry: sending ? null : _history),
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.all(16),
              children: [
                if (messages.isEmpty && !loading)
                  const LearningHeader(
                    'Study companion',
                    'Ask about your materials',
                    'Try a question about a concept from the files your teacher shared.',
                  ),
                for (final m in messages)
                  Align(
                    alignment: m['role'] == 'user'
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 600),
                      child: Card(
                        color: m['role'] == 'user'
                            ? Theme.of(c).colorScheme.primaryContainer
                            : null,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                m['role'] == 'user' ? 'You' : 'Classroom tutor',
                                style: Theme.of(c).textTheme.labelMedium,
                              ),
                              const SizedBox(height: 6),
                              if (m['role'] == 'assistant' &&
                                  (m['answer_state'] ==
                                          'insufficient_context' ||
                                      m['confidence'] == 'low'))
                                const StatePill('Limited source coverage'),
                              SelectableText(labelOf(m['content'])),
                              if (citationsOf(m['citations']).isNotEmpty) ...[
                                const Divider(),
                                Text(
                                  'Sources: ${citationsOf(m['citations']).join(' · ')}',
                                  style: Theme.of(c).textTheme.bodySmall,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 5, 12, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: input,
                    enabled: !sending,
                    maxLines: 4,
                    minLines: 1,
                    maxLength: 2000,
                    decoration: const InputDecoration(
                      labelText: 'Your question',
                      hintText: 'Ask about this class…',
                      border: OutlineInputBorder(),
                      counterText: '',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Send question',
                  onPressed: sending || loading ? null : _send,
                  icon: const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
