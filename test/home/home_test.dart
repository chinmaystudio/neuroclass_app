import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuroclassmobile/features/home/home_source.dart';
import 'package:neuroclassmobile/features/home/home_screen.dart';
import 'package:neuroclassmobile/features/home/home_widgets.dart';
import 'package:neuroclassmobile/theme/neuro_theme.dart';

class FakeHome implements HomeSource {
  List<NeuroClassroom> rooms = [];
  List<HomeExam> exams = [];
  HomeProfile account = const HomeProfile(
    name: 'Demo Learner',
    email: 'learner@example.invalid',
    phone: '',
    mail: true,
  );
  bool failList = false;
  String? created, enteredCode, enteredName, testClass;
  int listCalls = 0, clears = 0, deletes = 0;
  bool registered = true;
  @override
  Future<bool> faceRegistered() async => registered;
  @override
  Future<int> clearOwnFaceData() async {
    clears++;
    registered = false;
    return 1;
  }

  @override
  Future<void> deleteClassroom(NeuroClassroom room) async {
    deletes++;
    rooms.removeWhere((r) => r.id == room.id);
  }

  @override
  Future<List<NeuroClassroom>> classrooms() async {
    listCalls++;
    if (failList) throw const HomeFailure('Test connection unavailable.');
    return [...rooms];
  }

  @override
  Future<NeuroClassroom> create(String name) async {
    created = name;
    final r = NeuroClassroom(id: 'c2', name: name, code: 'NEW678');
    rooms = [r, ...rooms];
    return r;
  }

  @override
  Future<String> join({
    required String code,
    required String name,
    String? roll,
  }) async {
    enteredCode = code;
    enteredName = name;
    rooms = [
      const NeuroClassroom(id: 'c2', name: 'Joined class', code: 'ABC123'),
    ];
    return 'Joined class';
  }

  @override
  Future<HomeProfile> profile() async => account;
  @override
  Future<void> saveProfile({
    required String name,
    required String phone,
    required bool mail,
  }) async {
    account = HomeProfile(
      name: name,
      email: account.email,
      phone: phone,
      mail: mail,
    );
  }

  @override
  Future<List<HomeExam>> tests({NeuroClassroom? classroom}) async {
    testClass = classroom?.id;
    return [...exams];
  }
}

