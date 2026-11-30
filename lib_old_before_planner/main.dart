import 'package:flutter/material.dart';

import 'app_shell.dart';
import 'theme.dart';

void main() => runApp(const JetayuApp());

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
      home: const AppShell(),
    );
  }
}
