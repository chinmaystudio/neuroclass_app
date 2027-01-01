import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// Never include account data, session tokens or arbitrary URLs in invitations.
Uri? classroomInviteUri(String code) {
  final value = code.trim().toUpperCase();
  if (!RegExp(r'^[A-Z0-9]{6}$').hasMatch(value)) return null;
  return Uri.https(
    'neuroclass.pages.dev',
    '/student/invite',
  ).replace(fragment: 'join=$value');
}

Future<void> copyClassroomText(
  BuildContext context,
  String text,
  String label,
) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$label copied.')));
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not copy $label.')));
    }
  }
}

class ClassroomInviteActions extends StatelessWidget {
  const ClassroomInviteActions({super.key, required this.code});
  final String code;
  static const _share = MethodChannel('neuroclass/classroom_share');

  Future<void> _showShare(BuildContext context, Uri uri) async {
    try {
      final opened = await _share.invokeMethod<bool>('share', uri.toString());
      if (opened == true) return;
    } catch (_) {
      // Platforms without the native share bridge get a selectable link.
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (dialog) => AlertDialog(
        title: const Text('Share classroom invitation'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Students must sign in and confirm joining the classroom.',
            ),
            const SizedBox(height: 12),
            SelectableText(uri.toString()),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () =>
                copyClassroomText(dialog, uri.toString(), 'Invite link'),
            child: const Text('Copy link'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final uri = classroomInviteUri(code);
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton.icon(
          onPressed: code.isEmpty
              ? null
              : () => copyClassroomText(context, code, 'Class code'),
          icon: const Icon(Icons.copy_outlined, size: 17),
          label: const Text('Copy code'),
        ),
        TextButton.icon(
          onPressed: uri == null ? null : () => _showShare(context, uri),
          icon: const Icon(Icons.share_outlined, size: 17),
          label: const Text('Share'),
        ),
      ],
    );
  }
}
