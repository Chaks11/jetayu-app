import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/auth_service.dart';
import '../services/plus_service.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'sign_in_screen.dart';
import 'stay_checkout_screen.dart' show VerifyEmailDialog;

/// Opens the jetayu+ page. [savingOnThisStay] shows what the user would
/// save on the hotel they were looking at.
Future<void> openPlus(BuildContext context, {double? savingOnThisStay, String? currency}) {
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => PlusScreen(savingOnThisStay: savingOnThisStay, currency: currency),
    ),
  );
}

/// jetayu+: what it is, join (Stripe) or manage the membership.
class PlusScreen extends StatefulWidget {
  const PlusScreen({super.key, this.savingOnThisStay, this.currency});

  final double? savingOnThisStay;
  final String? currency;

  @override
  State<PlusScreen> createState() => _PlusScreenState();
}

class _PlusScreenState extends State<PlusScreen> with WidgetsBindingObserver {
  bool _busy = false;
  bool _waiting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    plusService.refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from Stripe in the browser: check the membership.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _waiting) _check();
  }

  Future<void> _check() async {
    setState(() => _busy = true);
    final s = await plusService.refresh();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (s.active) _waiting = false;
    });
  }

  Future<void> _open(Future<String> Function() getUrl) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final url = await getUrl();
      final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (!ok) throw const PlusException("Couldn't open the browser.");
      if (mounted) setState(() => _waiting = true);
    } on PlusException catch (e) {
      if (mounted) setState(() => _error = e.message);
      if (e.needsVerifiedEmail && mounted) {
        await showDialog<void>(context: context, builder: (_) => const VerifyEmailDialog());
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _join() async {
    if (!await ensureSignedIn(context, reason: 'Sign in or create a free account to join jetayu+.')) {
      return;
    }
    if (!mounted) return;
    await _open(plusService.joinUrl);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('jetayu+')),
      body: ListenableBuilder(
        listenable: Listenable.merge([plusService, authService]),
        builder: (context, _) {
          final s = plusService.status;
          return s.active ? _member(context, s) : _pitch(context, s);
        },
      ),
    );
  }

  Widget _pitch(BuildContext context, PlusStatus s) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final pct = s.savingsPercent;
    final fee = exactMoneyLabel(s.price, currency: s.currency);
    final saving = widget.savingOnThisStay;

    Widget perk(IconData icon, String title, String body) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: scheme.primary),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: text.titleMedium),
                    Text(body, style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
            ],
          ),
        );

    return PageBody(
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('jetayu+',
                  style: text.headlineMedium?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  )),
              const SizedBox(height: 6),
              Text(
                pct == null
                    ? 'Lower hotel prices for members.'
                    : 'Members pay about ${pct.toStringAsFixed(0)}% less on hotels booked in jetayu.',
                style: text.titleMedium?.copyWith(color: scheme.onPrimaryContainer),
              ),
              const SizedBox(height: 12),
              Text('$fee / year',
                  style: text.headlineSmall?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  )),
              if (saving != null && saving > 0) ...[
                const SizedBox(height: 8),
                Text(
                  saving >= s.price
                      ? 'You\'d save ${moneyLabel(saving, currency: widget.currency ?? s.currency)} on '
                          'this stay alone: it pays for itself.'
                      : 'You\'d save ${moneyLabel(saving, currency: widget.currency ?? s.currency)} on this stay.',
                  style: text.bodyLarge?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        perk(Icons.hotel_outlined, 'Member hotel prices',
            'A lower price on every hotel room you book in jetayu, shown before you book.'),
        perk(Icons.compare_arrows, 'Often below Expedia and Priceline',
            'Compare prices shows the jetayu+ price next to every other site.'),
        perk(Icons.event_repeat, 'Cancel any time',
            'Manage or cancel from the account menu. You keep member prices until the year ends.'),
        const SizedBox(height: 16),
        if (!s.available && plusService.loaded)
          Text("jetayu+ isn't available yet.", style: TextStyle(color: scheme.error))
        else
          FilledButton.icon(
            onPressed: _busy ? null : _join,
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.workspace_premium_outlined),
            label: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('Join jetayu+ · $fee/year'),
            ),
          ),
        if (_waiting) ...[
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: _busy ? null : _check,
            child: const Text("I've paid, check my membership"),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: scheme.error)),
        ],
        const SizedBox(height: 12),
        Text(
          s.testMode
              ? 'Test mode: pay with card 4242 4242 4242 4242, any future date and any '
                  'code. No money moves.'
              : 'Billed yearly by Stripe; renews automatically until you cancel. Hotel '
                  'prices and availability can change.',
          textAlign: TextAlign.center,
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _member(BuildContext context, PlusStatus s) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final renews = s.renewsOn;
    return PageBody(
      children: [
        const SizedBox(height: 8),
        Icon(Icons.workspace_premium, size: 64, color: scheme.primary),
        const SizedBox(height: 8),
        Text("You're a jetayu+ member", style: text.headlineSmall, textAlign: TextAlign.center),
        const SizedBox(height: 4),
        Text(
          'Hotel prices in jetayu already include your member discount.',
          textAlign: TextAlign.center,
          style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: const Icon(Icons.event_outlined),
            title: Text(s.cancelAtPeriodEnd ? 'Membership ends' : 'Renews'),
            subtitle: Text(
              renews == null ? '—' : '${renews.month}/${renews.day}/${renews.year}'
                  '${s.cancelAtPeriodEnd ? '' : ' · ${exactMoneyLabel(s.price, currency: s.currency)}'}',
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (s.canManage)
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _open(plusService.manageUrl),
            icon: const Icon(Icons.settings_outlined),
            label: const Text('Manage or cancel membership'),
          ),
        if (_waiting) ...[
          const SizedBox(height: 8),
          TextButton(onPressed: _busy ? null : _check, child: const Text('Refresh membership')),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: scheme.error)),
        ],
      ],
    );
  }
}
