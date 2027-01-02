import 'package:material_ui/material_ui.dart';

import '../../core/auth_controller.dart';
import '../../core/neuro_api.dart';
import '../../theme/neuro_icons.dart';
import '../../theme/neuro_theme.dart';
import 'classroom_screen.dart';
import '../assessments/assessment_screen.dart';
import 'home_forms.dart';
import 'privacy_settings.dart';
import 'progress_summary.dart';
import 'home_source.dart';
import 'home_widgets.dart';
import 'ai_connector_screen.dart';
import 'release_notes.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.api, required this.auth});
  final NeuroApi api;
  final AuthController auth;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: auth,
    builder: (c, _) {
      final u = auth.user, role = auth.role;
      if (u == null ||
          auth.phase != AuthPhase.signedIn ||
          (role != 'teacher' && role != 'student')) {
        return const Scaffold(
          body: Center(child: HomeLoading(label: 'Checking your account')),
        );
      }
      final name =
          (u.userMetadata?['full_name'] ?? u.userMetadata?['name'] ?? '')
              .toString()
              .trim();
      return _Workspace(
        key: ValueKey('${u.id}:$role'),
        api: api,
        auth: auth,
        uid: u.id,
        teacher: role == 'teacher',
        name: name,
        email: u.email ?? '',
      );
    },
  );
}

