import 'package:material_ui/material_ui.dart';

import 'home_source.dart';

Future<String?> showClassForm(
  BuildContext c,
  HomeSource source,
  bool teacher,
  String name,
) => showModalBottomSheet<String>(
  context: c,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) =>
      _ClassForm(source: source, teacher: teacher, prefilledName: name),
);

class _ClassForm extends StatefulWidget {
  const _ClassForm({
    required this.source,
    required this.teacher,
    required this.prefilledName,
  });
  final HomeSource source;
  final bool teacher;
  final String prefilledName;
  @override
  State<_ClassForm> createState() => _ClassFormState();
}

class _ClassFormState extends State<_ClassForm> {
  final key = GlobalKey<FormState>();
  late final name = TextEditingController(
    text: widget.teacher ? '' : widget.prefilledName,
  );
  final code = TextEditingController(), roll = TextEditingController();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    name.dispose();
    code.dispose();
    roll.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || !(key.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final String message;
      if (widget.teacher) {
        final room = await widget.source.create(name.text);
        message = 'Created ${room.name}. Code: ${room.code}';
      } else {
        final cls = await widget.source.join(
          code: code.text,
          name: name.text,
          roll: roll.text,
        );
        message = 'Joined $cls.';
      }
      if (mounted) Navigator.pop(context, message);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = safeHomeError(e);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext c) => PopScope(
    canPop: !busy,
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(c).bottom,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: Form(
            key: key,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    widget.teacher ? 'Create a classroom' : 'Join a class',
                    style: Theme.of(c).textTheme.headlineSmall,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.teacher
                      ? 'Students can join with the generated class code.'
                      : 'Enter the code shared by your teacher. Joining does not enable camera or location.',
                  style: Theme.of(c).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                if (!widget.teacher) ...[
                  TextFormField(
                    controller: code,
                    enabled: !busy,
                    autocorrect: false,
                    textCapitalization: TextCapitalization.characters,
                    textInputAction: TextInputAction.next,
                    maxLength: 32,
                    decoration: const InputDecoration(
                      labelText: 'Class code',
                      counterText: '',
                    ),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Enter the class code.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                ],
                TextFormField(
                  controller: name,
                  enabled: !busy,
                  maxLength: 120,
                  autofocus: widget.teacher,
                  textInputAction: widget.teacher
                      ? TextInputAction.done
                      : TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: widget.teacher
                        ? 'Classroom name'
                        : 'Your full name',
                    counterText: '',
                  ),
                  validator: (v) =>
                      v == null || v.trim().length < (widget.teacher ? 1 : 2)
                      ? 'Enter a valid name.'
                      : null,
                ),
                if (!widget.teacher) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: roll,
                    enabled: !busy,
                    maxLength: 40,
                    decoration: const InputDecoration(
                      labelText: 'Roll number (optional)',
                      counterText: '',
                    ),
                  ),
                ],
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        error!,
                        style: TextStyle(color: Theme.of(c).colorScheme.error),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: busy ? null : submit,
                  child: Text(
                    busy
                        ? 'Please wait…'
                        : widget.teacher
                        ? 'Create classroom'
                        : 'Join classroom',
                  ),
                ),
                TextButton(
                  onPressed: busy ? null : () => Navigator.pop(c),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Future<bool?> showProfileForm(
  BuildContext c,
  HomeSource source,
  HomeProfile profile, {
  bool allowMail = true,
}) => showModalBottomSheet<bool>(
  context: c,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) =>
      _ProfileForm(source: source, profile: profile, allowMail: allowMail),
);

class _ProfileForm extends StatefulWidget {
  const _ProfileForm({
    required this.source,
    required this.profile,
    required this.allowMail,
  });
  final HomeSource source;
  final HomeProfile profile;
  final bool allowMail;
  @override
  State<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends State<_ProfileForm> {
  late final name = TextEditingController(text: widget.profile.name),
      phone = TextEditingController(text: widget.profile.phone);
  late bool mail = widget.profile.mail;
  bool busy = false;
  String? error;
  @override
  void dispose() {
    name.dispose();
    phone.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.source.saveProfile(
        name: name.text,
        phone: phone.text,
        mail: mail,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = safeHomeError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext c) => PopScope(
    canPop: !busy,
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(c).bottom,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Edit profile', style: Theme.of(c).textTheme.headlineSmall),
              const SizedBox(height: 16),
              TextField(
                controller: name,
                enabled: !busy,
                maxLength: 120,
                decoration: const InputDecoration(
                  labelText: 'Display name',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: phone,
                enabled: !busy,
                keyboardType: TextInputType.phone,
                maxLength: 40,
                decoration: const InputDecoration(
                  labelText: 'Mobile number (optional)',
                  counterText: '',
                ),
              ),
              if (widget.allowMail)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: mail,
                  title: const Text('Classroom emails'),
                  subtitle: const Text(
                    'Receive emails about published work and result releases.',
                  ),
                  onChanged: busy ? null : (v) => setState(() => mail = v),
                ),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error!,
                    style: TextStyle(color: Theme.of(c).colorScheme.error),
                  ),
                ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: busy ? null : save,
                child: Text(busy ? 'Saving…' : 'Save changes'),
              ),
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(c),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
