import 'package:material_ui/material_ui.dart';

import 'home_source.dart';
import 'home_widgets.dart';

Future<bool> confirmTypedAction(
  BuildContext c, {
  required String title,
  required String body,
  required String phrase,
  required String action,
}) async =>
    await showDialog<bool>(
      context: c,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (_) => _TypedDialog(
        title: title,
        body: body,
        phrase: phrase,
        action: action,
      ),
    ) ??
    false;

class _TypedDialog extends StatefulWidget {
  const _TypedDialog({
    required this.title,
    required this.body,
    required this.phrase,
    required this.action,
  });
  final String title, body, phrase, action;
  @override
  State<_TypedDialog> createState() => _TypedDialogState();
}

class _TypedDialogState extends State<_TypedDialog> {
  String entered = '';
  @override
  Widget build(BuildContext c) => AlertDialog(
    scrollable: true,
    title: Text(widget.title),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.body),
        const SizedBox(height: 12),
        SelectableText(
          'Type exactly: ${widget.phrase}',
          style: Theme.of(c).textTheme.titleSmall,
        ),
        const SizedBox(height: 10),
        TextField(
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (v) => setState(() => entered = v),
          decoration: const InputDecoration(labelText: 'Confirmation text'),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(c, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: Theme.of(c).colorScheme.error,
          foregroundColor: Theme.of(c).colorScheme.onError,
        ),
        onPressed: entered == widget.phrase
            ? () => Navigator.pop(c, true)
            : null,
        child: Text(widget.action),
      ),
    ],
  );
}

class StudentBiometricSettings extends StatefulWidget {
  const StudentBiometricSettings({
    super.key,
    required this.source,
    required this.chooseClass,
  });
  final HomeSource source;
  final VoidCallback chooseClass;
  @override
  State<StudentBiometricSettings> createState() => _BiometricState();
}

class _BiometricState extends State<StudentBiometricSettings> {
  late Future<bool> status = widget.source.faceRegistered();
  bool busy = false;
  String? note;
  Future<void> clear() async {
    if (busy) return;
    final confirmed = await confirmTypedAction(
      context,
      title: 'Delete your Face ID data?',
      body: 'This clears your saved NeuroClass face embeddings, profiles and enrollment status in every classroom on this account. This cannot be undone. You may need to register again for identity checks. This does not verify deletion from an external provider or backup.',
      phrase: 'DELETE',
      action: 'Delete Face ID data',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      busy = true;
      note = null;
    });
    try {
      final n = await widget.source.clearOwnFaceData();
      if (mounted) {
        setState(() {
          note =
              'NeuroClass confirmed clearing its stored Face ID data ($n enrollment ${n == 1 ? 'record' : 'records'} updated).';
          status = widget.source.faceRegistered();
        });
      }
    } catch (e) {
      if (mounted) setState(() => note = safeHomeError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Face ID and privacy', style: Theme.of(c).textTheme.titleMedium),
          const SizedBox(height: 4),
          FutureBuilder<bool>(
            future: status,
            builder: (_, s) {
              if (s.hasError) {
                return HomeProblem(s.error, () {
                  setState(() {
                    status = widget.source.faceRegistered();
                  });
                });
              }
              if (!s.hasData) {
                return const HomeLoading(label: 'Checking registration status');
              }
              return Text(
                s.data!
                    ? 'At least one classroom marks your Face ID as registered.'
                    : 'No classroom currently marks your Face ID as registered.',
                style: Theme.of(c).textTheme.bodySmall,
              );
            },
          ),
          const SizedBox(height: 8),
          const Text(
            'To register for a class, open its Attendance screen. Camera permission is requested only in that workflow.',
          ),
          TextButton(
            onPressed: busy ? null : widget.chooseClass,
            child: const Text('Choose a classroom'),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.delete_outline, size: 18),
            onPressed: busy ? null : clear,
            label: Text(
              busy ? 'Clearing app records…' : 'Delete app Face ID data',
            ),
          ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(liveRegion: true, child: Text(note!)),
            ),
        ],
      ),
    ),
  );
}

class ClassroomDeleteAction extends StatefulWidget {
  const ClassroomDeleteAction({
    super.key,
    required this.room,
    required this.source,
  });
  final NeuroClassroom room;
  final HomeSource source;
  @override
  State<ClassroomDeleteAction> createState() => _ClassDeleteState();
}

class _ClassDeleteState extends State<ClassroomDeleteAction> {
  bool busy = false;
  String? error;
  Future<void> run() async {
    if (busy) return;
    final yes = await confirmTypedAction(
      context,
      title: 'Permanently delete classroom?',
      body:
          'Deleting “${widget.room.name}” removes the classroom and its associated tests, roster and attendance records. This is not the same as closing a test or leaving a class. Verify your institution permits this before continuing.',
      phrase: widget.room.name,
      action: 'Permanently delete',
    );
    if (!yes || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.source.deleteClassroom(widget.room);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Deleted ${widget.room.name}.')));
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = safeHomeError(e);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext c) => Card(
    child: ExpansionTile(
      title: const Text('Classroom management'),
      subtitle: const Text('Owner-only actions'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Deleting this classroom is permanent. Do not use this to close an assessment.',
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: busy ? null : run,
                icon: const Icon(Icons.delete_outline),
                label: Text(
                  busy ? 'Waiting for confirmation…' : 'Delete classroom',
                ),
              ),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error!,
                    style: TextStyle(color: Theme.of(c).colorScheme.error),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
