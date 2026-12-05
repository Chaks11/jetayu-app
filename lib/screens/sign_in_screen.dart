import 'package:flutter/material.dart';

import '../services/auth_service.dart';

/// Asks the user to sign in only when they need to (booking, member
/// prices). Returns true once signed in. Builds without FIREBASE_API_KEY
/// skip sign-in.
Future<bool> ensureSignedIn(BuildContext context, {String? reason}) async {
  if (authService.signedIn) return true;
  if (!authService.enabled) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text(
          "Sign-in isn't set up in this build: add FIREBASE_API_KEY to "
          'dart_defines.json and restart the app.',
        ),
      ),
    );
    return false;
  }
  final ok = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => SignInScreen(reason: reason),
    ),
  );
  return ok == true || authService.signedIn;
}

/// Email + password sign-in and account creation.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, this.reason, this.isGate = false});

  /// Shown as the app's first screen (private beta): no "Not now", and the
  /// app opens by itself once signed in.
  final bool isGate;

  /// Why we're asking, e.g. "Sign in to book this room."
  final String? reason;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController(text: authService.email ?? '');
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _create = false;
  bool _busy = false;
  bool _hide = true;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      if (_create) {
        await authService.signUp(_email.text, _password.text);
      } else {
        await authService.signIn(_email.text, _password.text);
      }
      if (mounted && !widget.isGate) {
        Navigator.of(context).pop(true);
        return;
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _forgot() async {
    final email = _email.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = 'Enter your email above first.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await authService.sendPasswordReset(email);
      _info = 'If an account exists for $email, a reset link is on its way.';
    } on AuthException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: widget.isGate
          ? null
          : AppBar(
              leading: IconButton(
                tooltip: 'Not now',
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(false),
              ),
            ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'jetayu',
                        textAlign: TextAlign.center,
                        style: text.displaySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.5,
                          color: scheme.primary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        widget.reason ??
                            (_create
                                ? 'Create a free account to book and get member prices.'
                                : 'Sign in to book and get member prices.'),
                        textAlign: TextAlign.center,
                        style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 24),
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('Sign in')),
                          ButtonSegment(value: true, label: Text('Create account')),
                        ],
                        selected: {_create},
                        onSelectionChanged: (s) => setState(() {
                          _create = s.first;
                          _error = null;
                          _info = null;
                        }),
                      ),
                      const SizedBox(height: 20),
                      TextFormField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) =>
                            RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v?.trim() ?? '')
                                ? null
                                : 'Enter a valid email',
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _password,
                        obscureText: _hide,
                        autofillHints: [
                          _create ? AutofillHints.newPassword : AutofillHints.password,
                        ],
                        textInputAction: _create ? TextInputAction.next : TextInputAction.done,
                        onFieldSubmitted: (_) => _create ? null : _submit(),
                        decoration: InputDecoration(
                          labelText: 'Password',
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            tooltip: _hide ? 'Show password' : 'Hide password',
                            icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                            onPressed: () => setState(() => _hide = !_hide),
                          ),
                        ),
                        validator: (v) {
                          final value = v ?? '';
                          if (value.isEmpty) return 'Enter your password';
                          if (_create && value.length < 8) return 'At least 8 characters';
                          return null;
                        },
                      ),
                      if (_create) ...[
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _confirm,
                          obscureText: _hide,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _submit(),
                          decoration: const InputDecoration(
                            labelText: 'Confirm password',
                            border: OutlineInputBorder(),
                          ),
                          validator: (v) => v == _password.text ? null : "Passwords don't match",
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(_error!, style: TextStyle(color: scheme.error)),
                      ],
                      if (_info != null) ...[
                        const SizedBox(height: 12),
                        Text(_info!),
                      ],
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: _busy ? null : _submit,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: _busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : Text(_create ? 'Create account' : 'Sign in'),
                        ),
                      ),
                      if (!_create)
                        TextButton(
                          onPressed: _busy ? null : _forgot,
                          child: const Text('Forgot password?'),
                        ),
                      if (_create) ...[
                        const SizedBox(height: 8),
                        Text(
                          "We'll email you a link to verify your address. You can explore "
                          'right away; bookings need a verified email.',
                          textAlign: TextAlign.center,
                          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
