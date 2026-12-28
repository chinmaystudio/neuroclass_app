import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:neuroclassmobile/core/neuro_api.dart';
import 'package:neuroclassmobile/features/attendance/attendance_device.dart';
import 'package:neuroclassmobile/features/attendance/attendance_repository.dart';
import 'package:neuroclassmobile/features/attendance/attendance_screen.dart';

class MockApi extends Fake implements NeuroApi {
  @override
  final client = SupabaseClient(
    'http://localhost:9',
    'test-only',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );
}

class FakeRepo extends Fake implements AttendanceRepository {
  AttendanceSession? current;
  bool registered = true;
  int starts = 0, closes = 0, pins = 0, checks = 0, faces = 0, enrolls = 0;
  bool missingReceipt = false;
  @override
  Future<AttendanceSession?> active(String c, bool t) async => current;
  @override
  Future<JsonMap?> enrollment(String c) async => {
    'id': 'enrolled',
    'face_registration_status': registered ? 'REGISTERED' : 'NOT_REGISTERED',
  };
  @override
  Future<String?> ownMark(String c, String s, String id) async => null;
  @override
  Future<({AttendanceSession session, String? pin})> open(
    String c,
    String title,
    int minutes,
    int radius,
    GeoReading pos,
  ) async {
    starts++;
    current = const AttendanceSession(
      id: 'session',
      title: 'Lecture',
      geo: true,
      pinEnabled: true,
    );
    return (session: current!, pin: '678901');
  }

  @override
  Future<JsonMap> close(String id) async {
    closes++;
    current = null;
    return {'presentCount': 4, 'rosterCount': 5, 'absentCount': 1};
  }

  @override
  Future<JsonMap> pin(String id, String pin, String key) async {
    pins++;
    return missingReceipt
        ? {'ok': true, 'replay': true}
        : {
            'ok': true,
            'attendance': {
              'id': 'a',
              'status': 'Present',
              'session_id': id,
              'classroom_id': 'class',
              'student_id': 'enrolled',
            },
          };
  }

  @override
  Future<void> checkLocation(String id, GeoReading fix) async {
    checks++;
  }

  @override
  Future<JsonMap> face(
    String id,
    GeoReading fix,
    Uint8List photo,
    String key,
  ) async {
    faces++;
    return {
      'ok': true,
      'attendance': {
        'id': 'a',
        'status': 'Present',
        'session_id': id,
        'classroom_id': 'class',
        'student_id': 'enrolled',
      },
    };
  }

  @override
  Future<void> register(
    String c,
    String student,
    List<Uint8List> photos,
    String key,
  ) async {
    enrolls++;
    registered = true;
  }
}

class FakeDevice extends Fake implements AttendanceDevice {
  int locationCalls = 0, cameraCalls = 0;
  @override
  Future<GeoReading> locate() async {
    locationCalls++;
    return GeoReading(18, 73, 5, DateTime.now());
  }

  @override
  Future<Uint8List?> photo() async {
    cameraCalls++;
    return Uint8List.fromList([255, 216, 255, 1]);
  }
}

void main() {
  late MockApi api;
  late FakeRepo repo;
  late FakeDevice device;
  setUp(() {
    api = MockApi();
    repo = FakeRepo();
    device = FakeDevice();
  });
  tearDown(() async {
    await api.client.dispose();
  });
  Future<void> settle(WidgetTester t) async {
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
  }

  Future<void> mount(WidgetTester t, bool teacher) async {
    await t.pumpWidget(
      MaterialApp(
        home: AttendanceScreen(
          api: api,
          classroomId: 'class',
          isTeacher: teacher,
          repository: repo,
          device: device,
        ),
      ),
    );
    await settle(t);
  }

  Future<void> click(WidgetTester t, String label) async {
    final target = find.text(label);
    await Scrollable.ensureVisible(t.element(target), alignment: 0.5);
    await t.pump();
    expect(
      target.hitTestable(),
      findsOneWidget,
      reason: 'Action should be reachable: $label',
    );
    await t.tap(target.hitTestable());
    await settle(t);
  }

  testWidgets(
    'teacher only shares location after consent; ending requires confirmation',
    (t) async {
      await mount(t, true);
      await click(t, 'Open check-in');
      await click(t, 'Not now');
      expect(device.locationCalls, 0);
      expect(repo.starts, 0);
      await click(t, 'Open check-in');
      await click(t, 'Share and open');
      expect(repo.starts, 1);
      expect(find.textContaining('678901'), findsNothing);
      await click(t, 'Show teacher PIN');
      expect(find.textContaining('678901'), findsOneWidget);
      await click(t, 'End session');
      await click(t, 'Not now');
      expect(repo.closes, 0);
      await click(t, 'End session');
      await t.tap(find.widgetWithText(FilledButton, 'End session'));
      await settle(t);
      expect(repo.closes, 1);
      expect(find.text('Session report'), findsOneWidget);
    },
  );
  testWidgets('PIN replay without a register mark is never shown as Present', (
    t,
  ) async {
    repo.current = const AttendanceSession(
      id: 'session',
      title: 'Lab',
      pinEnabled: true,
    );
    repo.missingReceipt = true;
    await mount(t, false);
    await t.enterText(find.byType(TextField), '123456');
    await click(t, 'Verify PIN');
    expect(repo.pins, 1);
    expect(find.textContaining('No confirmed attendance mark'), findsOneWidget);
    expect(find.text('Register: Present'), findsNothing);
    expect(device.cameraCalls, 0);
    expect(device.locationCalls, 0);
  });
  testWidgets(
    'student camera remains off until both location and camera are consented',
    (t) async {
      repo.current = const AttendanceSession(
        id: 'session',
        title: 'Lab',
        geo: true,
        pinEnabled: true,
      );
      await mount(t, false);
      await click(t, 'Check location');
      await click(t, 'Not now');
      expect(device.locationCalls, 0);
      await click(t, 'Check location');
      await click(t, 'Share location');
      expect(repo.checks, 1);
      expect(device.cameraCalls, 0);
      await click(t, 'Verify Face ID');
      await click(t, 'Not now');
      expect(device.cameraCalls, 0);
      await click(t, 'Verify Face ID');
      await click(t, 'Open camera');
      expect(repo.faces, 1);
      expect(find.text('Register: Present'), findsOneWidget);
    },
  );
  testWidgets('declined enrollment and discarded samples are never uploaded', (
    t,
  ) async {
    repo.registered = false;
    await mount(t, false);
    await click(t, 'Set up Face ID');
    await click(t, 'Not now');
    expect(device.cameraCalls, 0);
    await click(t, 'Set up Face ID');
    await click(t, 'Continue');
    await click(t, 'Capture next sample');
    expect(device.cameraCalls, 1);
    expect(repo.enrolls, 0);
    await click(t, 'Discard samples');
    expect(repo.enrolls, 0);
    expect(find.text('Set up Face ID'), findsOneWidget);
  });

  testWidgets(
    'all five enrollment samples still require a final send confirmation',
    (t) async {
      repo.registered = false;
      await mount(t, false);
      await click(t, 'Set up Face ID');
      await click(t, 'Continue');
      for (var i = 0; i < 5; i++) {
        await click(t, 'Capture next sample');
      }
      expect(device.cameraCalls, 5);
      expect(repo.enrolls, 0);
      await click(t, 'Submit registration');
      await click(t, 'Not now');
      expect(repo.enrolls, 0);
      await click(t, 'Submit registration');
      await click(t, 'Register');
      expect(repo.enrolls, 1);
      expect(find.text('Registered for this classroom.'), findsOneWidget);
    },
  );
}
