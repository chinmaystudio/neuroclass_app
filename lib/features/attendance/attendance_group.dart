import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'attendance_device.dart';
import 'attendance_management.dart';
import 'attendance_repository.dart';

class AttendanceGroupPage extends StatefulWidget {
  const AttendanceGroupPage({
    super.key,
    required this.manager,
    required this.device,
    required this.session,
    required this.classroom,
  });
  final AttendanceManagement manager;
  final AttendanceDevice device;
  final AttendanceSession session;
  final String classroom;
  @override
  State<AttendanceGroupPage> createState() => _GroupState();
}

class _GroupState extends State<AttendanceGroupPage> {
  bool busy = false, ready = false;
  String? message;
  List<JsonMap> observations = [];
  final reviewed = <String>{};
  Future<bool> confirm(
    String heading,
    String detail,
    String action, {
    Uint8List? preview,
  }) async =>
      mounted &&
      await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: Text(heading),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (preview != null)
                      Image.memory(
                        preview,
                        height: 125,
                        gaplessPlayback: false,
                        errorBuilder: (c, e, s) =>
                            const Icon(Icons.photo_camera),
                      ),
                    Text(detail),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: Text(action),
                ),
              ],
            ),
          ) ==
          true;
  Future<void> run(Future<void> Function() fn) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) {
        setState(
          () => message = e is AttendanceProblem ? e.message : 'The operation was not confirmed. Check the classroom register before retrying.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> scan() => run(() async {
    if (widget.session.expired) {
      throw const AttendanceProblem(
        'Session expired. Open a new session if needed.',
      );
    }
    if (!await confirm(
      'Photograph this group?',
      'Use the classroom camera only with permission from everyone pictured. Anyone who declines should be kept outside the frame and offered another attendance method. No continuous capture or recording.',
      'Open rear camera',
    )) {
      return;
    }
    final bytes = await widget.device.groupPhoto();
    if (bytes == null) return;
    try {
      if (!mounted ||
          !await confirm(
            'Send this classroom photo?',
            'The configured attendance service will compare faces and return possible roster matches for your individual review. This action alone does not confirm attendance.',
            'Send for review',
            preview: bytes,
          )) {
        return;
      }
      final results = await widget.manager.captureForReview(
        widget.classroom,
        widget.session.id,
        bytes,
      );
      if (mounted) {
        setState(() {
          observations = [...observations, ...results];
          message = results.isEmpty
              ? 'No reviewable matches returned. No one was marked.'
              : 'Review each observation individually. Suggestions can be wrong.';
        });
      }
    } finally {
      await MemoryImage(bytes).evict();
      bytes.fillRange(0, bytes.length, 0);
    }
  });
  Future<JsonMap?> chooseStudent() async {
    if (!mounted) return null;
    return showDialog<JsonMap>(
      context: context,
      builder: (_) =>
          _RosterChooser(manager: widget.manager, classroom: widget.classroom),
    );
  }

  Future<void> decide(JsonMap obs, String decision) => run(() async {
    if (widget.session.expired) {
      throw const AttendanceProblem(
        'The session has expired. Review the register for corrections.',
      );
    }
    JsonMap? choice;
    if (decision != 'REJECT') {
      choice = await chooseStudent();
      if (choice == null) return;
    }
    if (!mounted ||
        !await confirm(
          'Confirm your review',
          decision == 'REJECT'
              ? 'Reject this suggested face match. Check the register separately if an earlier mark needs correction.'
              : 'You independently verified ${choice!['name']} is ${decision == 'LATE' ? 'late' : 'present'} for this session. Save that reviewed attendance mark?',
          decision == 'REJECT' ? 'Reject match' : 'Save mark',
        )) {
      return;
    }
    await widget.manager.review(
      widget.session.id,
      obs['id'].toString(),
      choice?['id']?.toString(),
      decision,
    );
    if (mounted) {
      setState(() {
        reviewed.add(obs['id'].toString());
        message = 'Observation review recorded. The register shows the effective attendance status.';
      });
    }
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Classroom camera')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          widget.session.title,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        const Text(
          'Use one consented group photo at a time. A suggested face match is not a verified identity. Confirm the student yourself before saving a mark.',
        ),
        if (!ready)
          OutlinedButton(
            onPressed: busy || widget.session.expired
                ? null
                : () => run(() async {
                    await widget.manager.startCameraSession(
                      widget.classroom,
                      widget.session.id,
                    );
                    if (mounted) {
                      setState(() {
                        ready = true;
                        message =
                            'Camera service ready. No photo has been captured.';
                      });
                    }
                  }),
            child: const Text('Prepare camera service'),
          ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: !ready || busy || widget.session.expired ? null : scan,
          icon: const Icon(Icons.camera_alt_outlined),
          label: const Text('Capture a group photo'),
        ),
        if (busy) const LinearProgressIndicator(),
        if (message != null)
          Padding(padding: const EdgeInsets.all(10), child: Text(message!)),
        for (final e in observations)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e['name']?.toString() ?? 'Unidentified face',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    reviewed.contains(e['id'])
                        ? 'Review saved'
                        : 'Possible match • Verify independently',
                  ),
                  if (!reviewed.contains(e['id']))
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: busy ? null : () => decide(e, 'CONFIRM'),
                          child: const Text('Choose student · Present'),
                        ),
                        TextButton(
                          onPressed: busy ? null : () => decide(e, 'LATE'),
                          child: const Text('Choose student · Late'),
                        ),
                        TextButton(
                          onPressed: busy ? null : () => decide(e, 'REJECT'),
                          child: const Text('Reject match'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

class _RosterChooser extends StatefulWidget {
  const _RosterChooser({required this.manager, required this.classroom});
  final AttendanceManagement manager;
  final String classroom;
  @override
  State<_RosterChooser> createState() => _RosterState();
}

class _RosterState extends State<_RosterChooser> {
  final query = TextEditingController();
  List<JsonMap> rows = [];
  bool busy = true;
  String? error;
  int revision = 0;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final op = ++revision;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.manager.roster(widget.classroom, query.text);
      if (mounted && op == revision) setState(() => rows = result);
    } catch (_) {
      if (mounted && op == revision) {
        setState(() => error = 'Could not load the classroom roster.');
      }
    } finally {
      if (mounted && op == revision) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) => AlertDialog(
    title: const Text('Select the student you verified'),
    content: SizedBox(
      width: 340,
      height: 320,
      child: Column(
        children: [
          TextField(
            controller: query,
            decoration: InputDecoration(
              labelText: 'Search name',
              suffixIcon: IconButton(
                onPressed: load,
                icon: const Icon(Icons.search),
              ),
            ),
            onSubmitted: (_) => load(),
          ),
          if (busy) const LinearProgressIndicator(),
          if (error != null) Text(error!),
          Expanded(
            child: ListView(
              children: [
                for (final r in rows)
                  ListTile(
                    title: Text(r['name'].toString()),
                    subtitle: Text(r['roll_number']?.toString() ?? ''),
                    onTap: busy ? null : () => Navigator.pop(c, r),
                  ),
                if (!busy && rows.isEmpty)
                  const Text('No class members found.'),
                if (rows.length >= 60)
                  const Text('Refine your search to find another member.'),
              ],
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(c),
        child: const Text('Cancel'),
      ),
    ],
  );
}
