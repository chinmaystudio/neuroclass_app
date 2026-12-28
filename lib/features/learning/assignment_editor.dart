import 'package:material_ui/material_ui.dart';

import 'learning_api.dart';
import 'learning_ui.dart';

class AssignmentEditor extends StatefulWidget {
  const AssignmentEditor({super.key, required this.service, this.assignment});
  final LearningApi service;
  final Json? assignment;
  @override
  State<AssignmentEditor> createState() => _EditorState();
}

class _EditorState extends State<AssignmentEditor> {
  final key = GlobalKey<FormState>();
  late final title = TextEditingController(
        text: labelOf(widget.assignment?['title']),
      ),
      instructions = TextEditingController(
        text: labelOf(widget.assignment?['instructions']),
      ),
      description = TextEditingController(
        text: labelOf(widget.assignment?['description']),
      ),
      marks = TextEditingController(
        text: labelOf(widget.assignment?['totalMarks'], '100'),
      );
  late String type = labelOf(widget.assignment?['assignmentType'], 'text');
  late DateTime? due = DateTime.tryParse(labelOf(widget.assignment?['dueAt']))
      ?.toLocal();
  late bool resubmit = widget.assignment?['allowResubmission'] != false,
      lateOk = widget.assignment?['latePolicy']?['allowLate'] == true;
  bool saving = false, changed = false, leaving = false;
  String? error;
  late final Set<String> langs = {
    for (final x
        in (widget.assignment?['coding']?['languages'] as List? ?? ['python']))
      x.toString(),
  };
  @override
  void dispose() {
    for (final c in [title, instructions, description, marks]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _due() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: due ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(due ?? now),
    );
    if (t != null && mounted) {
      setState(() {
        due = DateTime(d.year, d.month, d.day, t.hour, t.minute);
        changed = true;
      });
    }
  }

  Future<void> _save() async {
    if (!key.currentState!.validate() || saving) return;
    if ((type == 'coding' || type == 'mixed') && langs.isEmpty) {
      setState(() => error = 'Choose at least one programming language.');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    final old = widget.assignment;
    try {
      final body = <String, dynamic>{
        'title': title.text.trim(),
        'description': description.text.trim(),
        'instructions': instructions.text,
        'assignmentType': type,
        'totalMarks': num.parse(marks.text),
        'dueAt': due?.toUtc().toIso8601String(),
        'allowResubmission': resubmit,
        'latePolicy': {...?(old?['latePolicy'] as Map?), 'allowLate': lateOk},
        if (type == 'coding' || type == 'mixed')
          'coding': {...?(old?['coding'] as Map?), 'languages': langs.toList()},
      };
      final result = old == null
          ? await widget.service.create(body)
          : await widget.service.edit(old['id'].toString(), body);
      if (!mounted) return;
      setState(() {
        changed = false;
        leaving = true;
      });
      Navigator.pop(context, result);
    } catch (e) {
      if (mounted) setState(() => error = learningError(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _leave() async {
    if (saving || leaving) return;
    if (!changed ||
        await confirmLearning(
          context,
          'Discard your edits?',
          'These changes have not been saved.',
          'Discard',
        )) {
      if (!mounted) return;
      setState(() => leaving = true);
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext c) => PopScope(
    canPop: !saving && (!changed || leaving),
    onPopInvokedWithResult: (popped, result) {
      if (!popped) _leave();
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(
          widget.assignment == null ? 'Create assignment' : 'Edit assignment',
        ),
      ),
      body: SafeArea(
        child: Form(
          key: key,
          onChanged: () {
            if (!changed && mounted) setState(() => changed = true);
          },
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              LearningHeader(
                'Assignment studio',
                'Brief your class',
                widget.assignment == null
                    ? 'The assignment stays a draft until you choose Publish.'
                    : 'Edits apply to the existing assignment when you save.',
              ),
              TextFormField(
                controller: title,
                enabled: !saving,
                maxLength: 250,
                decoration: const InputDecoration(
                  labelText: 'Title',
                  border: OutlineInputBorder(),
                ),
                validator: (v) => (v?.trim().length ?? 0) < 3
                    ? 'Use at least 3 characters.'
                    : null,
              ),
              TextFormField(
                controller: description,
                enabled: !saving,
                maxLines: 2,
                maxLength: 5000,
                decoration: const InputDecoration(
                  labelText: 'Short description',
                  border: OutlineInputBorder(),
                  counterText: '',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: instructions,
                enabled: !saving,
                minLines: 3,
                maxLines: 8,
                maxLength: 20000,
                decoration: const InputDecoration(
                  labelText: 'Instructions',
                  border: OutlineInputBorder(),
                  counterText: '',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: type,
                decoration: const InputDecoration(
                  labelText: 'Submission format',
                ),
                items: [
                  for (final v in [
                    'text',
                    'file',
                    'document',
                    'coding',
                    'mixed',
                  ])
                    DropdownMenuItem(value: v, child: Text(v)),
                ],
                onChanged: saving
                    ? null
                    : (v) => setState(() => type = v ?? type),
              ),
              if (type == 'coding' || type == 'mixed')
                Wrap(
                  spacing: 6,
                  children: [
                    for (final l in [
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
                    ])
                      FilterChip(
                        label: Text(l),
                        selected: langs.contains(l),
                        onSelected: saving
                            ? null
                            : (yes) => setState(() {
                                yes ? langs.add(l) : langs.remove(l);
                                changed = true;
                              }),
                      ),
                  ],
                ),
              TextFormField(
                controller: marks,
                enabled: !saving,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'Maximum marks'),
                validator: (s) {
                  final n = num.tryParse(s ?? '');
                  return n == null || !n.isFinite || n < 0 || n > 10000
                      ? 'Enter 0–10000 marks.'
                      : null;
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.calendar_month),
                title: Text(localDate(due)),
                onTap: saving ? null : _due,
                trailing: due == null
                    ? null
                    : IconButton(
                        tooltip: 'Remove deadline',
                        onPressed: saving
                            ? null
                            : () => setState(() {
                                due = null;
                                changed = true;
                              }),
                        icon: const Icon(Icons.clear),
                      ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow resubmission'),
                value: resubmit,
                onChanged: saving
                    ? null
                    : (v) => setState(() {
                        resubmit = v;
                        changed = true;
                      }),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Accept late work'),
                value: lateOk,
                onChanged: saving
                    ? null
                    : (v) => setState(() {
                        lateOk = v;
                        changed = true;
                      }),
              ),
              if (error != null) LearningProblem(error!),
              FilledButton.icon(
                onPressed: saving ? null : _save,
                icon: const Icon(Icons.cloud_upload_outlined),
                label: Text(
                  saving
                      ? 'Saving…'
                      : widget.assignment == null
                      ? 'Save draft'
                      : 'Save changes',
                ),
              ),
              TextButton(
                onPressed: saving ? null : () => openWebWorkspace(c, true),
                child: const Text(
                  'Advanced coding cases and penalty settings on web',
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
