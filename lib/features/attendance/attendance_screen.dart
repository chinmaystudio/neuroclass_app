import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/neuro_api.dart';
import 'attendance_device.dart';
import 'attendance_group.dart';
import 'attendance_management.dart';
import 'attendance_records.dart';
import 'attendance_repository.dart';

/// Native classroom attendance. Only the authenticated server/roster confirms a mark.
class AttendanceScreen extends StatelessWidget {
  const AttendanceScreen({
    super.key,
    required this.api,
    required this.classroomId,
    required this.isTeacher,
    this.classroomName,
    this.repository,
    this.device,
  });
  final NeuroApi api;
  final String classroomId;
  final bool isTeacher;
  final String? classroomName;
  final AttendanceRepository? repository;
  final AttendanceDevice? device;
  @override
  Widget build(BuildContext context) => _AttendancePage(
    key: ValueKey('$classroomId:$isTeacher:${api.client.auth.currentUser?.id}'),
    classroomId: classroomId,
    teacher: isTeacher,
    name: classroomName ?? 'Classroom',
    repo: repository ?? AttendanceRepository(api),
    device: device ?? AttendanceDevice(),
  );
}

class _AttendancePage extends StatefulWidget {
  const _AttendancePage({
    super.key,
    required this.classroomId,
    required this.teacher,
    required this.name,
    required this.repo,
    required this.device,
  });
  final String classroomId, name;
  final bool teacher;
  final AttendanceRepository repo;
  final AttendanceDevice device;
  @override
  State<_AttendancePage> createState() => _AttendancePageState();
}