const sample = NeuroClassroom(
  id: 'c1',
  name: 'Data structures',
  subject: 'Computing',
  code: 'ABC123',
);
Future<void> mount(
  WidgetTester t,
  FakeHome source, {
  bool teacher = false,
  Size size = const Size(390, 844),
  double scale = 1,
  Future<void> Function(BuildContext, NeuroClassroom)? open,
}) async {
  await t.binding.setSurfaceSize(size);
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(
    MaterialApp(
      theme: neuroTheme(Brightness.light),
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: NeuroHomeDashboard(
        source: source,
        isTeacher: teacher,
        displayName: teacher ? 'Demo Teacher' : 'Demo Learner',
        email: 'test@example.invalid',
        onSignOut: () async {},
        openClassroom: open ?? (c, r) async {},
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> phoneTab(WidgetTester t, String label) async {
  await t.tap(
    find
        .descendant(of: find.byType(NavigationBar), matching: find.text(label))
        .first,
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets("home screen opens the installed release note", (t) async {
    await mount(t, FakeHome(), teacher: true, size: const Size(360, 800));
    expect(find.text("What's new"), findsOneWidget);
    await t.tap(find.text("What's new"));
    await t.pumpAndSettle();
    expect(find.text("What's new in NeuroClass 2.0.4"), findsOneWidget);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(t.takeException(), isNull);
  });
  test('style tokens and released-only grade projection', () {
    expect(
      neuroTheme(Brightness.light).scaffoldBackgroundColor,
      const Color(0xfff8fafd),
    );
    expect(
      neuroTheme(Brightness.dark).scaffoldBackgroundColor,
      const Color(0xff121314),
    );
    expect(
      neuroTheme(Brightness.light).colorScheme.primary,
      const Color(0xff1a73e8),
    );
    const unpublished = {
      'id': 't1',
      'title': 'Midterm',
      'myStatus': 'submitted',
      'result': {'score': 45, 'maxScore': 50},
    };
    expect(HomeExam.fromJson(unpublished, false).score, isNull);
    expect(
      HomeExam.fromJson({
        ...unpublished,
        'myStatus': 'results_published',
        'result': {'score': 0, 'maxScore': 50},
      }, false).score,
      0,
    );
  });
  testWidgets(
    'student joins via form only after entry, then sees real returned list',
    (t) async {
      final f = FakeHome();
      await mount(t, f);
      expect(find.text('You haven’t joined a class yet'), findsOneWidget);
      await t.tap(find.text('Join a class'));
      await t.pumpAndSettle();
      await t.tap(find.text('Join classroom'));
      await t.pumpAndSettle();
      expect(f.enteredCode, isNull);
      await t.enterText(
        find.widgetWithText(TextFormField, 'Class code'),
        'ABC123',
      );
      await t.tap(find.text('Join classroom'));
      await t.pumpAndSettle();
      expect(f.enteredName, 'Demo Learner');
      expect(f.enteredCode, 'ABC123');
      expect(find.text('Joined class'), findsOneWidget);
    },
  );
  testWidgets('teacher creates, searches and opens an owned classroom', (
    t,
  ) async {
    final f = FakeHome()..rooms = [sample];
    String? opened;
    await mount(
      t,
      f,
      teacher: true,
      open: (c, r) async {
        opened = r.id;
      },
    );
    await phoneTab(t, 'Classrooms');
    await t.tap(find.text('Create classroom'));
    await t.pumpAndSettle();
    await t.enterText(
      find.widgetWithText(TextFormField, 'Classroom name'),
      'Networks',
    );
    await t.tap(find.widgetWithText(FilledButton, 'Create classroom').last);
    await t.pumpAndSettle();
    expect(f.created, 'Networks');
    await t.enterText(
      find.widgetWithText(TextField, 'Search classes'),
      'network',
    );
    await t.pumpAndSettle();
    expect(find.byType(ClassTile), findsOneWidget);
    await t.tap(find.text('Networks'));
    await t.pumpAndSettle();
    expect(opened, 'c2');
  });
  testWidgets(
    'errors are not presented as empty classroom lists and can retry',
    (t) async {
      final f = FakeHome()..failList = true;
      await mount(t, f);
      expect(find.text('Test connection unavailable.'), findsOneWidget);
      expect(find.text('You haven’t joined a class yet'), findsNothing);
      f.failList = false;
      f.rooms = [sample];
      await t.tap(find.text('Retry'));
      await t.pumpAndSettle();
      expect(find.text('Data structures'), findsOneWidget);
    },
  );
  testWidgets(
    'student progress displays a confirmed zero, not a hidden score',
    (t) async {
      final f = FakeHome()
        ..rooms = [sample]
        ..exams = [
          HomeExam.fromJson({
            'id': 'e',
            'classroomId': 'c1',
            'classroomName': 'Data structures',
            'title': 'Practice',
            'myStatus': 'results_published',
            'availability': 'ended',
            'result': {'score': 0, 'maxScore': 8},
          }, false),
        ];
      await mount(t, f);
      await phoneTab(t, 'Progress');
      expect(find.textContaining('Released score: 0 / 8'), findsOneWidget);
    },
  );
  testWidgets('profile edits require save and refresh from the same record', (
    t,
  ) async {
    final f = FakeHome();
    await mount(t, f);
    await phoneTab(t, 'Profile');
    await t.tap(find.text('Edit profile'));
    await t.pumpAndSettle();
    await t.enterText(
      find.widgetWithText(TextField, 'Display name'),
      'New Name',
    );
    expect(f.account.name, 'Demo Learner');
    await t.tap(find.text('Classroom emails').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Save changes'));
    await t.pumpAndSettle();
    expect(f.account.name, 'New Name');
    expect(f.account.mail, isFalse);
    expect(find.text('Classroom emails: Off'), findsOneWidget);
  });
  testWidgets(
    'tablet uses rail and reports are requested only for selected class',
    (t) async {
      final f = FakeHome()..rooms = [sample];
      await mount(t, f, teacher: true, size: const Size(1100, 750));
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      await t.tap(
        find
            .descendant(
              of: find.byType(NavigationRail),
              matching: find.text('Reports'),
            )
            .first,
      );
      await t.pumpAndSettle();
      expect(f.testClass, 'c1');
      expect(find.text('No tests in this classroom'), findsOneWidget);
    },
  );
  testWidgets(
    'small handset and increased text scale keep primary action usable',
    (t) async {
      final f = FakeHome();
      await mount(t, f, size: const Size(320, 700), scale: 1.6);
      await t.ensureVisible(find.text('Join a class'));
      expect(find.text('Join a class'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
