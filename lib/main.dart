import 'package:flutter/material.dart';

import 'app_shell.dart';
import 'services/access_service.dart';
import 'screens/sign_in_screen.dart';
import 'config/api_config.dart';
import 'services/auth_service.dart';
import 'services/plus_service.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Restore sign-in, then the jetayu+ membership (it sets member prices).
  authService.init().then((_) {
    plusService.refresh();
    if (ApiConfig.privateBeta) accessService.check();
  });
  runApp(const JetayuApp());
}

class JetayuApp extends StatelessWidget {
  const JetayuApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'jetayu go',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: const AuthGate(),
    );
  }
}

/// Opens the app once the saved sign-in (if any) is restored. Browsing
/// needs no account; sign-in is asked for only when booking or unlocking
/// member prices (see ensureSignedIn).
///
/// Private beta builds (JETAYU_PRIVATE_BETA) open on sign-in instead, and
/// only people on the backend's invite list get past it.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([authService, accessService]),
      builder: (context, _) {
        if (authService.status == AuthStatus.loading) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (!ApiConfig.privateBeta || !authService.enabled) return const AppShell();
        if (!authService.signedIn) {
          return const SignInScreen(
            isGate: true,
            reason: 'jetayu is in private beta. Sign in with the email you were invited with.',
          );
        }
        switch (accessService.access) {
          case Access.checking:
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          case Access.allowed:
          case Access.unknown:
            return const AppShell();
          case Access.notInvited:
          case Access.needsVerifiedEmail:
            return BetaWaitScreen(needsVerify: accessService.access == Access.needsVerifiedEmail);
        }
      },
    );
  }
}

/// Signed in, but not let in yet: not on the invite list, or the email
/// isn't verified.
class BetaWaitScreen extends StatefulWidget {
  const BetaWaitScreen({super.key, required this.needsVerify});
  final bool needsVerify;

  @override
  State<BetaWaitScreen> createState() => _BetaWaitScreenState();
}

class _BetaWaitScreenState extends State<BetaWaitScreen> {
  bool _busy = false;
  String? _note;

  Future<void> _checkAgain() async {
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      if (widget.needsVerify) await authService.checkVerified();
    } on AuthException catch (e) {
      _note = e.message;
    }
    final a = await accessService.check();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (a == Access.notInvited && !widget.needsVerify) {
        _note = 'Not on the list yet. Try again once the team has added you.';
      } else if (a == Access.needsVerifiedEmail) {
        _note = 'Not verified yet. Open the link in the email first.';
      }
    });
  }

  Future<void> _resend() async {
    setState(() => _busy = true);
    try {
      await authService.sendVerificationEmail();
      _note = 'Sent. Check your inbox and spam folder.';
    } on AuthException catch (e) {
      _note = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    widget.needsVerify ? Icons.mark_email_unread_outlined : Icons.lock_clock_outlined,
                    size: 56,
                    color: scheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    widget.needsVerify ? 'Verify your email' : 'jetayu is in private beta',
                    textAlign: TextAlign.center,
                    style: text.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.needsVerify
                        ? 'We sent a link to ${authService.email ?? 'your email'}. Open it, then tap '
                            '"Check again". Invitations are checked by email.'
                        : '${authService.email ?? 'This email'} isn\'t on the invite list yet. '
                            'Ask the jetayu team to add you, then tap "Check again".',
                    textAlign: TextAlign.center,
                    style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _busy ? null : _checkAgain,
                    child: _busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Check again'),
                  ),
                  if (widget.needsVerify)
                    TextButton(onPressed: _busy ? null : _resend, child: const Text('Resend email')),
                  TextButton(
                    onPressed: _busy ? null : () => authService.signOut(),
                    child: const Text('Use a different email'),
                  ),
                  if (_note != null) ...[
                    const SizedBox(height: 12),
                    Text(_note!, textAlign: TextAlign.center),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
