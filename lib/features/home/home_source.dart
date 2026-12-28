import 'dart:async';
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/neuro_api.dart';

typedef HomeJson = Map<String, dynamic>;
String _text(dynamic v) => v is String ? v.trim() : '';
String? _optional(dynamic v) => _text(v).isEmpty ? null : _text(v);
String safeHomeError(Object? error) {
  if (error is ApiException) return error.message;
  if (error is HomeFailure) return error.message;
  if (error is TimeoutException) {
    return 'The request timed out. Check your connection and refresh.';
  }
  if (error is PostgrestException) {
    if (error.code == '42501' || error.code == '28000') {
      return 'Access was not granted for this account. Sign in again or check your classroom membership.';
    }
    if (error.code == 'P0001' || error.code == '22023') {
      final m = error.message.toLowerCase();
      if (m.contains('too many')) {
        return 'Too many join attempts. Wait before trying again.';
      }
      if (m.contains('not found') || m.contains('code')) {
        return 'No classroom matches that code. Check it with your teacher.';
      }
      if (m.contains('own classroom')) {
        return 'You cannot join your own classroom as a student.';
      }
    }
  }
  return 'Could not complete the request. Check your connection and try again.';
}

class HomeFailure implements Exception {
  const HomeFailure(this.message);
  final String message;
}

class NeuroClassroom {
  const NeuroClassroom({
    required this.id,
    required this.name,
    this.subject = '',
    this.code = '',
    this.status = '',
    this.joined,
  });
  factory NeuroClassroom.fromJson(HomeJson m, {DateTime? joined}) =>
      NeuroClassroom(
        id: _text(m['id']),
        name: _text(m['name']).isEmpty ? 'Classroom' : _text(m['name']),
        subject: _text(m['subject']),
        code: _text(m['code']),
        status: _text(m['status']),
        joined: joined,
      );
  final String id, name, subject, code, status;
  final DateTime? joined;
}

class HomeProfile {
  const HomeProfile({
    required this.name,
    required this.email,
    required this.phone,
    required this.mail,
  });
  final String name, email, phone;
  final bool mail;
}

class HomeExam {
  const HomeExam({
    required this.id,
    required this.title,
    required this.classId,
    required this.className,
    required this.status,
    required this.availability,
    this.score,
    this.maximum,
    this.pendingReview,
    this.active,
    this.percentage,
    this.lastAttemptId,
    this.submittedAt,
    this.canStart,
  });
  factory HomeExam.fromJson(
    HomeJson m,
    bool teacher, {
    NeuroClassroom? forClass,
  }) {
    final stats = m['stats'], result = m['result'];
    // The student listing may carry partial records from older deployments.
    // Only show a score explicitly marked published by the user's own endpoint.
    final published =
        !teacher && m['myStatus'] == 'results_published' && result is Map;
    return HomeExam(
      id: _text(m['id']),
      title: _text(m['title']).isEmpty ? 'Class test' : _text(m['title']),
      classId: forClass?.id ?? _text(m['classroomId']),
      className: forClass?.name ?? _text(m['classroomName']),
      percentage: published && result['percentage'] is num
          ? result['percentage'] as num
          : null,
      lastAttemptId: teacher ? null : _optional(m['lastAttemptId']),
      submittedAt: DateTime.tryParse(_text(m['submittedAt'])),
      canStart: m['canStart'] is bool ? m['canStart'] as bool : null,
      status: _text(teacher ? m['status'] : m['myStatus']),
      availability: _text(m['availability']),
      score: published && result['score'] is num
          ? result['score'] as num
          : null,
      maximum: published && result['maxScore'] is num
          ? result['maxScore'] as num
          : null,
      pendingReview: teacher && stats is Map && stats['pendingReview'] is int
          ? stats['pendingReview'] as int
          : null,
      active: teacher && stats is Map && stats['active'] is int
          ? stats['active'] as int
          : null,
    );
  }
  final String id, title, classId, className, status, availability;
  final num? score, maximum, percentage;
  final DateTime? submittedAt;
  final String? lastAttemptId;
  final bool? canStart;
  final int? pendingReview, active;
}

