import 'package:material_ui/material_ui.dart';

import 'attendance_management.dart';
import 'attendance_repository.dart';

class AttendanceRecordsPage extends StatefulWidget {
  const AttendanceRecordsPage({
    super.key,
    required this.manager,
    required this.classroom,
    required this.teacher,
    this.student,
  });
  final AttendanceManagement manager;
  final String classroom;
  final bool teacher;
  final String? student;
  @override
  State<AttendanceRecordsPage> createState() => _RecordsState();
}

class _RecordsState extends State<AttendanceRecordsPage> {
  bool appeals = false, busy = false, more = false;
  List<JsonMap> rows = [];
  String? error, notice;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool append = false}) async {
    if (!mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    final offset = append ? rows.length : 0;
    try {
      if (!widget.teacher && widget.student == null) {
        throw const AttendanceProblem('No linked class enrollment was found.');
      }
      final data = appeals
          ? await widget.manager.appeals(
              widget.classroom,
              widget.teacher,
              offset,
            )
          : await widget.manager.records(
              widget.classroom,
              widget.teacher ? null : widget.student,
              offset,
            );
      if (mounted) {
        setState(() {
          rows = append ? [...rows, ...data] : data;
          more = data.length == 40;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is AttendanceProblem ? e.message : 'Could not load records. Check your connection and classroom access.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String stamp(Object? v) {
    final date = DateTime.tryParse(v?.toString() ?? '')?.toLocal();
    if (date == null) return '';
    final l = MaterialLocalizations.of(context);
    return '${l.formatCompactDate(date)} · ${l.formatTimeOfDay(TimeOfDay.fromDateTime(date))}';
  }

  Future<void> act(JsonMap r, {bool? accept}) async {
    if (busy) return;
    final correction = widget.teacher && !appeals,
        resolution = widget.teacher && appeals;
    final decision = await showDialog<({String reason, String status})>(
      context: context,
      builder: (_) => _DecisionDialog(
        correction: correction,
        resolution: resolution,
        accept: accept ?? false,
        current: r['status']?.toString() ?? '',
        summary: appeals
            ? (r['reason'] ?? '').toString()
            : '${r['student_name'] ?? 'Your record'} · ${stamp(r['verified_at'])} · ${r['status'] ?? ''}',
      ),
    );
    if (decision == null || !mounted) return;
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    try {
      if (correction) {
        await widget.manager.correct(r['id'], decision.status, decision.reason);
      } else if (resolution) {
        await widget.manager.resolve(
          widget.classroom,
          r['id'],
          accept!,
          decision.reason,
        );
      } else {
        await widget.manager.appeal(widget.classroom, r['id'], decision.reason);
      }
      if (mounted) {
        setState(
          () => notice = correction
              ? 'Register correction saved.'
              : resolution
              ? 'Appeal decision saved.'
              : 'Appeal sent to the classroom teacher.',
        );
        await load();
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is AttendanceProblem ? e.message : 'Change not confirmed. Refresh before trying again. An existing open appeal cannot be duplicated.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> related(JsonMap item) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final state = await widget.manager.recordStatus(
        widget.classroom,
        item['attendance_id'],
      );
      if (!mounted) return;
      if (state == null) {
        throw const AttendanceProblem(
          'Linked attendance record is not available.',
        );
      }
      final decision = await showDialog<({String reason, String status})>(
        context: context,
        builder: (_) => _DecisionDialog(
          correction: true,
          resolution: false,
          accept: false,
          current: state,
          summary: 'Attendance linked to this appeal · $state',
        ),
      );
      if (decision == null || !mounted) return;
      await widget.manager.correct(
        item['attendance_id'],
        decision.status,
        decision.reason,
      );
      if (mounted) {
        setState(
          () => notice = 'Linked register corrected. Resolve the appeal separately when ready.',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is AttendanceProblem ? e.message : 'Could not confirm the register correction. Refresh before retrying.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.teacher ? 'Register and appeals' : 'My attendance records',
      ),
      actions: [
        IconButton(
          onPressed: busy ? null : load,
          icon: const Icon(Icons.refresh),
          tooltip: 'Refresh records',
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Register')),
            ButtonSegment(value: true, label: Text('Appeals')),
          ],
          selected: {appeals},
          onSelectionChanged: busy
              ? null
              : (v) {
                  setState(() {
                    appeals = v.first;
                    rows = [];
                    more = false;
                    notice = null;
                  });
                  load();
                },
        ),
        if (busy) const LinearProgressIndicator(),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(error!),
          ),
        if (notice != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(notice!),
          ),
        if (!busy && rows.isEmpty && error == null)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              appeals ? 'No appeals in this classroom.' : 'No attendance records found. If a required record is missing, contact your teacher.',
            ),
          ),
        for (final r in rows)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    appeals
                        ? 'Appeal · ${r['status']}'
                        : '${r['student_name'] ?? 'Student'} · ${r['status'] ?? 'Unknown'}',
                    style: Theme.of(c).textTheme.titleMedium,
                  ),
                  Text(stamp(appeals ? r['created_at'] : r['verified_at'])),
                  if (appeals) ...[
                    Text(r['reason']?.toString() ?? ''),
                    if (r['resolution'] != null)
                      Text('Teacher response: ${r['resolution']}'),
                    if (widget.teacher && r['status'] == 'open')
                      Wrap(
                        children: [
                          TextButton(
                            onPressed: busy ? null : () => related(r),
                            child: const Text('Review linked mark'),
                          ),
                          TextButton(
                            onPressed: busy ? null : () => act(r, accept: true),
                            child: const Text('Accept appeal'),
                          ),
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => act(r, accept: false),
                            child: const Text('Decline appeal'),
                          ),
                        ],
                      ),
                  ] else ...[
                    Text(r['verified_method']?.toString() ?? ''),
                    TextButton(
                      onPressed: busy ? null : () => act(r),
                      child: Text(
                        widget.teacher ? 'Correct mark' : 'Request correction',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        if (more)
          OutlinedButton(
            onPressed: busy ? null : () => load(append: true),
            child: const Text('Load more'),
          ),
      ],
    ),
  );
}

class _DecisionDialog extends StatefulWidget {
  const _DecisionDialog({
    required this.correction,
    required this.resolution,
    required this.accept,
    required this.current,
    required this.summary,
  });
  final bool correction, resolution, accept;
  final String current, summary;
  @override
  State<_DecisionDialog> createState() => _DecisionState();
}

class _DecisionState extends State<_DecisionDialog> {
  final reason = TextEditingController();
  String? status;
  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final verb = widget.correction
        ? 'Save correction'
        : widget.resolution
        ? (widget.accept ? 'Accept appeal' : 'Decline appeal')
        : 'Send appeal';
    return AlertDialog(
      title: Text(verb),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.summary),
            if (widget.correction)
              DropdownButtonFormField<String>(
                initialValue: status,
                decoration: const InputDecoration(
                  labelText: 'New register status',
                ),
                items: [
                  for (final v in [
                    'Present',
                    'Late',
                    'Excused',
                    'Absent',
                    'Pending Review',
                  ])
                    if (v != widget.current)
                      DropdownMenuItem(value: v, child: Text(v)),
                ],
                onChanged: (v) => setState(() => status = v),
              ),
            if (widget.resolution)
              const Text(
                'This responds to the appeal only. Use Review linked mark first if the attendance status needs correction.',
              ),
            TextField(
              controller: reason,
              minLines: 2,
              maxLines: 4,
              maxLength: widget.correction ? 500 : 2000,
              decoration: InputDecoration(
                labelText: widget.resolution ? 'Decision note' : 'Reason',
                hintText: 'At least five characters',
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed:
              reason.text.trim().length >= 5 &&
                  (!widget.correction || status != null)
              ? () => Navigator.pop(c, (
                  reason: reason.text.trim(),
                  status: status ?? '',
                ))
              : null,
          child: Text(verb),
        ),
      ],
    );
  }
}
