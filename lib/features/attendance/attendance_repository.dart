import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../core/neuro_api.dart';

typedef JsonMap = Map<String, dynamic>;
JsonMap attendanceMap(Object? value) {
  if (value is! Map) {
    throw const AttendanceProblem(
      'The server response was incomplete. Refresh to check the record.',
    );
  }
  return Map<String, dynamic>.from(value);
}

/// Legacy unlinked rosters may be matched only by the current, confirmed
/// account's exact email. A linked roster always takes priority at the caller.
String? verifiedAttendanceEmail({
  required String expectedUid,
  required String? currentUid,
  required String? email,
  required String? emailConfirmedAt,
}) {
  if (currentUid != expectedUid) {
    throw const AttendanceProblem('Account changed. Reopen attendance.');
  }
  final value = email?.trim();
  if (emailConfirmedAt == null ||
      emailConfirmedAt.isEmpty ||
      value == null ||
      value.isEmpty) {
    return null;
  }
  return value;
}

class AttendanceProblem implements Exception {
  const AttendanceProblem(this.message);
  final String message;
  @override
  String toString() => message;
}

String attendanceRequestId() {
  final r = Random.secure();
  final bytes = List<int>.generate(16, (_) => r.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final s = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
}

class AttendanceSession {
  const AttendanceSession({
    required this.id,
    required this.title,
    this.endsAt,
    this.geo = false,
    this.pinEnabled = false,
    this.code,
    this.radius,
  });
  final String id, title;
  final DateTime? endsAt;
  final bool geo, pinEnabled;
  final String? code;
  final num? radius;
  bool get expired => endsAt != null && !endsAt!.isAfter(DateTime.now());
  factory AttendanceSession.from(Object? source) {
    final m = attendanceMap(source),
        policy = m['verification_policy'] is Map
            ? attendanceMap(m['verification_policy'])
            : <String, dynamic>{};
    if (m['id'] is! String || (m['id'] as String).isEmpty) {
      throw const AttendanceProblem('The session has no valid ID.');
    }
    return AttendanceSession(
      id: m['id'],
      title: m['title'] is String ? m['title'] : 'Class attendance',
      code: m['session_code'] as String?,
      endsAt: DateTime.tryParse(
        (m['ends_at'] ?? m['expires_at'] ?? '').toString(),
      ),
      geo: policy['geofence'] == true,
      pinEnabled: policy['pin'] == true,
      radius: m['radius_meters'] as num?,
    );
  }
}

class GeoReading {
  const GeoReading(this.lat, this.lng, this.accuracy, this.time);
  final double lat, lng, accuracy;
  final DateTime time;
  bool get usable =>
      lat.isFinite &&
      lng.isFinite &&
      accuracy.isFinite &&
      lat.abs() <= 90 &&
      lng.abs() <= 180 &&
      accuracy >= 0 &&
      !time.isAfter(DateTime.now().add(const Duration(seconds: 5))) &&
      DateTime.now().difference(time) <= const Duration(seconds: 30);
}

class AttendanceRepository {
  AttendanceRepository(this.api);
  final NeuroApi api;
  String get _uid =>
      api.client.auth.currentUser?.id ??
      (throw const AttendanceProblem('Sign in to continue.'));
  Future<AttendanceSession?> active(String classroom, bool teacher) async {
    Object? raw;
    if (teacher) {
      final uid = _uid;
      raw = await api.client
          .from('attendance_sessions')
          .select(
            'id,classroom_id,title,status,ends_at,verification_policy,session_code,radius_meters',
          )
          .eq('classroom_id', classroom)
          .eq('teacher_id', uid)
          .eq('status', 'open')
          .gt('ends_at', DateTime.now().toUtc().toIso8601String())
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle()
          .timeout(const Duration(seconds: 20));
      if (_uid != uid) {
        throw const AttendanceProblem('Account changed. Reopen attendance.');
      }
    } else {
      raw = attendanceMap(
        await api.get(
          '/api/attendance/active',
          query: {'classroomId': classroom},
        ),
      )['session'];
    }
    return raw == null ? null : AttendanceSession.from(raw);
  }

  Future<JsonMap?> enrollment(String classroom) async {
    final uid = _uid;
    const cols = 'id,name,face_registration_status';
    var row = await api.client
        .from('students')
        .select(cols)
        .eq('classroom_id', classroom)
        .eq('user_id', uid)
        .maybeSingle()
        .timeout(const Duration(seconds: 20));
    final user = api.client.auth.currentUser;
    final email = verifiedAttendanceEmail(
      expectedUid: uid,
      currentUid: user?.id,
      email: user?.email,
      emailConfirmedAt: user?.emailConfirmedAt,
    );
    if (row == null && email != null) {
      row = await api.client
          .from('students')
          .select(cols)
          .eq('classroom_id', classroom)
          .isFilter('user_id', null)
          .eq('email', email)
          .maybeSingle()
          .timeout(const Duration(seconds: 20));
    }
    if (_uid != uid) {
      throw const AttendanceProblem('Account changed. Reopen attendance.');
    }
    return row == null ? null : attendanceMap(row);
  }

  Future<String?> ownMark(
    String classroom,
    String session,
    String student,
  ) async {
    final uid = _uid;
    final row = await api.client
        .from('attendance')
        .select('status')
        .eq('classroom_id', classroom)
        .eq('session_id', session)
        .eq('student_id', student)
        .maybeSingle()
        .timeout(const Duration(seconds: 20));
    if (_uid != uid) {
      throw const AttendanceProblem('Account changed. Reopen attendance.');
    }
    return row?['status'] as String?;
  }

  Future<({AttendanceSession session, String? pin})> open(
    String classroom,
    String title,
    int minutes,
    int radius,
    GeoReading fix,
  ) async {
    if (!fix.usable) {
      throw const AttendanceProblem('A fresh location is needed. Try again.');
    }
    final data = attendanceMap(
      await api.post(
        '/api/attendance/session',
        body: {
          'classroomId': classroom,
          'title': title,
          'durationMinutes': minutes,
          'attendanceMode': 'multi_level',
          'radiusMeters': radius,
          'teacherLatitude': fix.lat,
          'teacherLongitude': fix.lng,
          'teacherLocationAccuracy': fix.accuracy,
        },
      ),
    );
    return (
      session: AttendanceSession.from(data['session']),
      pin: data['pin']?.toString(),
    );
  }

  Future<JsonMap> close(String sessionId) async {
    final data = attendanceMap(
      await api.patch(
        '/api/attendance/session',
        body: {'sessionId': sessionId},
      ),
    );
    final session = attendanceMap(data['session']);
    if (session['id'] != sessionId ||
        session['status']?.toString().toLowerCase() != 'closed') {
      throw const AttendanceProblem(
        'Closure was not confirmed. Refresh before retrying.',
      );
    }
    final report = data['report'] is Map
        ? attendanceMap(data['report'])
        : <String, dynamic>{};
    // The API may return an entire roster. Only aggregate counts are needed here.
    return {
      for (final key in ['presentCount', 'rosterCount', 'absentCount'])
        if (report[key] is num) key: report[key],
    };
  }

  Future<void> finishManual(String id) async {
    await api.post('/api/attendance/finalize', body: {'session_id': id});
  }

  Future<void> checkLocation(String id, GeoReading fix) async {
    if (!fix.usable) {
      throw const AttendanceProblem(
        'Location expired or is unavailable. Get a fresh location.',
      );
    }
    final data = attendanceMap(
      await api.post(
        '/api/attendance/location',
        body: {
          'sessionId': id,
          'studentLatitude': fix.lat,
          'studentLongitude': fix.lng,
          'locationAccuracy': fix.accuracy,
        },
      ),
    );
    if (data['ok'] != true || data['locationStatus'] != 'LOCATION_VERIFIED') {
      throw const AttendanceProblem(
        'The server did not confirm your classroom location. Ask your teacher for help.',
      );
    }
  }

  Future<JsonMap> pin(String id, String pin, String key) async {
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
      throw const AttendanceProblem(
        'Enter the six-digit PIN from your teacher.',
      );
    }
    return attendanceMap(
      await api.post(
        '/api/attendance/verify',
        body: {'sessionId': id, 'pin': pin, 'idempotencyKey': key},
      ),
    );
  }

  Future<JsonMap> face(
    String id,
    GeoReading fix,
    Uint8List photo,
    String key,
  ) async {
    if (!fix.usable) {
      throw const AttendanceProblem(
        'Location expired. Check it again before verifying.',
      );
    }
    return attendanceMap(
      await api.multipart(
        '/api/attendance/student-face',
        fields: {
          'sessionId': id,
          'studentLatitude': fix.lat.toString(),
          'studentLongitude': fix.lng.toString(),
          'locationAccuracy': fix.accuracy.toString(),
          'idempotencyKey': key,
        },
        bytes: photo,
        filename: 'face.jpg',
        mimeType: 'image/jpeg',
        fileField: 'file',
      ),
    );
  }

  Future<void> register(
    String classroom,
    String student,
    List<Uint8List> photos,
    String key,
  ) async {
    if (photos.length != 5 ||
        photos.any((p) => p.isEmpty || p.length > 700000)) {
      throw const AttendanceProblem(
        'Capture five small JPEG samples before registering.',
      );
    }
    final result = attendanceMap(
      await api.multipart(
        '/api/students/face-registration',
        fields: {
          'student_id': student,
          'classroom_id': classroom,
          'registration_session_id': key,
        },
        files: [
          for (var i = 0; i < photos.length; i++)
            http.MultipartFile.fromBytes(
              'files',
              photos[i],
              filename: 'sample_${i + 1}.jpg',
              contentType: http.MediaType('image', 'jpeg'),
            ),
        ],
      ),
    );
    if (result['success'] != true ||
        result['status'] != 'accepted' ||
        result['profile_status'] != 'active') {
      throw const AttendanceProblem(
        'Face registration was not confirmed. Refresh the profile or contact your teacher.',
      );
    }
  }

  static bool confirmed(
    JsonMap receipt, {
    required String classroom,
    required String session,
    required String student,
  }) {
    final a = receipt['attendance'];
    return receipt['ok'] == true &&
        a is Map &&
        a['id'] is String &&
        a['classroom_id'] == classroom &&
        a['session_id'] == session &&
        a['student_id'] == student &&
        (a['status'] == 'Present' || a['status'] == 'Late');
  }
}
