import 'package:flutter/material.dart';

import '../screens/plus_screen.dart';
import '../screens/sign_in_screen.dart';
import '../screens/stay_checkout_screen.dart' show VerifyEmailDialog;
import '../services/auth_service.dart';
import '../services/plus_service.dart';

/// "Sign in" when signed out; otherwise the account menu: email,
/// verification, jetayu+ and sign out. Goes in any AppBar's actions.
class AccountButton extends StatelessWidget {
  const AccountButton({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: authService,
      builder: (context, _) => !authService.enabled
          ? const SizedBox.shrink()
          : !authService.signedIn
          ? Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                onPressed: () => ensureSignedIn(context),
                icon: const Icon(Icons.account_circle_outlined),
                label: const Text('Sign in'),
              ),
            )
          : PopupMenuButton<String>(
        tooltip: 'Account',
        icon: const Icon(Icons.account_circle_outlined),
        onSelected: (choice) async {
          if (choice == 'verify') {
            await showDialog<void>(
              context: context,
              builder: (context) => const VerifyEmailDialog(),
            );
          } else if (choice == 'plus') {
            await openPlus(context);
          } else if (choice == 'signout') {
            await authService.signOut();
          }
        },
        itemBuilder: (context) => [
          PopupMenuItem<String>(
            enabled: false,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(authService.emailVerified ? Icons.verified_outlined : Icons.mail_outline),
              title: Text(authService.email ?? 'Signed in'),
              subtitle: Text(authService.emailVerified ? 'Email verified' : 'Email not verified yet'),
            ),
          ),
          if (!authService.emailVerified)
            const PopupMenuItem<String>(value: 'verify', child: Text('Verify email')),
          PopupMenuItem<String>(
            value: 'plus',
            child: Text(plusService.isMember ? 'jetayu+ membership' : 'Join jetayu+'),
          ),
          const PopupMenuItem<String>(value: 'signout', child: Text('Sign out')),
        ],
      ),
    );
  }
}