abstract interface class HomeSource {
  Future<List<NeuroClassroom>> classrooms();
  Future<NeuroClassroom> create(String name);
  Future<String> join({
    required String code,
    required String name,
    String? roll,
  });
  Future<HomeProfile> profile();
  Future<bool> faceRegistered();
  Future<int> clearOwnFaceData();
  Future<void> deleteClassroom(NeuroClassroom room);
  Future<void> saveProfile({
    required String name,
    required String phone,
    required bool mail,
  });
  Future<List<HomeExam>> tests({NeuroClassroom? classroom});
}

class SupabaseHomeSource implements HomeSource {
  SupabaseHomeSource(this.api, this.uid, this.isTeacher);
  final NeuroApi api;
  final String uid;
  final bool isTeacher;
  SupabaseClient get _db => api.client;
  void _session() {
    if (_db.auth.currentUser?.id != uid) {
      throw const HomeFailure(
        'Your sign-in has changed. Reopen your dashboard.',
      );
    }
  }

  static const _cols = 'id,name,code,subject,status';
  @override
  Future<List<NeuroClassroom>> classrooms() async {
    _session();
    const pageSize = 100;
    final out = <String, NeuroClassroom>{};
    for (var offset = 0; ; offset += pageSize) {
      final List<dynamic> rows = isTeacher
          ? await _db
                .from('classrooms')
                .select(_cols)
                .eq('user_id', uid)
                .order('created_at', ascending: false)
                .order('id')
                .range(offset, offset + pageSize - 1)
                .timeout(const Duration(seconds: 20))
          : await _db
                .from('students')
                .select('id,classroom_id,joined_at,classrooms($_cols)')
                .eq('user_id', uid)
                .order('joined_at', ascending: false)
                .order('id')
                .range(offset, offset + pageSize - 1)
                .timeout(const Duration(seconds: 20));
      _session();
      for (final raw in rows) {
        if (raw is! Map) continue;
        final record = isTeacher ? raw : raw['classrooms'];
        if (record is! Map) continue;
        final item = NeuroClassroom.fromJson(
          Map<String, dynamic>.from(record),
          joined: DateTime.tryParse(_text(raw['joined_at'])),
        );
        if (item.id.isNotEmpty) out.putIfAbsent(item.id, () => item);
      }
      if (rows.length < pageSize) break;
    }
    return List.unmodifiable(out.values);
  }

  @override
  Future<NeuroClassroom> create(String name) async {
    _session();
    if (!isTeacher) {
      throw const HomeFailure('Only teachers may create a classroom.');
    }
    final title = name.trim();
    if (title.isEmpty || title.length > 120) {
      throw const HomeFailure('Enter a classroom name of 1–120 characters.');
    }
    final rng = Random.secure();
    const letters = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    for (var i = 0; i < 3; i++) {
      final code = List.generate(
        6,
        (_) => letters[rng.nextInt(letters.length)],
      ).join();
      try {
        final row = await _db
            .from('classrooms')
            .insert({
              'name': title,
              'code': code,
              'students': 0,
              'attendance': '0%',
              'status': 'Active',
              'user_id': uid,
            })
            .select(_cols)
            .single()
            .timeout(const Duration(seconds: 20));
        _session();
        return NeuroClassroom.fromJson(row);
      } on PostgrestException catch (e) {
        if (e.code != '23505' || i == 2) rethrow;
      } on TimeoutException {
        throw const HomeFailure(
          'Creation was not confirmed. Refresh your classroom list before creating another.',
        );
      }
    }
    throw const HomeFailure('Could not assign a class code. Please try again.');
  }

  @override
  Future<String> join({
    required String code,
    required String name,
    String? roll,
  }) async {
    _session();
    if (isTeacher) {
      throw const HomeFailure('Only student accounts can join by code.');
    }
    final n = name.trim(), c = code.trim().toUpperCase();
    if (c.isEmpty || c.length > 32 || n.length < 2 || n.length > 120) {
      throw const HomeFailure(
        'Enter your class code and a full name of 2–120 characters.',
      );
    }
    final data = await _db
        .rpc(
          'nc_join_classroom',
          params: {
            'p_code': c,
            'p_name': n,
            'p_roll_number': _optional(roll),
            'p_phone': null,
          },
        )
        .timeout(const Duration(seconds: 20));
    _session();
    final row = data is List && data.isNotEmpty ? data.first : data;
    if (row is! Map ||
        _text(row['student_id']).isEmpty ||
        _text(row['classroom_id']).isEmpty) {
      throw const HomeFailure(
        'Enrollment was not confirmed. Refresh your classes before retrying.',
      );
    }
    return _text(row['classroom_name']).isEmpty
        ? 'Classroom'
        : _text(row['classroom_name']);
  }

