import 'package:flutter/material.dart';

import 'screens/deals_screen.dart';
import 'screens/essentials_screen.dart';
import 'screens/explore_screen.dart';
import 'screens/plan_screen.dart';

class _Destination {
  const _Destination(this.label, this.icon);
  final String label;
  final IconData icon;
}

const _destinations = [
  _Destination('Plan', Icons.map_outlined),
  _Destination('Explore', Icons.explore_outlined),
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
        body: const TabBarView(
          children: [
            _KeepAlive(child: PlanScreen()),
            _KeepAlive(child: ExploreScreen()),
            _KeepAlive(child: DealsScreen()),
            _KeepAlive(child: EssentialsScreen()),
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
