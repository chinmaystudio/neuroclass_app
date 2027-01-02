import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:neuroclassmobile/core/neuro_api.dart';
import 'package:neuroclassmobile/features/attendance/attendance_repository.dart';

class CaptureApi extends Fake implements NeuroApi {
  String? path, method;
  Object? body, response;
  Map<String, String>? query, fields;
  List<http.MultipartFile> uploads = [];
  List<int>? bytes;
  String? fileField;
  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    this.path = path;
    method = 'GET';
    this.query = query;
    return response;
  }

  @override
  Future<dynamic> post(String path, {Object? body}) async {
    this.path = path;
    method = 'POST';
    this.body = body;
    return response;
  }

  @override
  Future<dynamic> patch(String path, {Object? body}) async {
    this.path = path;
    method = 'PATCH';
    this.body = body;
    return response;
  }

  @override
  Future<dynamic> multipart(
    String path, {
    Map<String, String> fields = const {},
    List<http.MultipartFile> files = const [],
    List<int>? bytes,
    String? filename,
    String? mimeType,
    String fileField = 'file',
    String method = 'POST',
  }) async {
    this.path = path;
    this.fields = fields;
    uploads = files;
    this.bytes = bytes;
    this.fileField = fileField;
    return response;
  }
}

void main() {
  test(
    'legacy attendance email is verified and bound to the original account',
    () {
      String? lookup(String? uid, String? email, String? confirmed) =>
          verifiedAttendanceEmail(
            expectedUid: 'owner',
            currentUid: uid,
            email: email,
            emailConfirmedAt: confirmed,
          );
      expect(
        lookup('owner', '  teacher@example.invalid ', 'confirmed'),
        'teacher@example.invalid',
      );
      expect(lookup('owner', 'teacher@example.invalid', null), isNull);
      expect(lookup('owner', 'teacher@example.invalid', ''), isNull);
      expect(lookup('owner', '   ', 'confirmed'), isNull);
      expect(
        () => lookup('switched', 'teacher@example.invalid', 'confirmed'),
        throwsA(isA<AttendanceProblem>()),
      );
      expect(() => lookup(null, null, null), throwsA(isA<AttendanceProblem>()));
    },
  );
  late CaptureApi api;
  late AttendanceRepository repo;
  setUp(() {
    api = CaptureApi();
    repo = AttendanceRepository(api);
  });
  final session = {
    'id': 'session-1',
    'title': 'Class attendance',
    'session_code': 'NC-TEST',
    'verification_policy': {'pin': true, 'geofence': true},
  };
  GeoReading fix() => GeoReading(18.5, 73.8, 5, DateTime.now());
  test('student discovery uses the authenticated active endpoint and empty means no session', () async {
    api.response = {'session': null};
    expect(await repo.active('class-1', false), isNull);
    expect(api.path, '/api/attendance/active');
    expect(api.query, {'classroomId': 'class-1'});
    api.response = {'session': session};
    expect((await repo.active('class-1', false))?.geo, isTrue);
  });
  test(
    'open, close and report use the canonical classroom ID and server receipt',
    () async {
      api.response = {'session': session, 'pin': '123456'};
      final opened = await repo.open('class-1', 'Physics', 15, 100, fix());
      expect(api.path, '/api/attendance/session');
      expect(api.method, 'POST');
      expect((api.body as Map)['attendanceMode'], 'multi_level');
      expect(opened.pin, '123456');
      api.response = {
        'session': {'id': 'session-1', 'status': 'closed'},
        'report': {'presentCount': 3},
      };
      expect((await repo.close('session-1'))['presentCount'], 3);
      expect(api.method, 'PATCH');
      api.response = {
        'session': {'id': 'other', 'status': 'closed'},
      };
      await expectLater(
        repo.close('session-1'),
        throwsA(isA<AttendanceProblem>()),
      );
    },
  );
  test('PIN uses a stable request identifier and does not accept a pending attempt as a mark', () async {
    api.response = {
      'ok': true,
      'replay': true,
      'attempt': {'status': 'accepted'},
    };
    final result = await repo.pin('session-1', '123456', 'same-request');
    expect(api.body, {
      'sessionId': 'session-1',
      'pin': '123456',
      'idempotencyKey': 'same-request',
    });
    expect(
      AttendanceRepository.confirmed(
        result,
        classroom: 'c',
        session: 's',
        student: 'me',
      ),
      isFalse,
    );
    final row = {
      'ok': true,
      'attendance': {
        'id': 'row',
        'classroom_id': 'c',
        'session_id': 's',
        'student_id': 'me',
        'status': 'Present',
      },
    };
    expect(
      AttendanceRepository.confirmed(
        row,
        classroom: 'c',
        session: 's',
        student: 'me',
      ),
      isTrue,
    );
    expect(
      AttendanceRepository.confirmed(
        row,
        classroom: 'other',
        session: 's',
        student: 'me',
      ),
      isFalse,
    );
    await expectLater(
      repo.pin('s', '12', 'id'),
      throwsA(isA<AttendanceProblem>()),
    );
  });
  test('face check requires a fresh server-verified location and sends no client face score', () async {
    api.response = {'ok': false, 'locationStatus': 'OUTSIDE_RADIUS'};
    await expectLater(
      repo.checkLocation('s', fix()),
      throwsA(isA<AttendanceProblem>()),
    );
    final photo = Uint8List.fromList([255, 216, 255, 1]);
    final stale = GeoReading(
      1,
      1,
      5,
      DateTime.now().subtract(const Duration(minutes: 2)),
    );
    await expectLater(
      repo.face('s', stale, photo, 'key'),
      throwsA(isA<AttendanceProblem>()),
    );
    api.response = {'ok': true};
    await repo.face('s', fix(), photo, 'key');
    expect(api.path, '/api/attendance/student-face');
    expect(
      api.fields?.keys,
      unorderedEquals([
        'sessionId',
        'studentLatitude',
        'studentLongitude',
        'locationAccuracy',
        'idempotencyKey',
      ]),
    );
    expect(api.fileField, 'file');
    expect(api.bytes, photo);
  });
  test('enrollment uses five repeated files fields, no template or local success inference', () async {
    final photos = List.generate(
      5,
      (i) => Uint8List.fromList([255, 216, 255, i]),
    );
    api.response = {'success': false, 'status': 'rejected'};
    await expectLater(
      repo.register('c', 's', photos, 'op'),
      throwsA(isA<AttendanceProblem>()),
    );
    api.response = {
      'success': true,
      'status': 'accepted',
      'profile_status': 'active',
    };
    await repo.register('c', 's', photos, 'op');
    expect(api.path, '/api/students/face-registration');
    expect(api.fields, {
      'student_id': 's',
      'classroom_id': 'c',
      'registration_session_id': 'op',
    });
    expect(api.uploads.map((f) => f.field), everyElement('files'));
    expect(api.uploads, hasLength(5));
    expect(api.uploads.first.contentType.toString(), 'image/jpeg');
  });
}
