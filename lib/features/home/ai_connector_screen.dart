import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'classroom_invite.dart';

const neuroMcpServer = 'https://neuroclass-swart.vercel.app/api/mcp/directory';

enum ConnectorAccess { read, manage, records }

String neuroConnectorPrompt(
  String provider,
  ConnectorAccess access, {
  required bool teacher,
}) {
  final mode = teacher ? access : ConnectorAccess.read;
  final client = provider == 'Claude'
      ? 'neuroclass-claude'
      : 'neuroclass-chatgpt';
  final scopes = [
    'classrooms:read',
    'assessments:read',
    if (mode != ConnectorAccess.read) 'teacher:manage',
    if (mode == ConnectorAccess.records) 'teacher:records',
  ];
  return [
    'Connect NeuroClass using the existing connector first, or your native remote MCP setup if available.',
    'Server: $neuroMcpServer (Streamable HTTP, OAuth PKCE S256, automatic registration, no secret).',
    'Only if required use public client ID $client. Request only ${scopes.join(' ')}.',
    'Let me approve access in NeuroClass. Call list_classrooms and show only names. Never ask for credentials, access my computer, terminal or GitHub, make changes or retry in a loop.',
    if (mode != ConnectorAccess.read) 'Verify create_test and create_assignment appear without calling them. If missing, ask me to reconnect and approve teacher management.',
    if (mode == ConnectorAccess.records)
      'Verify submission review and grading tools without calling them.',
    'Only report a live connection after a successful tool call. If you cannot add the connector, give the relevant setup link and server URL.',
  ].join(' ');
}

class AiConnectorScreen extends StatefulWidget {
  const AiConnectorScreen({super.key, required this.teacher});
  final bool teacher;
  @override
  State<AiConnectorScreen> createState() => _AiConnectorScreenState();
}

class _AiConnectorScreenState extends State<AiConnectorScreen> {
  String provider = 'Claude';
  ConnectorAccess access = ConnectorAccess.read;

  Future<void> open(Uri uri) async {
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw StateError('No browser');
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the website.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Connected AI tools')),
    body: SafeArea(
      top: false,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Connect NeuroClass to AI',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const Text(
            'Use the public OAuth connector. Your AI app may require one initial setup. Never paste a token into chat.',
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            children: [
              for (final p in ['Claude', 'ChatGPT'])
                ChoiceChip(
                  label: Text(p),
                  selected: provider == p,
                  onSelected: (_) => setState(() => provider = p),
                ),
            ],
          ),
          const SizedBox(height: 16),
          const Text('Access'),
          if (widget.teacher)
            DropdownButton<ConnectorAccess>(
              isExpanded: true,
              value: access,
              items: const [
                DropdownMenuItem(
                  value: ConnectorAccess.read,
                  child: Text('Read classrooms and assessments'),
                ),
                DropdownMenuItem(
                  value: ConnectorAccess.manage,
                  child: Text('Also create tests and assignments'),
                ),
                DropdownMenuItem(
                  value: ConnectorAccess.records,
                  child: Text('Also review submissions and grade'),
                ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => access = v);
              },
            )
          else
            const Text('Read-only (student account)'),
          if (access == ConnectorAccess.records && widget.teacher)
            const Text(
              'Approving grading access shares student work and grades with your AI provider.',
            ),
          const SizedBox(height: 12),
          const Text(
            'Selecting access here does not grant it. Sign in on NeuroClass, explicitly approve the permission options, and reconnect old read-only authorizations.',
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            icon: const Icon(Icons.copy_outlined),
            label: const Text('Copy setup prompt'),
            onPressed: () => copyClassroomText(
              context,
              neuroConnectorPrompt(provider, access, teacher: widget.teacher),
              'Setup prompt',
            ),
          ),
          OutlinedButton(
            onPressed: () =>
                copyClassroomText(context, neuroMcpServer, 'Server URL'),
            child: const Text('Copy connector URL'),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.open_in_new),
            onPressed: () => open(
              Uri.parse(
                provider == 'Claude'
                    ? 'https://claude.ai/customize/connectors'
                    : 'https://chatgpt.com/plugins',
              ),
            ),
            label: Text('Open $provider settings'),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.open_in_new),
            onPressed: () => open(
              Uri.https(
                'neuroclass.pages.dev',
                widget.teacher
                    ? '/teacher/integrations'
                    : '/student/integrations',
              ),
            ),
            label: const Text('Manage connections on NeuroClass'),
          ),
          const Text(
            'The browser needs its own NeuroClass sign-in. The app never transfers your session to an external site.',
          ),
        ],
      ),
    ),
  );
}
