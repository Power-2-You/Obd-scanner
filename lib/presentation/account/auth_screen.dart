import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../account/account_controller.dart';
import '../../account/auth_service.dart';
import '../../core/theme/app_theme.dart';
import '../motion/reveal.dart';
import '../widgets/brand.dart';
import '../widgets/common.dart';
import '../widgets/haptics.dart';
import 'legal_links.dart';

/// Email + password sign-in / create account. Pops with `true` on success.
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, this.startOnSignUp = true});
  final bool startOnSignUp;

  static Future<bool> open(BuildContext context, {bool signUp = true}) async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => AuthScreen(startOnSignUp: signUp),
      ),
    );
    return ok ?? false;
  }

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  late bool _signUp = widget.startOnSignUp;
  bool _obscure = true;
  String? _notice;

  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final account = context.read<AccountController>();
    setState(() => _notice = null);
    if (_signUp) {
      final r = await account.signUp(_email.text, _password.text);
      if (!mounted || r == null) {
        Haptics.warn();
        return;
      }
      if (r == SignUpResult.confirmEmail) {
        Haptics.success();
        setState(() {
          _signUp = false;
          _notice =
              'Almost there – we sent a confirmation link to '
              '${_email.text.trim()}. Open it, then sign in.';
        });
        return;
      }
    } else {
      final ok = await account.signIn(_email.text, _password.text);
      if (!mounted || !ok) {
        Haptics.warn();
        return;
      }
    }
    Haptics.success();
    Navigator.of(context).pop(true);
  }

  Future<void> _forgot() async {
    final email = _email.text.trim();
    if (!_emailPattern.hasMatch(email)) {
      setState(() => _notice = 'Enter your email above first.');
      return;
    }
    final ok = await context.read<AccountController>().sendPasswordReset(email);
    if (!mounted) return;
    setState(() {
      _notice = ok ? 'Password reset email sent to $email.' : null;
    });
  }

  /// What the server said last time is stale as soon as the person edits.
  void _clearServerError() => context.read<AccountController>().clearError();

  void _toggleMode() {
    context.read<AccountController>().clearError();
    setState(() {
      _signUp = !_signUp;
      _notice = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final account = context.watch<AccountController>();
    final t = Theme.of(context).textTheme;
    final quiet = TextButton.styleFrom(
      foregroundColor: BrandColors.muted,
      minimumSize: const Size(44, 48),
    );
    return Scaffold(
      body: SafeArea(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(
            Space.screen,
            Space.s,
            Space.screen,
            Space.xxl,
          ),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(false),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
            const SizedBox(height: Space.s),
            const Reveal(child: Center(child: MghLockup(width: 148))),
            const SizedBox(height: Space.xl),
            Reveal(
              index: 1,
              child: Column(
                children: [
                  Text(
                    _signUp ? 'Create your account' : 'Welcome back',
                    style: t.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: Space.s),
                  Text(
                    _signUp
                        ? 'Back up your garage and reports, and pick up where '
                              'you left off on any phone.'
                        : 'Sign in to restore your garage and reports.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: BrandColors.muted,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Space.xl),
            Reveal(
              index: 2,
              child: Form(
                key: _form,
                // Checks as the person types (once they have touched a field),
                // so a fixed mistake stops being a mistake straight away.
                autovalidateMode: AutovalidateMode.onUserInteraction,
                child: AutofillGroup(
                  child: Column(
                    children: [
                      TextFormField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.email],
                        autocorrect: false,
                        onChanged: (_) => _clearServerError(),
                        decoration: const InputDecoration(labelText: 'Email'),
                        validator: (v) =>
                            _emailPattern.hasMatch(v?.trim() ?? '')
                            ? null
                            : 'Enter a valid email address',
                      ),
                      const SizedBox(height: Space.m),
                      TextFormField(
                        controller: _password,
                        obscureText: _obscure,
                        textInputAction: TextInputAction.done,
                        autofillHints: [
                          _signUp
                              ? AutofillHints.newPassword
                              : AutofillHints.password,
                        ],
                        onFieldSubmitted: (_) => _submit(),
                        onChanged: (_) => _clearServerError(),
                        decoration: InputDecoration(
                          labelText: 'Password',
                          helperText: _signUp ? 'At least 8 characters' : null,
                          suffixIcon: IconButton(
                            tooltip: _obscure
                                ? 'Show password'
                                : 'Hide password',
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                            icon: Icon(
                              _obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              color: BrandColors.muted,
                            ),
                          ),
                        ),
                        validator: (v) => (v ?? '').length >= 8
                            ? null
                            : 'Use at least 8 characters',
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (!_signUp)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: account.busy ? null : _forgot,
                  style: quiet,
                  child: const Text('Forgot password?'),
                ),
              ),
            if (account.error != null || _notice != null) ...[
              const SizedBox(height: Space.s),
              InfoNote(
                text: account.error ?? _notice!,
                icon: account.error != null
                    ? Icons.error_outline
                    : Icons.mark_email_read_outlined,
                color: account.error != null
                    ? BrandColors.danger
                    : BrandColors.success,
                live: true,
              ),
            ],
            const SizedBox(height: Space.l),
            FilledButton(
              onPressed: account.busy ? null : _submit,
              child: account.busy
                  ? const SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : Text(_signUp ? 'Create account' : 'Sign in'),
            ),
            if (_signUp) ...[
              const SizedBox(height: Space.m),
              const Text(
                'By creating an account you agree to the Terms and Privacy '
                'policy.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: BrandColors.muted,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              Wrap(
                alignment: WrapAlignment.center,
                children: [LegalLink.terms(), LegalLink.privacy()],
              ),
            ],
            const SizedBox(height: Space.s),
            Center(
              child: TextButton(
                onPressed: account.busy ? null : _toggleMode,
                style: quiet,
                child: Text(
                  _signUp
                      ? 'Already have an account? Sign in'
                      : 'New here? Create an account',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            const SizedBox(height: Space.xl),
            const InfoNote(
              text:
                  'An account is optional – the app works fully without one. '
                  'Signing up never turns on analytics or data sharing; '
                  'those stay off until you choose.',
              icon: Icons.verified_user_outlined,
            ),
          ],
        ),
      ),
    );
  }
}
