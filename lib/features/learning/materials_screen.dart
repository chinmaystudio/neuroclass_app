import 'package:material_ui/material_ui.dart';

import '../../core/neuro_api.dart';
import 'learning_api.dart';
import 'learning_ui.dart';
import 'tutor_screen.dart';

class MaterialsScreen extends StatefulWidget {
  const MaterialsScreen({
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
  State<MaterialsScreen> createState() => _MaterialsState();
}

class _MaterialsState extends State<MaterialsScreen> {
  late final service = LearningApi(widget.api, widget.classroomId);
  List<Json> materials = [];
  bool loading = true, busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final value = await service.materials();
      if (mounted) {
        setState(() {
          materials = value;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = learningError(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _action(Future<void> Function() fn) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await fn();
    } catch (e) {
      if (mounted) notice(context, learningError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _upload() async {
    final f = await pickLearningFile([
      'pdf',
      'docx',
      'txt',
      'md',
      'csv',
      'json',
    ], 15 * 1048576);
    if (f == null || !mounted) return;
    checkClassMaterial(f);
    if (!await confirmLearning(
      context,
      'Share material with this class?',
      'Upload ${f.name} to ${widget.classroomName ?? 'this classroom'}. Enrolled students can open it.',
      'Upload',
    )) {
      return;
    }
    final ack = await service.uploadMaterial(f);
    if (mounted) {
      notice(
        context,
        labelOf(ack['message'], 'File received. Check its processing status.'),
      );
    }
    await _load();
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: Text(widget.classroomName ?? 'Classroom')),
    body: SafeArea(
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(18),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const LearningHeader(
              'Class library',
              'Study materials',
              'Files shared by your teacher. Only processed resources are available to the classroom tutor.',
            ),
            if (!widget.isTeacher)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.auto_awesome),
                  title: const Text('Ask the classroom tutor'),
                  subtitle: const Text(
                    'Study with answers grounded in your class material.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    c,
                    MaterialPageRoute(
                      builder: (_) => TutorScreen(service: service),
                    ),
                  ),
                ),
              ),
            if (widget.isTeacher)
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  icon: const Icon(Icons.upload_file),
                  label: const Text('Upload material'),
                  onPressed: busy ? null : () => _action(_upload),
                ),
              ),
            const SizedBox(height: 12),
            if (loading || busy) const LinearProgressIndicator(),
            if (error != null) LearningProblem(error!, retry: _load),
            if (!loading && error == null && materials.isEmpty)
              const Card(
                child: ListTile(
                  leading: Icon(Icons.folder_open),
                  title: Text('No materials yet'),
                  subtitle: Text(
                    'Files published here will appear in this list.',
                  ),
                ),
              ),
            for (final m in materials)
              Card(
                child: ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.description_outlined),
                  ),
                  title: Text(labelOf(m['name'], 'Untitled file')),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 5,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        StatePill(switch (m['extraction_status']) {
                          'ready' => 'Tutor ready',
                          'failed' => 'Processing failed',
                          'processing' => 'Processing',
                          _ => 'Queued',
                        }),
                        Text(
                          '${((m['size_bytes'] as num? ?? 0) / 1024).ceil()} KB',
                        ),
                      ],
                    ),
                  ),
                  trailing: IconButton(
                    tooltip: 'Open secure file',
                    onPressed: busy
                        ? null
                        : () => _action(
                            () async => openSignedFile(
                              await service.materialLink(m['id'].toString()),
                            ),
                          ),
                    icon: const Icon(Icons.download_outlined),
                  ),
                ),
              ),
            if (widget.isTeacher)
              TextButton.icon(
                icon: const Icon(Icons.open_in_new),
                label: const Text('Drive import and advanced controls on web'),
                onPressed: () => openWebWorkspace(c, true),
              ),
          ],
        ),
      ),
    ),
  );
}
