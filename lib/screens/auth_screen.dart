import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/auth_controller.dart';

const _site = 'https://neuroclass.pages.dev';

class NeuroBrand extends StatelessWidget {
  const NeuroBrand({super.key});
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset(
          dark ? 'assets/brand/logo-dark.png' : 'assets/brand/logo-light.png',
          width: 40,
          height: 36,
          fit: BoxFit.contain,
          semanticLabel: 'NeuroClass logo',
        ),
        const SizedBox(width: 10),
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: 'Neuro'),
              TextSpan(
                text: 'Class',
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
            ],
          ),
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

Future<void> _open(BuildContext context, String path) async {
  final ok = await launchUrl(
    Uri.parse('$_site$path'),
    mode: LaunchMode.externalApplication,
  );
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Unable to open the website. Try again in your browser.'),
      ),
    );
  }
}

class _Consent extends StatelessWidget {
  final bool checked;
  final ValueChanged<bool> onChanged;
  const _Consent({required this.checked, required this.onChanged});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: checked,
        onChanged: (value) => onChanged(value ?? false),
        title: const Text(
          'I accept the Terms of Service and acknowledge the Privacy Policy.',
        ),
        subtitle: const Text(
          'This is not consent to optional monitoring or tracking.',
        ),
      ),
      Wrap(
        spacing: 8,
        children: [
          TextButton(
            onPressed: () => _open(context, '/terms'),
            child: const Text('Read terms'),
          ),
          TextButton(
            onPressed: () => _open(context, '/privacy'),
            child: const Text('Privacy policy'),
          ),
        ],
      ),
    ],
  );
}

class _Notice extends StatelessWidget {
  final String text;
  final bool error;
  const _Notice(this.text, {this.error = false});
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: error
          ? Theme.of(context).colorScheme.errorContainer
          : Theme.of(context).colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: error
            ? Theme.of(context).colorScheme.onErrorContainer
            : Theme.of(context).colorScheme.onSecondaryContainer,
      ),
    ),
  );
}

class _AuthFrame extends StatelessWidget {
  const _AuthFrame({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Scaffold(
    drawerEnableOpenDragGesture: false,
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          return Center(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 490),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.auth});
  final AuthController auth;
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  bool _signup = false;
  bool _consent = false;
  bool _hiddenPassword = true;
  String _role = 'student';
  String? _error;
  String? _notice;

  AuthController get auth => widget.auth;
  bool get blocked => auth.busy || auth.googlePending;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  void _toggle() => setState(() {
    _signup = !_signup;
    _consent = false;
    _error = _notice = null;
    _password.clear();
  });

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _notice = null;
    });
    try {
      if (_signup) {
        final confirmation = await auth.signUp(
          _email.text,
          _password.text,
          role: _role,
          consent: _consent,
          displayName: _name.text,
        );
        if (confirmation && mounted) {
          setState(() {
            _signup = false;
            _password.clear();
            _consent = false;
            _notice = 'Check your email to confirm your account, then sign in.';
          });
        }
      } else {
        await auth.signIn(_email.text, _password.text);
      }
    } on AuthActionException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _google() async {
    setState(() => _error = null);
    try {
      await auth.signInWithGoogle(consent: _signup ? _consent : true);
    } on AuthActionException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _AuthFrame(
      children: [
        const Align(alignment: Alignment.centerLeft, child: NeuroBrand()),
        const SizedBox(height: 36),
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 12),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'For teachers and students',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Run your classroom, tests and attendance in one place',
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'The same NeuroClass account, classroom materials, assignments and assessments as on the web.',
          style: theme.textTheme.bodyLarge,
        ),
        const SizedBox(height: 24),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _signup ? 'Create your account' : 'Sign in to NeuroClass',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _signup ? 'Choose how you will use NeuroClass.' : 'Use the email and password for your NeuroClass account.',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 20),
                  if (_signup) ...[
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                          value: 'student',
                          label: Text('Student'),
                          icon: Icon(Icons.school_outlined),
                        ),
                        ButtonSegment(
                          value: 'teacher',
                          label: Text('Teacher'),
                          icon: Icon(Icons.co_present_outlined),
                        ),
                      ],
                      selected: {_role},
                      onSelectionChanged: blocked
                          ? null
                          : (v) => setState(() => _role = v.first),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _name,
                      enabled: !blocked,
                      decoration: const InputDecoration(
                        labelText: 'Full name',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      textCapitalization: TextCapitalization.words,
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'Enter your name'
                          : null,
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextFormField(
                    controller: _email,
                    enabled: !blocked,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(
                      labelText: 'Email address',
                      prefixIcon: Icon(Icons.email_outlined),
                    ),
                    validator: (v) => v == null || !v.contains('@')
                        ? 'Enter your email address'
                        : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _password,
                    enabled: !blocked,
                    obscureText: _hiddenPassword,
                    autofillHints: [
                      _signup
                          ? AutofillHints.newPassword
                          : AutofillHints.password,
                    ],
                    decoration: InputDecoration(
                      labelText: 'Password',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        tooltip: _hiddenPassword
                            ? 'Show password'
                            : 'Hide password',
                        icon: Icon(
                          _hiddenPassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () =>
                            setState(() => _hiddenPassword = !_hiddenPassword),
                      ),
                    ),
                    validator: (v) => v == null || v.isEmpty
                        ? 'Enter your password'
                        : (_signup && v.length < 8
                              ? 'Use at least 8 characters'
                              : null),
                    onFieldSubmitted: (_) {
                      if (!blocked && (!_signup || _consent)) _submit();
                    },
                  ),
                  if (_signup) ...[
                    const SizedBox(height: 10),
                    _Consent(
                      checked: _consent,
                      onChanged: (v) => setState(() => _consent = v),
                    ),
                  ],
                  if (_error != null ||
                      auth.error != null ||
                      auth.googleError != null) ...[
                    const SizedBox(height: 12),
                    _Notice(
                      _error ?? auth.error ?? auth.googleError!,
                      error: true,
                    ),
                  ],
                  if (auth.googlePending ||
                      _notice != null ||
                      auth.notice != null) ...[
                    const SizedBox(height: 12),
                    _Notice(
                      auth.googlePending
                          ? (auth.googleCanCancel
                                ? 'Finish Google sign-in in the browser, then return here, or cancel below.'
                                : 'Checking the secure browser sign-in. Please wait or close and restart the app if recovery cannot complete.')
                          : _notice ?? auth.notice!,
                    ),
                  ],
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: blocked || (_signup && !_consent)
                        ? null
                        : _submit,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: blocked
                          ? const SizedBox.square(
                              dimension: 21,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(_signup ? 'Create account' : 'Sign in'),
                    ),
                  ),
                  if (auth.googleCanCancel) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: auth.busy
                          ? null
                          : () async {
                              setState(() {
                                _error = null;
                                _notice = null;
                              });
                              await auth.cancelGoogle();
                            },
                      child: const Text('Cancel Google sign-in'),
                    ),
                  ],
                  if (auth.googleEnabled) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: blocked || (_signup && !_consent)
                          ? null
                          : _google,
                      icon: const Icon(Icons.account_circle_outlined),
                      label: const Text('Continue with Google'),
                    ),
                  ] else ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Google sign-in is not yet configured for the mobile app. Use email and password.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: blocked ? null : _toggle,
                    child: Text(
                      _signup
                          ? 'Already have an account? Sign in'
                          : 'New to NeuroClass? Create an account',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            TextButton(
              onPressed: () => _open(context, '/help'),
              child: const Text('Help'),
            ),
            TextButton(
              onPressed: () => _open(context, '/privacy'),
              child: const Text('Privacy'),
            ),
            TextButton(
              onPressed: () => _open(context, '/terms'),
              child: const Text('Terms'),
            ),
            TextButton(
              onPressed: () => _open(context, '/contact'),
              child: const Text('Contact'),
            ),
          ],
        ),
      ],
    );
  }
}

