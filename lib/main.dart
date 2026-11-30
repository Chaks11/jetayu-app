import 'package:flutter/material.dart';

import 'app_shell.dart';
import 'services/auth_service.dart';
import 'services/plus_service.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Restore sign-in, then the jetayu+ membership (it sets member prices).
  authService.init().then((_) => plusService.refresh());
  runApp(const JetayuApp());
}

class JetayuApp extends StatelessWidget {
  const JetayuApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'jetayu',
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
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: authService,
      builder: (context, _) {
        if (authService.status == AuthStatus.loading) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        return const AppShell();
      },
    );
  }
}
