import 'package:material_ui/material_ui.dart';

/// The installed-app notes are static and need no network or account access.
const mobileReleaseVersion = '2.0.5';

Future<void> showMobileReleaseNotes(BuildContext context) => showDialog<void>(
  context: context,
  builder: (c) => AlertDialog(
    title: const Text("What's new in NeuroClass $mobileReleaseVersion"),
    content: const SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Classrooms and connections',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: 4),
          Text(
            'Teachers can share a direct class invitation. Connect ChatGPT or Claude with your own approved account permissions.',
          ),
          SizedBox(height: 14),
          Text(
            'More reliable assessments',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: 4),
          Text(
            'Improved recovery of saved work and server-confirmed submission receipts. The mobile app checks browser-only exam requirements before starting.',
          ),
          SizedBox(height: 14),
          Text(
            'Teacher controls',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: 4),
          Text(
            'Fullscreen-exit settings offer warning, pause or auto-submission where supported by the classroom service. Some exams require the web browser.',
          ),
          SizedBox(height: 14),
          Text(
            'Attendance and classroom materials',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          SizedBox(height: 4),
          Text(
            'Legacy attendance enrollment requires a confirmed email. Material uploads validate size, file type and basic contents before sharing.',
          ),
          SizedBox(height: 14),
          Text('Windows desktop is not part of this update.'),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(c), child: const Text('Close')),
    ],
  ),
);