  @override
  Future<HomeProfile> profile() async {
    _session();
    final row = await _db
        .from('users')
        .select('displayname,email,mobile_number,email_notifications')
        .eq('uid', uid)
        .maybeSingle()
        .timeout(const Duration(seconds: 20));
    _session();
    if (row == null) {
      throw const HomeFailure(
        'Your profile is unavailable. Refresh or contact your institution.',
      );
    }
    return HomeProfile(
      name: _text(row['displayname']),
      email: _text(row['email']).isEmpty
          ? _text(_db.auth.currentUser?.email)
          : _text(row['email']),
      phone: _text(row['mobile_number']),
      mail: row['email_notifications'] != false,
    );
  }

  @override
  Future<void> saveProfile({
    required String name,
    required String phone,
    required bool mail,
  }) async {
    _session();
    final n = name.trim();
    if (n.isEmpty || n.length > 120 || phone.trim().length > 40) {
      throw const HomeFailure(
        'Enter a name and a valid optional phone number.',
      );
    }
    final row = await _db
        .from('users')
        .update({
          'displayname': n,
          'mobile_number': _optional(phone),
          if (!isTeacher) 'email_notifications': mail,
        })
        .eq('uid', uid)
        .select('uid')
        .maybeSingle()
        .timeout(const Duration(seconds: 20));
    _session();
    if (row == null) {
      throw const HomeFailure(
        'No profile change was confirmed for this account.',
      );
    }
  }

  @override
  Future<bool> faceRegistered() async {
    _session();
    if (isTeacher) {
      throw const HomeFailure(
        'Only student accounts have a student Face ID setting.',
      );
    }
    final rows = await _db
        .from('students')
        .select('id')
        .eq('user_id', uid)
        .eq('face_registration_status', 'REGISTERED')
        .limit(1)
        .timeout(const Duration(seconds: 15));
    _session();
    return rows.isNotEmpty;
  }

  @override
  Future<int> clearOwnFaceData() async {
    _session();
    if (isTeacher) {
      throw const HomeFailure(
        'Only student accounts have a student Face ID setting.',
      );
    }
    try {
      final result = await _db
          .rpc('nc_clear_my_face_data')
          .timeout(const Duration(seconds: 20));
      _session();
      if (result is int && result >= 0) return result;
      throw const HomeFailure(
        'Face ID deletion was not confirmed. Refresh the registration status before retrying.',
      );
    } on TimeoutException {
      throw const HomeFailure(
        'Face ID deletion was not confirmed. Refresh the registration status before retrying.',
      );
    }
  }

  @override
  Future<void> deleteClassroom(NeuroClassroom room) async {
    _session();
    if (!isTeacher) {
      throw const HomeFailure('Only the classroom owner can delete it.');
    }
    final result = await api.post(
      '/api/classrooms/delete',
      body: {'classroom_id': room.id},
    );
    _session();
    if (result is! Map ||
        result['success'] != true ||
        result['deleted'] != room.id) {
      throw const HomeFailure(
        'Classroom deletion was not confirmed. Refresh the list before retrying.',
      );
    }
  }

  @override
  Future<List<HomeExam>> tests({NeuroClassroom? classroom}) async {
    _session();
    if (isTeacher && classroom == null) {
      throw const HomeFailure('Choose a classroom to view its tests.');
    }
    final route = classroom == null
        ? '/api/v1/me/tests'
        : '/api/v1/classrooms/${Uri.encodeComponent(classroom.id)}/tests';
    final data = await api.get(route);
    _session();
    if (data is! Map || data['tests'] is! List) {
      throw const HomeFailure('The test list could not be read.');
    }
    return List.unmodifiable(
      (data['tests'] as List).whereType<Map>().map(
        (r) => HomeExam.fromJson(
          Map<String, dynamic>.from(r),
          isTeacher,
          forClass: classroom,
        ),
      ),
    );
  }
}
