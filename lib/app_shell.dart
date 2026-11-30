import 'package:flutter/material.dart';

import 'screens/deals_screen.dart';
import 'screens/essentials_screen.dart';
import 'screens/explore_screen.dart';
import 'screens/plan_screen.dart';
import 'screens/stay_checkout_screen.dart' show VerifyEmailDialog;
import 'screens/stays_screen.dart';
import 'services/auth_service.dart';
import 'widgets/account_button.dart';

class _Destination {
  const _Destination(this.label, this.icon);
  final String label;
  final IconData icon;
}

const _destinations = [
  _Destination('Plan', Icons.map_outlined),
  _Destination('Explore', Icons.explore_outlined),
  _Destination('Stays', Icons.hotel_outlined),
  _Destination('Deals', Icons.local_offer_outlined),
  _Destination('Essentials', Icons.medical_services_outlined),
];

/// Top-level layout: tabs across the top on every screen size.
/// Phones get full-width tabs you can also swipe between;
/// wide windows get the tabs centered under the title.
class AppShell extends StatelessWidget {
  const AppShell({super.key});

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 800;

    return DefaultTabController(
      length: _destinations.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'jetayu',
            style: TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0.5),
          ),
          actions: const [AccountButton()],
          bottom: TabBar(
            isScrollable: wide,
            tabAlignment: wide ? TabAlignment.center : TabAlignment.fill,
            tabs: [
              for (final d in _destinations)
                Tab(
                  height: 64,
                  icon: Icon(d.icon, size: 22),
                  iconMargin: const EdgeInsets.only(bottom: 4),
                  text: d.label,
                ),
            ],
          ),
        ),
        body: const Column(
          children: [
            _VerifyEmailBanner(),
            Expanded(
              child: TabBarView(
                children: [
                  _KeepAlive(child: PlanScreen()),
                  _KeepAlive(child: ExploreScreen()),
                  _KeepAlive(child: StaysScreen()),
                  _KeepAlive(child: DealsScreen()),
                  _KeepAlive(child: EssentialsScreen()),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Keeps a tab's state (typed text, selected chips, scroll position)
/// when you switch to another tab and come back.
class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});
  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// Reminds a new user to verify their email (needed to book).
class _VerifyEmailBanner extends StatelessWidget {
  const _VerifyEmailBanner();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: authService,
      builder: (context, _) {
        if (!authService.signedIn || authService.emailVerified) {
          return const SizedBox.shrink();
        }
        final scheme = Theme.of(context).colorScheme;
        return Material(
          color: scheme.tertiaryContainer,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                Icon(Icons.mark_email_unread_outlined, color: scheme.onTertiaryContainer),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Verify your email to book hotels, flights and cars.',
                    style: TextStyle(color: scheme.onTertiaryContainer),
                  ),
                ),
                TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (context) => const VerifyEmailDialog(),
                  ),
                  child: const Text('Verify'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