class _AttendancePageState extends State<_AttendancePage>
    with WidgetsBindingObserver {
  AttendanceSession? session;
  JsonMap? enrollment, report;
  String? mark, revealedPin, notice, error, working;
  bool loading = true,
      loaded = false,
      showPin = false,
      uncertainEnrollment = false,
      submittingRegistration = false;
  bool captureEnrollment = false;
  GeoReading? verifiedFix;
  final pin = TextEditingController();
  int duration = 15, radius = 100;
  final samples = <Uint8List>[];
  String? enrollOp;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
    timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted && session != null) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && showPin && mounted) {
      setState(() => showPin = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    _erase();
    pin.dispose();
    super.dispose();
  }

  void _erase() {
    for (final b in samples) {
      b.fillRange(0, b.length, 0);
    }
    samples.clear();
  }

  bool get busy => loading || working != null;
  String _err(Object e) {
    if (e is AttendanceProblem) return e.message;
    if (e is ApiException) {
      if (e.statusCode == 403) {
        return 'The server did not approve this action. Check your classroom, session and verification requirements with your teacher.';
      }
      return e.message;
    }
    if (e is TimeoutException) {
      return 'The request timed out. Refresh the record before trying again.';
    }
    if (e is PlatformException) {
      return 'The camera or location service was unavailable. Check device permissions, or ask your teacher for an alternative.';
    }
    return 'Could not confirm the attendance record. Check your connection and refresh.';
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final next = await widget.repo.active(widget.classroomId, widget.teacher);
      final me = widget.teacher
          ? null
          : await widget.repo.enrollment(widget.classroomId);
      final nextMark = next != null && me?['id'] is String
          ? await widget.repo.ownMark(
              widget.classroomId,
              next.id,
              me!['id'] as String,
            )
          : null;
      if (!mounted) return;
      setState(() {
        if (next?.id != session?.id) {
          revealedPin = null;
          showPin = false;
          verifiedFix = null;
          pin.clear();
        }
        session = next;
        enrollment = me;
        mark = nextMark;
        loaded = true;
        if (me?['face_registration_status'] == 'REGISTERED') {
          uncertainEnrollment = false;
          captureEnrollment = false;
          _erase();
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          error = _err(e);
          loaded = false;
        });
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _run(String id, Future<void> Function() fn) async {
    if (busy) return;
    setState(() {
      working = id;
      error = null;
      notice = null;
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = _err(e);
          // A transport failure after a write is not a rejection. Require a fresh
          // register/session read before the user can submit another request.
          const writes = {
            'Opening session',
            'Closing session',
            'Checking PIN',
            'Checking Face ID',
            'Registering Face ID',
          };
          if (writes.contains(id) &&
              e is ApiException &&
              (e.statusCode == 0 || e.statusCode >= 500)) {
            loaded = false;
          }
        });
      }
    } finally {
      if (mounted) setState(() => working = null);
    }
  }

  Future<bool> _consent(String title, String detail, String label) async {
    if (!mounted) return false;
    final answer = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(detail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(label),
          ),
        ],
      ),
    );
    return answer == true && mounted;
  }

  Future<void> _start() => _run('Opening session', () async {
    if (!await _consent(
      'Set the classroom location?',
      'NeuroClass will read your current precise location once and send it with this session. The server stores the location to check whether students are within $radius m. No background location is requested.',
      'Share and open',
    )) {
      return;
    }
    final fix = await widget.device.locate();
    if (!mounted) return;
    final latest = await widget.repo.active(widget.classroomId, true);
    if (!mounted) return;
    if (latest != null) {
      setState(() {
        session = latest;
        notice = 'A session is already open.';
      });
      return;
    }
    try {
      final opened = await widget.repo.open(
        widget.classroomId,
        '${widget.name} attendance',
        duration,
        radius,
        fix,
      );
      if (!mounted) return;
      setState(() {
        session = opened.session;
        revealedPin = opened.pin;
        report = null;
        notice = 'Attendance is open.';
        showPin = false;
      });
    } catch (e) {
      if (mounted) setState(() => loaded = false);
      rethrow;
    }
  });
  Future<void> _startCameraWindow() => _run('Opening session', () async {
    if (!await _consent(
      'Open classroom camera session?',
      'Start a teacher-led attendance window for this class. No location or camera is used until you explicitly capture a photo. Students who decline should have a teacher-assisted alternative.',
      'Open session',
    )) {
      return;
    }
    final already = await widget.repo.active(widget.classroomId, true);
    if (!mounted) return;
    if (already != null) {
      setState(() {
        session = already;
        notice = 'A session is already open.';
      });
      return;
    }
    final r = await AttendanceManagement(widget.repo).createManual(
      widget.classroomId,
      '${widget.name} classroom camera',
      duration,
    );
    if (mounted) {
      setState(() {
        session = r.session;
        revealedPin = r.pin;
        showPin = false;
        report = null;
        notice = 'Teacher-led session opened. Use Classroom camera to prepare the scan service.';
      });
    }
  });
  Future<void> _records() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => AttendanceRecordsPage(
          manager: AttendanceManagement(widget.repo),
          classroom: widget.classroomId,
          teacher: widget.teacher,
          student: enrollment?['id']?.toString(),
        ),
      ),
    );
    if (mounted) await _refresh();
  }

  Future<void> _group() async {
    final s = session;
    if (s == null || s.geo || s.expired || !widget.teacher) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => AttendanceGroupPage(
          manager: AttendanceManagement(widget.repo),
          device: widget.device,
          session: s,
          classroom: widget.classroomId,
        ),
      ),
    );
    if (mounted) await _refresh();
  }

  Future<void> _close() => _run('Closing session', () async {
    final s = session;
    if (s == null) return;
    if (!await _consent(
      'End attendance?',
      'This closes this classroom session for all students. The final counts come from the server.',
      'End session',
    )) {
      return;
    }
    final result = await widget.repo.close(s.id);
    if (!mounted) return;
    setState(() {
      session = null;
      revealedPin = null;
      showPin = false;
      report = result;
      notice = 'Attendance session closed.';
    });
    if (!s.geo) {
      try {
        await widget.repo.finishManual(s.id);
      } catch (_) {
        if (mounted) {
          setState(
            () => notice = 'Attendance is closed. The auxiliary camera service did not confirm finalization.',
          );
        }
      }
    }
  });
  Future<void> _location() => _run('Checking location', () async {
    final s = session;
    if (s == null || s.expired) return;
    if (!await _consent(
      'Verify your classroom location?',
      'Your precise location and its accuracy will be sent to NeuroClass to compare with the teacher’s classroom zone and stored with this check. No background location is collected.',
      'Share location',
    )) {
      return;
    }
    final fix = await widget.device.locate();
    if (!mounted) return;
    await widget.repo.checkLocation(s.id, fix);
    if (mounted) {
      setState(() {
        verifiedFix = fix;
        notice = 'Location verified. Continue to the Face ID check.';
      });
    }
  });
  Future<void> _receipt(AttendanceSession s, JsonMap r) async {
    final sid = enrollment?['id'];
    if (sid is String &&
        AttendanceRepository.confirmed(
          r,
          classroom: widget.classroomId,
          session: s.id,
          student: sid,
        )) {
      if (mounted) {
        setState(() {
          mark = r['attendance']['status'].toString();
          notice = 'Attendance confirmed by NeuroClass.';
        });
      }
      return;
    }
    if (r['ok'] == true && sid is String) {
      final recorded = await widget.repo.ownMark(widget.classroomId, s.id, sid);
      if (recorded == 'Present' || recorded == 'Late') {
        if (mounted) {
          setState(() {
            mark = recorded;
            notice = 'Your attendance was already confirmed.';
          });
        }
        return;
      }
    }
    throw const AttendanceProblem(
      'No confirmed attendance mark was returned. Refresh the register or ask your teacher before retrying.',
    );
  }

  Future<void> _pin() => _run('Checking PIN', () async {
    final s = session;
    if (s == null || s.expired || !s.pinEnabled) return;
    final value = pin.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(value)) {
      throw const AttendanceProblem(
        'Enter the six-digit PIN shown by your teacher.',
      );
    }
    final r = await widget.repo.pin(s.id, value, attendanceRequestId());
    if (!mounted) return;
    await _receipt(s, r);
    if (mounted) pin.clear();
  });
  Future<void> _face() => _run('Checking Face ID', () async {
    final s = session;
    final fix = verifiedFix;
    if (s == null || s.expired) return;
    if (fix == null || !fix.usable) {
      throw const AttendanceProblem(
        'Your location check expired. Check your location again first.',
      );
    }
    if (!await _consent(
      'Send a face photo?',
      'The front camera will capture one photo. NeuroClass sends it and your just-verified location to its attendance service to compare against your registered Face ID. The app does not create a face template or record video. You may decline and ask your teacher for another method.',
      'Open camera',
    )) {
      return;
    }
    final photo = await widget.device.photo();
    if (photo == null) return;
    try {
      if (!mounted) return;
      if (!fix.usable || s.expired) {
        throw const AttendanceProblem(
          'The session or location check expired. No photo was sent; check the session and location again.',
        );
      }
      final r = await widget.repo.face(s.id, fix, photo, attendanceRequestId());
      if (mounted) await _receipt(s, r);
    } finally {
      photo.fillRange(0, photo.length, 0);
      if (mounted) setState(() => verifiedFix = null);
    }
  });
  Future<void> _beginEnroll() => _run('Preparing registration', () async {
    if (enrollment?['id'] is! String || uncertainEnrollment) return;
    if (!await _consent(
      'Register classroom Face ID?',
      'This optional process captures five face photos. The app holds the samples in memory; your camera may create temporary files. When you tap Register, NeuroClass sends them to its face service to create your classroom face profile. The app does not compute or store face embeddings. Cancel to discard unsent photos.',
      'Continue',
    )) {
      return;
    }
    if (mounted) {
      setState(() {
        _erase();
        captureEnrollment = true;
        enrollOp = attendanceRequestId();
      });
    }
  });
  Future<void> _capture() => _run('Capturing sample', () async {
    if (!captureEnrollment || samples.length >= 5) return;
    final photo = await widget.device.photo();
    if (photo == null) return;
    if (!mounted || !captureEnrollment) {
      photo.fillRange(0, photo.length, 0);
      return;
    }
    setState(() => samples.add(photo));
  });
  Future<void> _register() => _run('Registering Face ID', () async {
    final student = enrollment?['id'];
    if (student is! String || samples.length != 5 || uncertainEnrollment) {
      return;
    }
    if (!await _consent(
      'Send five samples?',
      'Submit this set to NeuroClass for your Face ID in ${widget.name}? Unsent image data will be discarded when this request ends.',
      'Register',
    )) {
      return;
    }
    setState(() => submittingRegistration = true);
    try {
      await widget.repo.register(
        widget.classroomId,
        student,
        List.of(samples),
        enrollOp!,
      );
      if (mounted) {
        setState(() => notice = 'The server accepted your registration.');
        await _refresh();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          uncertainEnrollment =
              e is! ApiException ||
              e.statusCode == 0 ||
              e.statusCode >= 500 ||
              e.statusCode == 409;
        });
      }
      rethrow;
    } finally {
      _erase();
      if (mounted) {
        setState(() {
          captureEnrollment = false;
          submittingRegistration = false;
          enrollOp = null;
        });
      }
    }
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), cs = theme.colorScheme, s = session;
    final registered = enrollment?['face_registration_status'] == 'REGISTERED';
    final complete = mark == 'Present' || mark == 'Late';
    final usable = loaded && !busy && s != null && !s.expired;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Attendance'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: busy
              ? LinearProgressIndicator(
                  minHeight: 3,
                  semanticsLabel: working ?? 'Loading attendance',
                )
              : const SizedBox(height: 3),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh attendance',
            onPressed: busy ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => busy ? Future<void>.value() : _refresh(),
          child: ListView(
            padding: const EdgeInsets.all(16),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              Text(widget.name, style: theme.textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(
                widget.teacher
                    ? 'Manage the classroom check-in window.'
                    : 'Your classroom check-in and Face ID registration.',
              ),
              if (error != null)
                _message(error!, cs.errorContainer, Icons.info_outline),
              if (notice != null)
                _message(
                  notice!,
                  cs.secondaryContainer,
                  Icons.check_circle_outline,
                ),
              if (!loaded && !loading)
                _message(
                  'Refresh to confirm the latest server status before taking another action.',
                  cs.surfaceContainerHighest,
                  Icons.sync,
                ),
              if (report != null)
                _panel('Session report', const Icon(Icons.fact_check_outlined), [
                  Text(
                    'Present or late: ${report!['presentCount'] ?? '—'}   •   Roster: ${report!['rosterCount'] ?? '—'}',
                  ),
                  Text('Absent: ${report!['absentCount'] ?? '—'}'),
                ]),
              if (loaded && s == null) ...[
                _panel(
                  'No active check-in',
                  const Icon(Icons.event_available_outlined),
                  [
                    Text(
                      widget.teacher
                          ? 'Open a session when your class is ready.'
                          : 'Your teacher has not opened a student check-in window. Pull down to refresh.',
                    ),
                  ],
                ),
                if (widget.teacher)
                  _panel(
                    'Open attendance',
                    const Icon(Icons.add_location_alt_outlined),
                    [
                      DropdownButtonFormField<int>(
                        initialValue: duration,
                        decoration: const InputDecoration(
                          labelText: 'Check-in window',
                        ),
                        items: [
                          for (final n in [5, 15, 30, 60])
                            DropdownMenuItem(
                              value: n,
                              child: Text('$n minutes'),
                            ),
                        ],
                        onChanged: busy
                            ? null
                            : (v) => setState(() => duration = v ?? 15),
                      ),
                      DropdownButtonFormField<int>(
                        initialValue: radius,
                        decoration: const InputDecoration(
                          labelText: 'Classroom radius',
                        ),
                        items: [
                          for (final n in [25, 50, 100, 200])
                            DropdownMenuItem(
                              value: n,
                              child: Text('$n metres'),
                            ),
                        ],
                        onChanged: busy
                            ? null
                            : (v) => setState(() => radius = v ?? 100),
                      ),
                      FilledButton.icon(
                        onPressed: busy ? null : _start,
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Open check-in'),
                      ),
                      OutlinedButton.icon(
                        onPressed: busy ? null : _startCameraWindow,
                        icon: const Icon(Icons.groups_outlined),
                        label: const Text('Open teacher-led camera session'),
                      ),
                    ],
                  ),
              ],
              if (s != null)
                _panel(
                  s.title,
                  Icon(s.expired ? Icons.timer_off_outlined : Icons.timelapse),
                  [
                    Text(
                      !loaded
                          ? 'Last known session. Refresh to confirm.'
                          : s.expired
                          ? 'This session has expired.'
                          : 'Check-in is open.',
                      style: theme.textTheme.titleMedium,
                    ),
                    if (s.endsAt != null)
                      Text(
                        'Ends ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(s.endsAt!.toLocal()))}',
                      ),
                    if (s.code != null) Text('Session code: ${s.code}'),
                    if (s.geo && s.radius != null)
                      Text('Classroom radius: ${s.radius} metres'),
                    if (widget.teacher) ...[
                      if (!s.geo && !s.expired)
                        FilledButton.icon(
                          onPressed: busy || !loaded ? null : _group,
                          icon: const Icon(Icons.camera_alt_outlined),
                          label: const Text('Classroom camera and review'),
                        ),
                      if (revealedPin != null)
                        TextButton.icon(
                          onPressed: () => setState(() => showPin = !showPin),
                          icon: Icon(
                            showPin ? Icons.visibility_off : Icons.visibility,
                          ),
                          label: Text(
                            showPin
                                ? 'Hide PIN: $revealedPin'
                                : 'Show teacher PIN',
                          ),
                        )
                      else if (s.pinEnabled)
                        const Text(
                          'For privacy, the teacher PIN is shown only when a session is opened on this device.',
                        ),
                      OutlinedButton.icon(
                        onPressed: busy || !loaded ? null : _close,
                        icon: const Icon(Icons.stop_circle_outlined),
                        label: const Text('End session'),
                      ),
                    ] else if (complete)
                      Text(
                        'Register: $mark',
                        style: theme.textTheme.titleMedium,
                      )
                    else if (mark != null)
                      Text('Current register status: $mark'),
                  ],
                ),
              if (!widget.teacher &&
                  loaded &&
                  s != null &&
                  !s.expired &&
                  !complete &&
                  enrollment != null) ...[
                if (s.geo)
                  _panel(
                    'Location and Face ID',
                    const Icon(Icons.location_on_outlined),
                    [
                      const Text(
                        'First verify your classroom location. Then send a fresh camera photo to check your registered Face ID.',
                      ),
                      OutlinedButton(
                        onPressed: usable ? _location : null,
                        child: Text(
                          verifiedFix?.usable == true
                              ? 'Recheck location'
                              : 'Check location',
                        ),
                      ),
                      FilledButton(
                        onPressed:
                            usable && registered && verifiedFix?.usable == true
                            ? _face
                            : null,
                        child: const Text('Verify Face ID'),
                      ),
                      if (!registered)
                        const Text(
                          'No active Face ID profile is recorded for this classroom.',
                        ),
                    ],
                  ),
                if (s.pinEnabled)
                  _panel('Teacher-issued PIN', const Icon(Icons.pin_outlined), [
                    const Text(
                      'Use this option only when your teacher shares the session PIN with you.',
                    ),
                    TextField(
                      controller: pin,
                      obscureText: true,
                      enabled: usable,
                      autocorrect: false,
                      enableSuggestions: false,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(6),
                      ],
                      decoration: const InputDecoration(
                        labelText: '6-digit PIN',
                      ),
                    ),
                    FilledButton(
                      onPressed: usable ? _pin : null,
                      child: const Text('Verify PIN'),
                    ),
                  ]),
              ],
              if (!widget.teacher && loaded)
                _panel(
                  'Classroom Face ID',
                  const Icon(Icons.face_retouching_natural),
                  [
                    Text(
                      enrollment == null
                          ? 'No linked enrollment found. Ask your teacher to check the roster.'
                          : registered
                          ? 'Registered for this classroom.'
                          : uncertainEnrollment
                          ? 'Registration was not confirmed. Refresh your profile or ask your teacher to reconcile the previous attempt before sending new photos.'
                          : 'Not registered for this classroom.',
                    ),
                    if (enrollment != null &&
                        !registered &&
                        !captureEnrollment &&
                        !uncertainEnrollment)
                      OutlinedButton(
                        onPressed: busy ? null : _beginEnroll,
                        child: const Text('Set up Face ID'),
                      ),
                    if (captureEnrollment) ...[
                      Text(
                        '${samples.length}/5 samples captured. Use a slightly different angle for each one.',
                      ),
                      if (samples.length < 5)
                        FilledButton.icon(
                          onPressed: busy ? null : _capture,
                          icon: const Icon(Icons.camera_alt_outlined),
                          label: const Text('Capture next sample'),
                        )
                      else
                        FilledButton(
                          onPressed: busy ? null : _register,
                          child: const Text('Submit registration'),
                        ),
                      TextButton(
                        onPressed: busy || submittingRegistration
                            ? null
                            : () => setState(() {
                                _erase();
                                captureEnrollment = false;
                                enrollOp = null;
                              }),
                        child: const Text('Discard samples'),
                      ),
                    ],
                    const Text(
                      'If camera or location checks are not accessible to you, ask your teacher for an alternative.',
                    ),
                  ],
                ),
              if (loaded && (widget.teacher || enrollment != null))
                OutlinedButton.icon(
                  onPressed: busy ? null : _records,
                  icon: const Icon(Icons.history),
                  label: Text(
                    widget.teacher
                        ? 'Register and appeals'
                        : 'My attendance records',
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _message(String text, Color color, IconData icon) => Container(
    margin: const EdgeInsets.only(top: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ],
    ),
  );
  Widget _panel(String title, Icon icon, List<Widget> children) => Card(
    margin: const EdgeInsets.only(top: 16),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              icon,
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          for (final child in children) ...[const SizedBox(height: 10), child],
        ],
      ),
    ),
  );
}
