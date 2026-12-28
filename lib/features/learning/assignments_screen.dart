import 'package:material_ui/material_ui.dart';

import '../../core/neuro_api.dart';
import 'learning_api.dart';
import 'learning_ui.dart';
import 'assignment_detail.dart';
import 'assignment_editor.dart';

class AssignmentsScreen extends StatefulWidget {
  const AssignmentsScreen({
    super.key,
    required this.api,
    required this.classroomId,
    required this.isTeacher,
    this.classroomName,
  });
  final NeuroApi api;
  final String classroomId;
  final bool isTeacher;
  final String? classroomName;
  @override
  State<AssignmentsScreen> createState() => _AssignmentsState();
}

class _AssignmentsState extends State<AssignmentsScreen> {
  late final service = LearningApi(widget.api, widget.classroomId);
  List<Json> work = [];
  String? error;
  bool loading = true;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await service.assignments();
      if (mounted) {
        setState(() {
          work = data;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = learningError(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _open(Json a) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AssignmentDetail(
          service: service,
          id: a['id'].toString(),
          isTeacher: widget.isTeacher,
        ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _create() async {
    final a = await Navigator.push<Json>(
      context,
      MaterialPageRoute(builder: (_) => AssignmentEditor(service: service)),
    );
    if (a != null && mounted) {
      await _load();
      if (mounted) await _open(a);
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: Text(widget.classroomName ?? 'Classroom')),
    body: SafeArea(
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(18),
          children: [
            LearningHeader(
              'Classwork',
              'Assignments',
              widget.isTeacher
                  ? 'Create assignments, collect work and return feedback.'
                  : 'Open instructions, save a draft and check your submission.',
            ),
            if (widget.isTeacher)
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  onPressed: _create,
                  icon: const Icon(Icons.add),
                  label: const Text('Create assignment'),
                ),
              ),
            if (loading) const LinearProgressIndicator(),
            if (error != null) LearningProblem(error!, retry: _load),
            if (!loading && error == null && work.isEmpty)
              const Card(
                child: ListTile(
                  leading: Icon(Icons.assignment_outlined),
                  title: Text('No assignments yet'),
                ),
              ),
            for (final a in work)
              Card(
                child: ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.assignment_outlined),
                  ),
                  title: Text(labelOf(a['title'], 'Assignment')),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 6),
                      StatePill(
                        labelOf(
                          widget.isTeacher
                              ? a['status']
                              : (a['myStatus'] ?? a['status']),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(localDate(a['dueAt'])),
                    ],
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(a),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
