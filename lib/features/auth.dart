import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/store.dart';
import '../shared/widgets.dart';

GoTrueClient get _auth => Supabase.instance.client.auth;
String get _appUrl => Uri.base.replace(query: '', fragment: '').toString().replaceAll(RegExp(r'[?#]+$'), '');

class _AuthLayout extends StatelessWidget {
  const _AuthLayout({required this.title, required this.subtitle, required this.children});
  final String title, subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: AutofillGroup(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(title, style: theme.textTheme.headlineSmall),
                const SizedBox(height: 8),
                Text(subtitle, style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
                const SizedBox(height: 28),
                ...children,
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController(), _password = TextEditingController();
  bool _creating = false, _busy = false;
  String? _error, _info;

  Future<void> _run(Future<void> Function() work) async {
    setState(() {
      _busy = true;
      _error = _info = null;
    });
    try {
      await work();
    } catch (e) {
      _error = friendlyError(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _submit() {
    final email = _email.text.trim(), password = _password.text;
    if (!email.contains('@') || password.isEmpty) {
      setState(() => _error = 'Enter your email and password.');
      return Future.value();
    }
    if (_creating && password.length < 8) {
      setState(() => _error = 'Use at least 8 characters for the password.');
      return Future.value();
    }
    return _run(() async {
      if (!_creating) {
        await _auth.signInWithPassword(email: email, password: password);
        return;
      }
      final r = await _auth.signUp(email: email, password: password, emailRedirectTo: _appUrl);
      if (r.session == null) {
        _info = 'Check your email to confirm the account, then log in.';
        _creating = false;
      }
    });
  }

  Future<void> _forgot() {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = 'Enter your email first, then choose Forgot password.');
      return Future.value();
    }
    return _run(() async {
      await _auth.resetPasswordForEmail(email, redirectTo: _appUrl);
      _info = 'If that email has an account, a reset link is on its way. Open it in this browser.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return _AuthLayout(
      title: _creating ? 'Create your LifeOS account' : 'Log in to LifeOS',
      subtitle: 'Your tasks, money, notes and dates in one place.',
      children: [
        TextField(
          controller: _email, keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email],
          decoration: const InputDecoration(labelText: 'Email'), textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _password, obscureText: true, onSubmitted: (_) => _submit(),
          autofillHints: [_creating ? AutofillHints.newPassword : AutofillHints.password],
          decoration: const InputDecoration(labelText: 'Password'),
        ),
        if (_error ?? _info case final text?)
          Padding(padding: const EdgeInsets.only(top: 12), child: Text(text, style: TextStyle(color: _error == null ? c.primary : c.error))),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? 'Please wait' : _creating ? 'Create account' : 'Log in'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _busy ? null : () => setState(() {
            _creating = !_creating;
            _error = _info = null;
          }),
          child: Text(_creating ? 'I already have an account' : 'Create an account'),
        ),
        if (!_creating) TextButton(onPressed: _busy ? null : _forgot, child: const Text('Forgot password')),
      ],
    );
  }
}

class NewPasswordPage extends StatefulWidget {
  const NewPasswordPage({super.key});
  @override
  State<NewPasswordPage> createState() => _NewPasswordPageState();
}

class _NewPasswordPageState extends State<NewPasswordPage> {
  final _password = TextEditingController();
  bool _busy = false;

  Future<void> _save() async {
    if (_password.text.length < 8) return toast('Use at least 8 characters.');
    setState(() => _busy = true);
    await attempt(() => _auth.updateUser(UserAttributes(password: _password.text)), done: 'Password changed');
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => _AuthLayout(
    title: 'Choose a new password',
    subtitle: 'Use at least 8 characters.',
    children: [
      TextField(
        controller: _password, obscureText: true, autofocus: true, onSubmitted: (_) => _save(),
        autofillHints: const [AutofillHints.newPassword], decoration: const InputDecoration(labelText: 'New password'),
      ),
      const SizedBox(height: 20),
      FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving' : 'Save password')),
    ],
  );
}
