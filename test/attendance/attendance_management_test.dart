import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuroclassmobile/features/attendance/attendance_device.dart';
import 'package:neuroclassmobile/features/attendance/attendance_group.dart';
import 'package:neuroclassmobile/features/attendance/attendance_management.dart';
import 'package:neuroclassmobile/features/attendance/attendance_records.dart';
import 'package:neuroclassmobile/features/attendance/attendance_repository.dart';

import 'attendance_repository_test.dart' show CaptureApi;

class ReviewMock extends Fake implements AttendanceManagement {
  int photos = 0, decisions = 0, appealsSent = 0, resolved = 0, corrections = 0;
  @override
  Future<void> startCameraSession(String c, String id) async {}
  @override
  Future<List<JsonMap>> captureForReview(
    String c,
    String id,
    Uint8List bytes,
  ) async {
    photos++;
    return [
      {
        'id': 'obs',
        'student': 'student',
        'name': 'Example Student',
        'status': 'REVIEW',
      },
    ];
  }

  @override
  Future<List<JsonMap>> roster(String c, String search) async => [
    {'id': 'student', 'name': 'Example Student', 'roll_number': '02'},
  ];
  @override
  Future<void> review(
    String id,
    String obs,
    String? student,
    String decision,
  ) async {
    decisions++;
  }

  @override
  Future<List<JsonMap>> appeals(String c, bool t, int off) async => [
    {
      'id': 'a',
      'attendance_id': 'r',
      'reason': 'Review my earlier mark',
      'status': resolved > 0 ? 'accepted' : 'open',
    },
  ];
  @override
  Future<List<JsonMap>> records(String c, String? student, int off) async => [
    {'id': 'r', 'student_name': 'Example Student', 'status': 'Absent'},
  ];
  @override
  Future<void> appeal(String c, String id, String reason) async {
    appealsSent++;
  }

  @override
  Future<void> resolve(
    String c,
    String id,
    bool accepted,
    String reason,
  ) async {
    resolved++;
  }

  @override
  Future<void> correct(String id, String status, String reason) async {
    corrections++;
  }
}

class GroupDevice extends Fake implements AttendanceDevice {
  int captures = 0;
  @override
  Future<Uint8List?> groupPhoto() async {
    captures++;
    return Uint8List.fromList([255, 216, 255, 1]);
  }
}

void main() {
  test('one classroom photo creates suggestions only; review/correction require exact receipts', () async {
    final api = CaptureApi(),
        manager = AttendanceManagement(AttendanceRepository(api));
    api.response = {
      'results': [
        {
          'observation_id': 'o',
          'student_id': 's',
          'status': 'REVIEW',
          'name': 'Synthetic',
          'embedding': [1, 2, 3],
        },
      ],
    };
    final results = await manager.captureForReview(
      'c',
      'session',
      Uint8List.fromList([1, 2]),
    );
    expect(api.fields?['capture_mode'], 'live');
    expect(api.path, '/api/attendance/frame');
    expect(results.single.containsKey('embedding'), isFalse);
    api.response = {
      'session_id': 'session',
      'observation_id': 'o',
      'status': 'REVIEW_RECORDED',
    };
    await manager.review('session', 'o', 's', 'CONFIRM');
    expect(api.path, '/api/attendance/review');
    expect((api.body as Map)['student_id'], 's');
    await expectLater(
      manager.review('session', 'o', null, 'CONFIRM'),
      throwsA(isA<AttendanceProblem>()),
    );
    api.response = {
      'attendance': {'id': 'other', 'status': 'Late'},
      'correction': {'id': 'receipt'},
    };
    await expectLater(
      manager.correct('r', 'Late', 'Reviewed time of arrival.'),
      throwsA(isA<AttendanceProblem>()),
    );
  });
  Future<void> settle(WidgetTester t) async {
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
  }

  Future<void> tap(WidgetTester t, String label) async {
    final f = find.text(label).last;
    await t.ensureVisible(f);
    await t.tap(f);
    await settle(t);
  }

  testWidgets(
    'a group photo is never sent or marked from the initial consent alone',
    (t) async {
      final manager = ReviewMock(), device = GroupDevice();
      await t.pumpWidget(
        MaterialApp(
          home: AttendanceGroupPage(
            manager: manager,
            device: device,
            session: const AttendanceSession(id: 'session', title: 'Synthetic'),
            classroom: 'c',
          ),
        ),
      );
      await settle(t);
      await tap(t, 'Prepare camera service');
      await tap(t, 'Capture a group photo');
      await tap(t, 'Cancel');
      expect(device.captures, 0);
      await tap(t, 'Capture a group photo');
      await tap(t, 'Open rear camera');
      await tap(t, 'Cancel');
      expect(device.captures, 1);
      expect(manager.photos, 0);
      await tap(t, 'Capture a group photo');
      await tap(t, 'Open rear camera');
      await tap(t, 'Send for review');
      expect(manager.photos, 1);
      expect(manager.decisions, 0);
      await tap(t, 'Choose student · Present');
      await tap(t, 'Example Student');
      await tap(t, 'Cancel');
      expect(manager.decisions, 0);
      await tap(t, 'Choose student · Present');
      await tap(t, 'Example Student');
      await tap(t, 'Save mark');
      expect(manager.decisions, 1);
    },
  );
  testWidgets('accepting an appeal never silently rewrites the register', (
    t,
  ) async {
    final m = ReviewMock();
    await t.pumpWidget(
      MaterialApp(
        home: AttendanceRecordsPage(manager: m, classroom: 'c', teacher: true),
      ),
    );
    await settle(t);
    await tap(t, 'Appeals');
    await tap(t, 'Accept appeal');
    await t.enterText(find.byType(TextField), 'Verified by the teacher.');
    await settle(t);
    await tap(t, 'Accept appeal');
    expect(m.resolved, 1);
    expect(m.corrections, 0);
  });
  testWidgets('a student can submit an appeal for the selected record only', (
    t,
  ) async {
    final m = ReviewMock();
    await t.pumpWidget(
      MaterialApp(
        home: AttendanceRecordsPage(
          manager: m,
          classroom: 'c',
          teacher: false,
          student: 's',
        ),
      ),
    );
    await settle(t);
    await tap(t, 'Request correction');
    expect(m.appealsSent, 0);
    await t.enterText(find.byType(TextField), 'I attended the session.');
    await settle(t);
    await tap(t, 'Send appeal');
    expect(m.appealsSent, 1);
    expect(find.text('Correct mark'), findsNothing);
  });
}
