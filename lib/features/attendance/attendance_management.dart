import 'dart:typed_data';

import 'attendance_repository.dart';

/// Additional teacher workflows and RLS-scoped history. No service-role access.
class AttendanceManagement {
  AttendanceManagement(this.repo);
  final AttendanceRepository repo;
  Future<({AttendanceSession session, String? pin})> createManual(
    String classroom,
    String title,
    int minutes,
  ) async {
    final d = attendanceMap(
      await repo.api.post(
        '/api/attendance/session',
        body: {
          'classroomId': classroom,
          'title': title,
          'durationMinutes': minutes,
          'attendanceMode': 'manual',
        },
      ),
    );
    return (
      session: AttendanceSession.from(d['session']),
      pin: d['pin']?.toString(),
    );
  }

  Future<void> startCameraSession(String classroom, String id) async {
    await repo.api.post(
      '/api/attendance/start',
      body: {'classroom_id': classroom, 'session_id': id},
    );
  }

  Future<List<JsonMap>> captureForReview(
    String classroom,
    String id,
    Uint8List photo,
  ) async {
    final d = attendanceMap(
      await repo.api.multipart(
        '/api/attendance/frame',
        fields: {
          'classroom_id': classroom,
          'session_id': id,
          'capture_mode': 'live',
        },
        fileField: 'file',
        bytes: photo,
        filename: 'classroom.jpg',
        mimeType: 'image/jpeg',
      ),
    );
    if (d['results'] is! List) {
      throw const AttendanceProblem(
        'The provider did not return reviewable observations.',
      );
    }
    return [
      for (final r in (d['results'] as List).whereType<Map>())
        if (r['observation_id'] is String)
          {
            'id': r['observation_id'],
            'student': r['student_id'],
            'name': r['name'] ?? r['student_name'],
            'status': r['status'],
          },
    ];
  }

  Future<List<JsonMap>> roster(String c, String search) async {
    var q = repo.api.client
        .from('students')
        .select('id,name,roll_number')
        .eq('classroom_id', c);
    if (search.trim().isNotEmpty) {
      final term = search.trim().replaceAll(RegExp(r'[%_\\]'), '');
      if (term.isEmpty) return [];
      q = q.ilike('name', '%$term%');
    }
    final rows = await q.order('name').order('id').limit(60);
    return rows.map(attendanceMap).toList();
  }

  Future<void> review(
    String session,
    String observation,
    String? student,
    String decision,
  ) async {
    if (!{'CONFIRM', 'LATE', 'REJECT'}.contains(decision) ||
        (decision != 'REJECT' && student == null)) {
      throw const AttendanceProblem(
        'Choose a class member and review decision.',
      );
    }
    final d = attendanceMap(
      await repo.api.post(
        '/api/attendance/review',
        body: {
          'session_id': session,
          'observation_id': observation,
          'student_id': ?student,
          'decision': decision,
        },
      ),
    );
    if (d['observation_id'] != observation ||
        d['session_id'] != session ||
        d['status'] != 'REVIEW_RECORDED') {
      throw const AttendanceProblem(
        'Review not confirmed. Refresh the register before retrying.',
      );
    }
  }

  Future<List<JsonMap>> records(String c, String? student, int offset) async {
    var q = repo.api.client
        .from('attendance')
        .select(
          'id,session_id,status,student_id,student_name,verified_at,verified_method',
        )
        .eq('classroom_id', c);
    if (student != null) q = q.eq('student_id', student);
    final rows = await q
        .order('verified_at', ascending: false)
        .order('id')
        .range(offset, offset + 39);
    return rows.map(attendanceMap).toList();
  }

  Future<List<JsonMap>> appeals(String c, bool teacher, int offset) async {
    var q = repo.api.client
        .from('attendance_appeals')
        .select('id,attendance_id,status,reason,resolution,created_at')
        .eq('classroom_id', c);
    if (!teacher) {
      final uid = repo.api.client.auth.currentUser?.id;
      if (uid == null) throw const AttendanceProblem('Sign in again.');
      q = q.eq('student_id', uid);
    }
    final rows = await q
        .order('created_at', ascending: false)
        .order('id')
        .range(offset, offset + 39);
    return rows.map(attendanceMap).toList();
  }

  Future<void> appeal(String c, String record, String reason) async {
    final uid = repo.api.client.auth.currentUser?.id;
    final text = reason.trim();
    if (uid == null || text.length < 5 || text.length > 2000) {
      throw const AttendanceProblem(
        'A signed-in account and reason of 5–2000 characters are required.',
      );
    }
    final d = await repo.api.client
        .from('attendance_appeals')
        .insert({
          'attendance_id': record,
          'classroom_id': c,
          'student_id': uid,
          'reason': text,
        })
        .select('id,status')
        .single();
    if (d['status'] != 'open') {
      throw const AttendanceProblem('The appeal was not confirmed.');
    }
  }

  Future<String?> recordStatus(String c, String id) async {
    final d = await repo.api.client
        .from('attendance')
        .select('status')
        .eq('classroom_id', c)
        .eq('id', id)
        .maybeSingle();
    return d?['status']?.toString();
  }

  Future<void> correct(String record, String status, String reason) async {
    if (!{
          'Present',
          'Late',
          'Excused',
          'Absent',
          'Pending Review',
        }.contains(status) ||
        reason.trim().length < 5 ||
        reason.trim().length > 500) {
      throw const AttendanceProblem(
        'Provide a valid status and a reason of 5–500 characters.',
      );
    }
    final d = attendanceMap(
      await repo.api.post(
        '/api/attendance/correct',
        body: {
          'attendanceId': record,
          'newStatus': status,
          'reason': reason.trim(),
        },
      ),
    );
    if (d['attendance']?['id'] != record ||
        d['attendance']?['status'] != status ||
        d['correction']?['id'] == null) {
      throw const AttendanceProblem(
        'Correction unconfirmed. Refresh the record.',
      );
    }
  }

  Future<void> resolve(String c, String id, bool accept, String reason) async {
    final uid = repo.api.client.auth.currentUser?.id;
    if (uid == null ||
        reason.trim().length < 5 ||
        reason.trim().length > 2000) {
      throw const AttendanceProblem(
        'Please explain the decision (5–2000 characters).',
      );
    }
    final status = accept ? 'accepted' : 'rejected';
    final d = await repo.api.client
        .from('attendance_appeals')
        .update({
          'status': status,
          'resolution': reason.trim(),
          'resolved_by': uid,
          'resolved_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', id)
        .eq('classroom_id', c)
        .eq('status', 'open')
        .select('id,status')
        .maybeSingle();
    if (d == null || d['status'] != status) {
      throw const AttendanceProblem(
        'The appeal changed or is no longer open. Refresh before retrying.',
      );
    }
  }
}
