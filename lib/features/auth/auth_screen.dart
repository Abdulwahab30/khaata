import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';

/// Also registered as an Android deep link; add it to Supabase redirect URLs.
const authRedirect = kIsWeb ? null : 'com.khaata.khaata://login';

/// Off until the Google provider is set up in Supabase; the button would only fail.
const _google = bool.fromEnvironment('GOOGLE_SIGN_IN');

enum _Mode { signIn, register, forgot, newPassword }

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, this.recovering = false, this.onRecovered});
  final bool recovering;
  final VoidCallback? onRecovered;
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final phone = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();
  late _Mode mode = widget.recovering ? _Mode.newPassword : _Mode.signIn;
  bool busy = false;

  GoTrueClient get auth => Supabase.instance.client.auth;

  @override
  void dispose() {
    for (final c in [name, phone, email, password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => busy = true);
    try {
      await action();
    } on AuthException catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, 'No connection. Check your internet and try again.');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _submit() async {
    if (!form.currentState!.validate()) return;
    await _run(() async {
      switch (mode) {
        case _Mode.signIn:
          await auth.signInWithPassword(email: email.text.trim(), password: password.text);
        case _Mode.register:
          final res = await auth.signUp(
            email: email.text.trim(),
            password: password.text,
            emailRedirectTo: authRedirect,
            data: {'display_name': name.text.trim(), 'phone': phone.text.trim()},
          );
          if (res.session == null && mounted) {
            toast(context, 'Check your email to verify your account, then sign in.');
            setState(() => mode = _Mode.signIn);
          }
        case _Mode.forgot:
          await auth.resetPasswordForEmail(email.text.trim(), redirectTo: authRedirect);
          if (mounted) toast(context, 'If that address has an account, a reset link is on its way.');
        case _Mode.newPassword:
          await auth.updateUser(UserAttributes(password: password.text));
          widget.onRecovered?.call();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final register = mode == _Mode.register;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Form(
              key: form,
              child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(Gap.l), children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Image.asset(
                    Theme.of(context).brightness == Brightness.dark ? 'assets/brand/mark_dark.png' : 'assets/brand/mark_light.png',
                    height: 96,
                    excludeFromSemantics: true,
                  ),
                ),
                Text('Khaata', style: context.text.displaySmall),
                Text(
                    switch (mode) {
                      _Mode.signIn => 'Sign in to your ledger',
                      _Mode.register => 'Start your ledger',
                      _Mode.forgot => 'Reset your password',
                      _Mode.newPassword => 'Choose a new password',
                    },
                    style: context.text.bodySmall),
                const SizedBox(height: Gap.xl),
                if (register) ...[
                  TextFormField(controller: name, maxLength: 60, textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(labelText: 'Your name', counterText: ''),
                      validator: (v) => v!.trim().isEmpty ? 'Enter your name' : null),
                  const SizedBox(height: Gap.s),
                  TextFormField(controller: phone, keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'Phone (optional)')),
                  const SizedBox(height: Gap.s),
                ],
                if (mode != _Mode.newPassword)
                  TextFormField(controller: email, keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(labelText: 'Email'),
                      validator: (v) => v!.contains('@') ? null : 'Enter your email'),
                if (mode != _Mode.forgot) ...[
                  const SizedBox(height: Gap.s),
                  TextFormField(controller: password, obscureText: true, autofillHints: const [AutofillHints.password],
                      decoration: const InputDecoration(labelText: 'Password'),
                      validator: (v) => v!.length >= 8 || mode == _Mode.signIn ? null : 'Use at least 8 characters',
                      onFieldSubmitted: (_) => _submit()),
                ],
                const SizedBox(height: Gap.l),
                FilledButton(
                  onPressed: busy ? null : _submit,
                  child: Text(switch (mode) {
                    _Mode.signIn => 'Sign in',
                    _Mode.register => 'Create account',
                    _Mode.forgot => 'Send reset link',
                    _Mode.newPassword => 'Save password',
                  }),
                ),
                if (_google && (mode == _Mode.signIn || register)) ...[
                  const SizedBox(height: Gap.s),
                  OutlinedButton(
                    onPressed: busy ? null : () => _run(() => auth.signInWithOAuth(OAuthProvider.google, redirectTo: authRedirect)),
                    child: const Text('Continue with Google'),
                  ),
                ],
                const SizedBox(height: Gap.s),
                if (mode == _Mode.signIn) ...[
                  TextButton(onPressed: () => setState(() => mode = _Mode.forgot), child: const Text('Forgot password?')),
                  TextButton(onPressed: () => setState(() => mode = _Mode.register), child: const Text('New here? Create an account')),
                ] else if (mode != _Mode.newPassword)
                  TextButton(onPressed: () => setState(() => mode = _Mode.signIn), child: const Text('Back to sign in')),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
