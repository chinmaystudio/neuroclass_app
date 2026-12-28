import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/neuro_api.dart';
import '../../theme/neuro_icons.dart';
import '../../theme/neuro_theme.dart';
import '../assessments/assessment_screen.dart';
import '../attendance/attendance_screen.dart';
import '../learning/assignments_screen.dart';
import '../learning/materials_screen.dart';
import '../learning/tutor_screen.dart';
import '../learning/learning_api.dart';
import 'home_source.dart';
import 'roster_screen.dart';
import 'privacy_settings.dart';
import 'home_widgets.dart';

/// Only hard-coded official web destinations; never put sessions or tokens in links.
Future<void> openNeuroWeb(BuildContext c, String path) async {
  const allowed = {
    '/help',
    '/contact',
    '/privacy',
    '/terms',
    '/teacher/integrations',
    '/student/integrations',
    '/teacher/reports',
    '/student/history',
  };
  if (!allowed.contains(path)) return;
  final uri = Uri.https('neuroclass.pages.dev', path);
  try {
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw StateError('no browser');
    }
  } catch (_) {
    if (c.mounted) {
      ScaffoldMessenger.of(c).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not open the NeuroClass website on this device.',
          ),
        ),
      );
    }
  }
}

class ClassroomScreen extends StatelessWidget {
  const ClassroomScreen({
    super.key,
    required this.api,
    required this.room,
    required this.isTeacher,
    required this.source,
  });
  final NeuroApi api;
  final NeuroClassroom room;
  final bool isTeacher;
  final HomeSource source;
  @override
  Widget build(BuildContext c) {
    final t = Theme.of(c).textTheme, p = NeuroPalette.of(c);
    final destinations =
        <
          ({
            String title,
            String subtitle,
            NeuroGlyph icon,
            Widget Function() page,
          })
        >[
          if (isTeacher)
            (
              title: 'Students',
              subtitle: 'View the class roster and roll numbers.',
              icon: NeuroGlyph.users,
              page: () => RosterScreen(api: api, room: room),
            ),
          (
            title: 'Tests',
            subtitle: isTeacher
                ? 'Create, publish and review classroom assessments.'
                : 'Open your tests and view released results.',
            icon: NeuroGlyph.quiz,
            page: () => AssessmentScreen(
              api: api,
              classroomId: room.id,
              isTeacher: isTeacher,
              classroomName: room.name,
            ),
          ),
          (
            title: 'Assignments',
            subtitle: isTeacher
                ? 'Set work, review submissions and return feedback.'
                : 'Find assigned work, drafts and feedback.',
            icon: NeuroGlyph.assignment,
            page: () => AssignmentsScreen(
              api: api,
              classroomId: room.id,
              isTeacher: isTeacher,
              classroomName: room.name,
            ),
          ),
          (
            title: 'Materials',
            subtitle: 'Open the learning materials shared with this class.',
            icon: NeuroGlyph.materials,
            page: () => MaterialsScreen(
              api: api,
              classroomId: room.id,
              isTeacher: isTeacher,
              classroomName: room.name,
            ),
          ),
          (
            title: 'Attendance',
            subtitle: isTeacher
                ? 'Manage classroom attendance and review records.'
                : 'View or join an available attendance session.',
            icon: NeuroGlyph.attendance,
            page: () => AttendanceScreen(
              api: api,
              classroomId: room.id,
              isTeacher: isTeacher,
              classroomName: room.name,
            ),
          ),
          if (!isTeacher)
            (
              title: 'Class tutor',
              subtitle: 'Ask questions using your class materials.',
              icon: NeuroGlyph.book,
              page: () => TutorScreen(service: LearningApi(api, room.id)),
            ),
        ];
    return Scaffold(
      appBar: AppBar(title: const Text('Classroom')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 850),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    HomeBanner(
                      title: room.name,
                      kicker: isTeacher
                          ? 'TEACHER CLASSROOM'
                          : 'STUDENT CLASSROOM',
                      caption: room.subject.isNotEmpty
                          ? room.subject
                          : 'Classroom workspace',
                    ),
                    if (room.code.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Class code: ${room.code}',
                              style: t.titleSmall,
                            ),
                            TextButton.icon(
                              icon: const Icon(Icons.copy_outlined, size: 17),
                              label: const Text('Copy code'),
                              onPressed: () async {
                                try {
                                  await Clipboard.setData(
                                    ClipboardData(text: room.code),
                                  );
                                  if (c.mounted) {
                                    ScaffoldMessenger.of(c).showSnackBar(
                                      const SnackBar(
                                        content: Text('Class code copied.'),
                                      ),
                                    );
                                  }
                                } catch (_) {
                                  if (c.mounted) {
                                    ScaffoldMessenger.of(c).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Could not copy the class code.',
                                        ),
                                      ),
                                    );
                                  }
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 12),
                    const HomeHeading('Classwork'),
                    const SizedBox(height: 10),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (var i = 0; i < destinations.length; i++) ...[
                            if (i > 0) const Divider(),
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 7,
                              ),
                              leading: NeuroIcon(
                                destinations[i].icon,
                                color: p.brandInk,
                              ),
                              title: Text(
                                destinations[i].title,
                                style: t.titleMedium,
                              ),
                              subtitle: Text(
                                destinations[i].subtitle,
                                style: t.bodySmall,
                              ),
                              trailing: NeuroIcon(
                                NeuroGlyph.chevron,
                                color: p.muted,
                                size: 18,
                              ),
                              onTap: () => Navigator.of(c).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => destinations[i].page(),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    const HomeHeading('More tools'),
                    const SizedBox(height: 8),
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.open_in_new, size: 20),
                        title: const Text('Connected AI tools'),
                        subtitle: const Text(
                          'Opens the NeuroClass website; sign in there separately.',
                        ),
                        onTap: () => openNeuroWeb(
                          c,
                          isTeacher
                              ? '/teacher/integrations'
                              : '/student/integrations',
                        ),
                      ),
                    ),
                    if (isTeacher) ...[
                      const SizedBox(height: 12),
                      ClassroomDeleteAction(room: room, source: source),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