class ChooseRoleScreen extends StatefulWidget {
  const ChooseRoleScreen({super.key, required this.auth});
  final AuthController auth;
  @override
  State<ChooseRoleScreen> createState() => _ChooseRoleScreenState();
}

class _ChooseRoleScreenState extends State<ChooseRoleScreen> {
  bool consent = false;
  String? error;
  Future<void> _choose(String role) async {
    try {
      await widget.auth.chooseRole(role, consent: consent);
    } on AuthActionException catch (e) {
      if (mounted) setState(() => error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => _AuthFrame(
    children: [
      const NeuroBrand(),
      const SizedBox(height: 24),
      Text(
        'How will you use NeuroClass?',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 12),
      Text(
        'Signed in as ${widget.auth.user?.email ?? 'your account'}. Choose your role once.',
      ),
      const SizedBox(height: 12),
      _Consent(checked: consent, onChanged: (v) => setState(() => consent = v)),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: !consent || widget.auth.busy
            ? null
            : () => _choose('student'),
        icon: const Icon(Icons.school_outlined),
        label: const Text('I’m a student'),
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: !consent || widget.auth.busy
            ? null
            : () => _choose('teacher'),
        icon: const Icon(Icons.co_present_outlined),
        label: const Text('I’m a teacher'),
      ),
      if (error != null) ...[
        const SizedBox(height: 12),
        _Notice(error!, error: true),
      ],
      TextButton(
        onPressed: widget.auth.busy
            ? null
            : () async {
                try {
                  await widget.auth.signOut();
                } on AuthActionException catch (e) {
                  if (mounted) setState(() => error = e.message);
                }
              },
        child: const Text('Sign out'),
      ),
    ],
  );
}

class AuthRecoveryScreen extends StatelessWidget {
  const AuthRecoveryScreen({super.key, required this.auth});
  final AuthController auth;
  @override
  Widget build(BuildContext context) => _AuthFrame(
    children: [
      const NeuroBrand(),
      const SizedBox(height: 24),
      Text(
        'Your classroom role could not be loaded',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 12),
      _Notice(auth.error ?? 'Retry before opening a classroom.', error: true),
      const SizedBox(height: 20),
      FilledButton(
        onPressed: auth.busy ? null : auth.refresh,
        child: const Text('Retry'),
      ),
      OutlinedButton(
        onPressed: auth.busy
            ? null
            : () async {
                try {
                  await auth.signOut();
                } on AuthActionException {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Sign-out failed. Try again.'),
                      ),
                    );
                  }
                }
              },
        child: const Text('Sign out'),
      ),
    ],
  );
}