class _Workspace extends StatefulWidget {
  const _Workspace({
    super.key,
    required this.api,
    required this.auth,
    required this.uid,
    required this.teacher,
    required this.name,
    required this.email,
  });
  final NeuroApi api;
  final AuthController auth;
  final String uid, name, email;
  final bool teacher;
  @override
  State<_Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<_Workspace> {
  final nav = GlobalKey<NavigatorState>();
  late final workspaceApi = widget.api.forUser(widget.uid);
  late final HomeSource source = SupabaseHomeSource(
    workspaceApi,
    widget.uid,
    widget.teacher,
  );
  @override
  Widget build(BuildContext context) => NavigatorPopHandler<Object?>(
    onPopWithResult: (r) => nav.currentState?.pop(r),
    child: Navigator(
      key: nav,
      onGenerateRoute: (settings) => MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => NeuroHomeDashboard(
          source: source,
          isTeacher: widget.teacher,
          displayName: widget.name,
          email: widget.email,
          onSignOut: widget.auth.signOut,
          openResult: (c, x) => Navigator.of(c).push<void>(
            MaterialPageRoute(
              builder: (_) => assessmentResultScreen(
                api: workspaceApi,
                testId: x.id,
                isTeacher: widget.teacher,
                ownAttemptId: x.lastAttemptId,
                testTitle: x.title,
              ),
            ),
          ),
          openTestsForClass: (c, r) => Navigator.of(c).push<void>(
            MaterialPageRoute(
              builder: (_) => AssessmentScreen(
                api: workspaceApi,
                classroomId: r.id,
                isTeacher: widget.teacher,
                classroomName: r.name,
              ),
            ),
          ),
          openClassroom: (c, r) => Navigator.of(c).push<void>(
            MaterialPageRoute(
              builder: (_) => ClassroomScreen(
                api: workspaceApi,
                room: r,
                isTeacher: widget.teacher,
                source: source,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

typedef OpenClassroom = Future<void> Function(BuildContext, NeuroClassroom);

class NeuroHomeDashboard extends StatefulWidget {
  const NeuroHomeDashboard({
    super.key,
    required this.source,
    required this.isTeacher,
    required this.displayName,
    required this.email,
    required this.onSignOut,
    required this.openClassroom,
    this.openTestsForClass,
    this.openResult,
  });
  final HomeSource source;
  final bool isTeacher;
  final String displayName, email;
  final Future<void> Function() onSignOut;
  final OpenClassroom openClassroom;
  final OpenClassroom? openTestsForClass;
  final Future<void> Function(BuildContext, HomeExam)? openResult;
  @override
  State<NeuroHomeDashboard> createState() => _HomeDashboardState();
}

class _HomeDashboardState extends State<NeuroHomeDashboard> {
  int tab = 0;
  String filter = '';
  final search = TextEditingController();
  late Future<List<NeuroClassroom>> classes = widget.source.classrooms();
  final examCache = <String, Future<List<HomeExam>>>{};
  Future<HomeProfile>? profile;
  String? selectedClassId, preferredName;
  bool exiting = false;
  bool get teacher => widget.isTeacher;
  String get displayName => (preferredName ?? widget.displayName).trim();
  String get firstName =>
      displayName.isEmpty ? '' : displayName.split(RegExp(r'\s+')).first;
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void selectTab(int v) {
    setState(() {
      tab = v;
      if (v == 3) profile ??= widget.source.profile();
    });
  }

  void reloadClasses() {
    setState(() {
      classes = widget.source.classrooms();
      examCache.clear();
    });
  }

  Future<void> refresh() async {
    if (tab == 3) {
      setState(() {
        profile = widget.source.profile();
      });
      try {
        await profile;
      } catch (_) {}
      return;
    }
    reloadClasses();
    try {
      await classes;
    } catch (_) {}
  }

  Future<List<HomeExam>> exams([NeuroClassroom? room]) => examCache.putIfAbsent(
    room?.id ?? 'me',
    () => widget.source.tests(classroom: room),
  );
  void retryExams([NeuroClassroom? room]) => setState(() {
    examCache.remove(room?.id ?? 'me');
  });
  Future<void> changeClass() async {
    final msg = await showClassForm(
      context,
      widget.source,
      teacher,
      displayName,
    );
    if (!mounted || msg == null) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    setState(() {
      tab = 1;
      filter = '';
      search.clear();
      classes = widget.source.classrooms();
      examCache.clear();
    });
  }

  Future<void> open(NeuroClassroom room) async {
    await widget.openClassroom(context, room);
    if (mounted) reloadClasses();
  }

  Future<void> signOut() async {
    final yes = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (d) => AlertDialog(
        title: const Text('Sign out of this device?'),
        content: const Text(
          'Make sure your work has been submitted before signing out.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted || exiting) return;
    setState(() => exiting = true);
    try {
      await widget.onSignOut();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Sign-out was not confirmed. Please retry.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => exiting = false);
    }
  }

  Widget classButton() => FilledButton.icon(
    onPressed: changeClass,
    icon: const Icon(Icons.add, size: 18),
    label: Text(teacher ? 'Create classroom' : 'Join a class'),
  );
  @override
  Widget build(BuildContext c) => LayoutBuilder(
    builder: (context, layout) => _workspaceLayout(context, layout.maxWidth),
  );

  Widget _workspaceLayout(BuildContext c, double availableWidth) {
    final p = NeuroPalette.of(c);
    final labels = [
      'Home',
      teacher ? 'Classrooms' : 'Classes',
      teacher ? 'Reports' : 'Progress',
      'Profile',
    ];
    const glyphs = [
      NeuroGlyph.home,
      NeuroGlyph.book,
      NeuroGlyph.chart,
      NeuroGlyph.user,
    ];
    final wide = availableWidth >= 840;
    return Scaffold(
      appBar: AppBar(
        title: const HomeBrand(),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: p.lineSoft),
        ),
        actions: [
          if (wide)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Center(
                child: Text(
                  teacher ? 'Teacher workspace' : 'Student workspace',
                  style: Theme.of(c).textTheme.bodySmall,
                ),
              ),
            ),
          TextButton(
            onPressed: () => showMobileReleaseNotes(c),
            child: const Text("What's new"),
          ),
          IconButton(
            tooltip: 'Open profile',
            onPressed: () => selectTab(3),
            icon: CircleAvatar(
              radius: 16,
              backgroundColor: p.brandSoft,
              child: NeuroIcon(NeuroGlyph.user, color: p.brandInk, size: 18),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              height: 72,
              selectedIndex: tab,
              onDestinationSelected: selectTab,
              destinations: [
                for (var i = 0; i < 4; i++)
                  NavigationDestination(
                    icon: NeuroIcon(glyphs[i], color: p.muted),
                    selectedIcon: NeuroIcon(glyphs[i], color: p.brandInk),
                    label: labels[i],
                  ),
              ],
            ),
      body: SafeArea(
        top: false,
        child: Row(
          children: [
            if (wide) ...[
              NavigationRail(
                selectedIndex: tab,
                onDestinationSelected: selectTab,
                labelType: NavigationRailLabelType.all,
                destinations: [
                  for (var i = 0; i < 4; i++)
                    NavigationRailDestination(
                      icon: NeuroIcon(glyphs[i], color: p.muted),
                      selectedIcon: NeuroIcon(glyphs[i], color: p.brandInk),
                      label: Text(labels[i]),
                    ),
                ],
              ),
              VerticalDivider(width: 1, color: p.lineSoft),
            ],
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1060),
                  child: RefreshIndicator(
                    onRefresh: refresh,
                    child: tab == 3
                        ? profileView()
                        : FutureBuilder<List<NeuroClassroom>>(
                            future: classes,
                            builder: (ctx, snap) => LayoutBuilder(
                              builder: (ctx, box) =>
                                  page(ctx, snap, box.maxWidth),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget box(Widget child) => SliverToBoxAdapter(child: child);
  Widget gap([double n = 16]) => box(SizedBox(height: n));
  Widget page(
    BuildContext c,
    AsyncSnapshot<List<NeuroClassroom>> snap,
    double width,
  ) {
    final t = Theme.of(c).textTheme;
    final rooms = snap.data ?? const <NeuroClassroom>[];
    final padding = width >= 700 ? 24.0 : 16.0;
    final visible = rooms
        .where(
          (r) =>
              filter.isEmpty ||
              ('${r.name} ${r.subject} ${r.code}').toLowerCase().contains(
                filter.toLowerCase(),
              ),
        )
        .toList();
    final slivers = <Widget>[];
    final prominentAction =
        tab == 0 &&
        snap.hasData &&
        !snap.hasError &&
        rooms.isEmpty &&
        width < 400 &&
        MediaQuery.textScalerOf(c).scale(16) >= 20;
    if (tab == 0) {
      slivers.addAll([
        if (prominentAction) ...[
          box(Align(alignment: Alignment.centerLeft, child: classButton())),
          gap(12),
        ],
        box(
          HomeBanner(
            kicker: teacher ? 'TEACHER WORKSPACE' : 'STUDENT WORKSPACE',
            title: firstName.isEmpty
                ? 'Welcome back'
                : 'Welcome back, $firstName',
            caption: teacher
                ? 'Your classrooms, assessments and teaching materials in one place.'
                : 'Your classes, learning materials and upcoming work in one place.',
          ),
        ),
        gap(24),
        box(
          HomeHeading(
            teacher ? 'Your classrooms' : 'Your classes',
            description: teacher
                ? 'Open a class to manage its work and roster.'
                : 'Open a class to see tests, assignments and materials.',
            action: rooms.isNotEmpty
                ? TextButton(
                    onPressed: () => selectTab(1),
                    child: const Text('View all'),
                  )
                : null,
          ),
        ),
        gap(10),
      ]);
    } else if (tab == 1) {
      slivers.addAll([
        box(Text(teacher ? 'Classrooms' : 'Classes', style: t.headlineMedium)),
        gap(3),
        box(
          Text(
            teacher
                ? 'Your classes, their students and their work.'
                : 'Classes you have joined with a teacher’s code.',
            style: t.bodySmall,
          ),
        ),
        gap(),
        box(Align(alignment: Alignment.centerLeft, child: classButton())),
        gap(),
        if (rooms.isNotEmpty)
          box(
            TextField(
              controller: search,
              onChanged: (v) => setState(() => filter = v.trim()),
              decoration: InputDecoration(
                labelText: 'Search classes',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: filter.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          search.clear();
                          setState(() => filter = '');
                        },
                      ),
              ),
            ),
          ),
        gap(10),
      ]);
    } else {
      slivers.addAll([
        box(
          Text(
            teacher ? 'Classroom reports' : 'My progress',
            style: t.headlineMedium,
          ),
        ),
        gap(4),
        box(
          Text(
            teacher
                ? 'Select a classroom to review test activity.'
                : 'Your latest attempt and released scores, grouped by test.',
            style: t.bodySmall,
          ),
        ),
        gap(),
      ]);
    }
    if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
      slivers.add(box(const HomeLoading()));
    } else if (snap.hasError) {
      slivers.add(box(HomeProblem(snap.error, reloadClasses)));
    } else if (tab == 2) {
      slivers.addAll(progress(rooms));
    } else if (rooms.isEmpty) {
      slivers.add(
        box(
          HomeEmpty(
            title: teacher
                ? 'No classrooms yet'
                : 'You haven’t joined a class yet',
            description: teacher
                ? 'Create a classroom, then share its code with your students.'
                : 'Ask your teacher for a class code to join your first classroom.',
            action: tab == 0 && !prominentAction ? classButton() : null,
          ),
        ),
      );
    } else if (tab == 1 && visible.isEmpty) {
      slivers.add(
        box(
          HomeEmpty(
            title: 'No matching classes',
            description: 'Try a different name, subject or class code.',
            action: TextButton(
              onPressed: () {
                search.clear();
                setState(() => filter = '');
              },
              child: const Text('Clear search'),
            ),
          ),
        ),
      );
    } else {
      final items = tab == 0 ? rooms.take(3).toList() : visible;
      final columns = width >= 720 ? 2 : 1;
      slivers.add(
        SliverList.builder(
          itemCount: (items.length + columns - 1) ~/ columns,
          itemBuilder: (ctx, n) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var j = 0; j < columns; j++) ...[
                  if (j > 0) const SizedBox(width: 12),
                  Expanded(
                    child: n * columns + j < items.length
                        ? ClassTile(
                            items[n * columns + j],
                            key: ValueKey(items[n * columns + j].id),
                            onTap: () => open(items[n * columns + j]),
                            isTeacher: teacher,
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }
    if (tab == 0 && !teacher && rooms.isNotEmpty) {
      slivers.addAll([
        gap(8),
        box(
          const HomeHeading(
            'Open tests',
            description: 'Published tests currently open in your classes.',
          ),
        ),
        gap(8),
        box(
          FutureBuilder<List<HomeExam>>(
            future: exams(),
            builder: (ctx, s) {
              if (s.hasError) return HomeProblem(s.error, () => retryExams());
              if (!s.hasData) return const HomeLoading(label: 'Loading tests');
              final openTests = s.data!
                  .where(
                    (x) =>
                        x.availability == 'active' &&
                        x.canStart != false &&
                        ![
                          'results_published',
                          'submitted',
                          'evaluated',
                        ].contains(x.status),
                  )
                  .take(4)
                  .toList();
              return openTests.isEmpty
                  ? const HomeEmpty(
                      title: 'No open tests',
                      description: 'Newly opened tests from your classrooms appear here.',
                      icon: NeuroGlyph.quiz,
                    )
                  : Card(
                      child: Column(
                        children: [
                          for (final test in openTests) examRow(test, rooms),
                        ],
                      ),
                    );
            },
          ),
        ),
      ]);
    }
    return CustomScrollView(
      key: PageStorageKey('home-tab-$tab'),
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(padding, 20, padding, 24),
          sliver: SliverMainAxisGroup(slivers: slivers),
        ),
      ],
    );
  }

  List<Widget> progress(List<NeuroClassroom> rooms) {
    if (rooms.isEmpty) {
      return [
        box(
          HomeEmpty(
            title: teacher
                ? 'No classroom reports yet'
                : 'No class progress yet',
            description: teacher
                ? 'Create a classroom to begin tracking test activity.'
                : 'Your progress appears after you join a class and take a test.',
            icon: NeuroGlyph.chart,
          ),
        ),
      ];
    }
    NeuroClassroom? current;
    if (teacher) {
      current = rooms.firstWhere(
        (r) => r.id == selectedClassId,
        orElse: () => rooms.first,
      );
    }
    return [
      if (teacher) ...[
        box(
          DropdownButtonFormField<String>(
            initialValue: current!.id,
            key: ValueKey(current.id),
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Classroom'),
            items: [
              for (final r in rooms)
                DropdownMenuItem(
                  value: r.id,
                  child: Text(r.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (id) => setState(() => selectedClassId = id),
          ),
        ),
        gap(),
      ],
      box(
        FutureBuilder<List<HomeExam>>(
          future: exams(current),
          builder: (ctx, s) {
            if (s.hasError) {
              return HomeProblem(s.error, () => retryExams(current));
            }
            if (!s.hasData) {
              return const HomeLoading(label: 'Loading test activity');
            }
            if (s.data!.isEmpty) {
              return HomeEmpty(
                title: teacher
                    ? 'No tests in this classroom'
                    : 'No tests to show',
                description: teacher ? 'Create a test inside the classroom.' : 'Your teacher’s published tests and available results appear here.',
                icon: NeuroGlyph.chart,
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                HomeProgressSummary(items: s.data!, teacher: teacher),
                const SizedBox(height: 16),
                _ExamList(
                  items: s.data!,
                  teacher: teacher,
                  onOpen: (x) {
                    if (widget.openResult != null &&
                        (teacher || x.lastAttemptId != null)) {
                      viewResult(x);
                    } else {
                      openExamClass(x, rooms);
                    }
                  },
                ),
              ],
            );
          },
        ),
      ),
    ];
  }

  Future<void> viewResult(HomeExam x) async {
    await widget.openResult?.call(context, x);
    if (mounted) setState(() => examCache.clear());
  }

  void openExamClass(HomeExam x, List<NeuroClassroom> rooms) async {
    for (final room in rooms) {
      if (room.id == x.classId) {
        await (widget.openTestsForClass ?? widget.openClassroom)(context, room);
        if (mounted) setState(() => examCache.clear());
        return;
      }
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This classroom is not in your current enrollment list. Refresh or check with your teacher.',
          ),
        ),
      );
    }
  }

  Widget examRow(HomeExam x, List<NeuroClassroom> rooms) => ListTile(
    leading: const NeuroIcon(NeuroGlyph.quiz),
    title: Text(x.title),
    subtitle: Text(x.className),
    trailing: const NeuroIcon(NeuroGlyph.chevron, size: 16),
    onTap: () => openExamClass(x, rooms),
  );
  Widget profileView() {
    final t = Theme.of(context).textTheme;
    return ListView(
      key: const PageStorageKey('home-profile'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(18),
      children: [
        Text('Profile and settings', style: t.headlineMedium),
        const SizedBox(height: 4),
        Text(
          teacher ? 'Teacher account' : 'Student account',
          style: t.bodySmall,
        ),
        const SizedBox(height: 18),
        FutureBuilder<HomeProfile>(
          future: profile,
          builder: (c, s) {
            if (s.hasError) {
              return HomeProblem(
                s.error,
                () => setState(() {
                  profile = widget.source.profile();
                }),
              );
            }
            if (!s.hasData) return const HomeLoading(label: 'Loading profile');
            final record = s.data!;
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      record.name.isNotEmpty ? record.name : 'Account profile',
                      style: t.titleLarge,
                    ),
                    if (record.email.isNotEmpty) SelectableText(record.email),
                    if (record.phone.isNotEmpty)
                      Text(record.phone, style: t.bodySmall),
                    const SizedBox(height: 8),
                    if (!teacher)
                      Text(
                        'Classroom emails: ${record.mail ? 'On' : 'Off'}',
                        style: t.bodySmall,
                      ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('Edit profile'),
                      onPressed: () async {
                        final changed = await showProfileForm(
                          c,
                          widget.source,
                          record,
                          allowMail: !teacher,
                        );
                        if (changed == true && mounted) {
                          final next = widget.source.profile();
                          setState(() {
                            profile = next;
                          });
                          try {
                            final fresh = await next;
                            if (mounted) {
                              setState(() => preferredName = fresh.name);
                            }
                          } catch (_) {}
                        }
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        if (!teacher) ...[
          const SizedBox(height: 16),
          StudentBiometricSettings(
            source: widget.source,
            chooseClass: () => selectTab(1),
          ),
        ] else ...[
          const SizedBox(height: 16),
          const Card(
            child: ListTile(
              title: Text('Assessment settings'),
              subtitle: Text(
                'Timing, result release and proctoring are configured separately for each test in its classroom.',
              ),
            ),
          ),
        ],
        const SizedBox(height: 20),
        const HomeHeading('Appearance'),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: ValueListenableBuilder<ThemeMode>(
              valueListenable: neuroAppearance,
              builder: (c, mode, _) => DropdownButtonFormField<ThemeMode>(
                key: ValueKey('appearance-${mode.name}'),
                initialValue: mode,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Theme on this device',
                ),
                items: const [
                  DropdownMenuItem(
                    value: ThemeMode.system,
                    child: Text('Use device setting'),
                  ),
                  DropdownMenuItem(
                    value: ThemeMode.light,
                    child: Text('Light'),
                  ),
                  DropdownMenuItem(value: ThemeMode.dark, child: Text('Dark')),
                ],
                onChanged: (v) async {
                  if (v == null) return;
                  final ok = await neuroAppearance.choose(v);
                  if (!ok && c.mounted) {
                    ScaffoldMessenger.of(c).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Theme applied for now, but saving it on this device was not confirmed.',
                        ),
                      ),
                    );
                  }
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        const HomeHeading('Integrations'),
        const SizedBox(height: 8),
        Card(
          child: ListTile(
            title: const Text('Connected AI tools'),
            subtitle: const Text(
              'Connect Claude or ChatGPT with account consent',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => AiConnectorScreen(teacher: teacher),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        const HomeHeading('Help and privacy'),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              ListTile(
                title: const Text('Open-source notices'),
                subtitle: const Text('App packages and the Inter typeface'),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'NeuroClass',
                ),
              ),
              for (final link in const [
                ('Help and guides', '/help'),
                ('Privacy policy', '/privacy'),
                ('Terms of service', '/terms'),
                ('Contact NeuroClass', '/contact'),
              ])
                ListTile(
                  title: Text(link.$1),
                  subtitle: const Text('Open on the NeuroClass website'),
                  trailing: const Icon(Icons.open_in_new, size: 18),
                  onTap: () => openNeuroWeb(context, link.$2),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: exiting ? null : signOut,
            icon: const Icon(Icons.logout, size: 18),
            label: Text(exiting ? 'Signing out…' : 'Sign out'),
          ),
        ),
      ],
    );
  }
}

class _ExamList extends StatefulWidget {
  const _ExamList({
    required this.items,
    required this.teacher,
    required this.onOpen,
  });
  final List<HomeExam> items;
  final bool teacher;
  final ValueChanged<HomeExam> onOpen;
  @override
  State<_ExamList> createState() => _ExamListState();
}

class _ExamListState extends State<_ExamList> {
  int limit = 20;
  String label(String raw) {
    const known = {
      'not_started': 'Not started',
      'missed': 'Missed',
      'in_progress': 'In progress',
      'submitted': 'Submitted',
      'evaluated': 'Evaluated',
      'results_published': 'Result released',
      'draft': 'Draft',
      'closed': 'Closed',
      'published': 'Published',
      'archived': 'Archived',
    };
    return known[raw] ?? 'Status unavailable';
  }

  String numText(num n) =>
      n == n.roundToDouble() ? n.toInt().toString() : n.toString();
  @override
  Widget build(BuildContext c) => Card(
    child: Column(
      children: [
        for (final x in widget.items.take(limit))
          ListTile(
            leading: const NeuroIcon(NeuroGlyph.quiz),
            title: Text(x.title),
            subtitle: Text(
              [
                if (x.className.isNotEmpty) x.className,
                label(x.status),
                if (widget.teacher && x.pendingReview != null)
                  '${x.pendingReview} pending review',
                if (!widget.teacher && x.score != null)
                  'Released score: ${numText(x.score!)}${x.maximum == null ? '' : ' / ${numText(x.maximum!)}'}',
              ].join(' · '),
            ),
            trailing: const NeuroIcon(NeuroGlyph.chevron, size: 16),
            onTap: () => widget.onOpen(x),
          ),
        if (widget.items.length > limit)
          TextButton(
            onPressed: () => setState(() => limit += 20),
            child: const Text('Show more tests'),
          ),
      ],
    ),
  );
}
