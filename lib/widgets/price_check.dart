import 'package:flutter/material.dart';

import '../models/stay.dart';
import '../state/trip_store.dart';
import '../utils/format.dart';
import '../utils/loyalty.dart';

/// jetayu's price for a stay compared with other sites and, for chain
/// members, an estimated member rate booking direct.
class PriceComparison {
  PriceComparison._({
    required this.jetayu,
    required this.currency,
    this.other,
    this.program,
    this.memberEstimate,
  });

  /// Builds the comparison for [hotel] with jetayu's [jetayuTotal]
  /// (cheapest room for the whole stay).
  factory PriceComparison.forHotel(StayHotel hotel, {double? jetayuTotal}) {
    final jetayu = jetayuTotal ?? hotel.priceTotal ?? 0;
    final program = programForHotel(hotel.name);
    final isMember = program != null && tripStore.memberships.contains(program);
    final reference = hotel.otherSites?.total ?? jetayu;
    return PriceComparison._(
      jetayu: jetayu,
      currency: hotel.currency,
      other: hotel.otherSites,
      program: program,
      memberEstimate: isMember && reference > 0
          ? estimateMemberPrice(program!, reference)
          : null,
    );
  }

  final double jetayu;
  final String currency;
  final OtherSitesPrice? other;

  /// The hotel's chain program, whether or not the user is a member.
  final LoyaltyProgram? program;

  /// Set only when the user belongs to [program].
  final double? memberEstimate;

  bool get isMember => memberEstimate != null;

  /// Positive when jetayu is cheaper than the best other site.
  double? get savingVsOthers => other == null ? null : other!.total - jetayu;

  /// Positive when jetayu is cheaper than the estimated member rate.
  double? get savingVsMember => memberEstimate == null ? null : memberEstimate! - jetayu;

  String money(double v) => moneyLabel(v, currency: currency);
}

/// One or two short lines for a hotel card in the Stays list.
class PriceCheckLines extends StatelessWidget {
  const PriceCheckLines({super.key, required this.comparison});
  final PriceComparison comparison;

  @override
  Widget build(BuildContext context) {
    final c = comparison;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final lines = <Widget>[];

    final vsOthers = c.savingVsOthers;
    if (vsOthers != null) {
      final good = vsOthers >= -0.5;
      lines.add(_line(
        context,
        good ? Icons.verified_outlined : Icons.info_outline,
        vsOthers.abs() < 1
            ? 'Same price as ${c.other!.source}, the lowest elsewhere'
            : good
                ? 'Best price: ${c.money(vsOthers)} less than ${c.other!.source}'
                : '${c.money(-vsOthers)} cheaper on ${c.other!.source}',
        good ? Colors.green.shade800 : scheme.onSurfaceVariant,
      ));
    }

    final vsMember = c.savingVsMember;
    if (vsMember != null) {
      lines.add(_line(
        context,
        Icons.card_membership,
        '${c.program!.label}: about ${c.money(c.memberEstimate!)} direct '
        '(est.) · '
        '${vsMember.abs() < 1 ? 'same as jetayu' : vsMember > 0 ? 'jetayu saves ${c.money(vsMember)}' : '${c.money(-vsMember)} less, and earns points'}',
        scheme.tertiary,
      ));
    }

    if (lines.isEmpty) return const SizedBox.shrink();
    return DefaultTextStyle.merge(
      style: text.bodySmall,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: lines),
    );
  }

  Widget _line(BuildContext context, IconData icon, String message, Color color) => Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: color, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
}

/// The full price check on a hotel's page.
class PriceCheckCard extends StatelessWidget {
  const PriceCheckCard({
    super.key,
    required this.comparison,
    required this.onSeeAllSites,
  });

  final PriceComparison comparison;

  /// Opens every site's price for this hotel. Null when not available.
  final VoidCallback? onSeeAllSites;

  @override
  Widget build(BuildContext context) {
    final c = comparison;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    // Cheapest of the three options.
    final options = <(String, double)>[
      ('jetayu', c.jetayu),
      if (c.other != null) (c.other!.source, c.other!.total),
      if (c.memberEstimate != null) ('${c.program!.label} member rate', c.memberEstimate!),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final best = options.first;

    Widget row(String label, double amount, {String? note, bool highlight = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Expanded(
                child: Text.rich(TextSpan(children: [
                  TextSpan(
                    text: label,
                    style: highlight ? const TextStyle(fontWeight: FontWeight.w700) : null,
                  ),
                  if (note != null)
                    TextSpan(
                      text: '  $note',
                      style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                ])),
              ),
              Text(
                c.money(amount),
                style: text.titleMedium?.copyWith(
                  color: highlight ? Colors.green.shade800 : null,
                  fontWeight: highlight ? FontWeight.w700 : null,
                ),
              ),
            ],
          ),
        );

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.price_check, color: scheme.primary),
                const SizedBox(width: 10),
                Text('Price check', style: text.titleMedium),
              ],
            ),
            const SizedBox(height: 8),
            row('jetayu', c.jetayu,
                note: 'cheapest room, book here', highlight: best.$1 == 'jetayu'),
            if (c.other != null)
              row('Best on other sites', c.other!.total,
                  note: c.other!.source, highlight: best.$1 == c.other!.source),
            if (c.memberEstimate != null)
              row('Your ${c.program!.label} rate', c.memberEstimate!,
                  note: 'estimate, booking direct on ${c.program!.website}',
                  highlight: best.$1.endsWith('member rate')),
            if (c.other == null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  "Couldn't match this hotel on other sites automatically.",
                  style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            if (c.program != null && !c.isMember)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'This is a ${c.program!.label} hotel. If you are a member, turn it '
                  'on under "Your hotel memberships" in Stays to see your rate.',
                  style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            if (c.isMember) ...[
              const Divider(height: 20),
              Text('For ${c.program!.label} members', style: text.titleSmall),
              const SizedBox(height: 4),
              Text(
                '• Member rates are ${c.program!.discountText}. Sign in on '
                '${c.program!.website} to see your exact price.',
                style: text.bodySmall,
              ),
              Text(
                '• Points and elite night credit usually only count when you book '
                'direct. Bookings through jetayu or other travel sites typically '
                "don't earn them.",
                style: text.bodySmall,
              ),
              Text('• Price match: ${c.program!.priceMatch}', style: text.bodySmall),
              if ((c.savingVsMember ?? 0) > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'jetayu is about ${c.money(c.savingVsMember!)} less than your '
                    'estimated member rate. Book here to save the money, or book '
                    'direct for points.',
                    style: text.bodyMedium?.copyWith(
                      color: Colors.green.shade800,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
            if (onSeeAllSites != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onSeeAllSites,
                  icon: const Icon(Icons.compare_arrows, size: 18),
                  label: const Text('See every site'),
                ),
              ),
            Text(
              'Other sites may offer a different room type or cancellation '
              'terms; compare those too. Prices from Google Hotels.',
              style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Your hotel memberships" in Stays: pick any number of programs.
///
/// Listens to the store itself, so each tap redraws the chips straight
/// away (a const widget inside a parent builder would not).
class MembershipChips extends StatelessWidget {
  const MembershipChips({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: tripStore,
      builder: (context, _) {
        final selected = tripStore.memberships;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    selected.isEmpty
                        ? 'Your hotel memberships'
                        : 'Your hotel memberships (${selected.length} selected)',
                    style: text.labelLarge,
                  ),
                ),
                if (selected.isNotEmpty)
                  TextButton(
                    onPressed: tripStore.clearMemberships,
                    child: const Text('Clear'),
                  ),
              ],
            ),
            Text(
              'Select every program you belong to. jetayu shows your estimated '
              'member rate on those hotels and how it compares.',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in LoyaltyProgram.values)
                  FilterChip(
                    label: Text(p.label),
                    selected: selected.contains(p),
                    showCheckmark: true,
                    tooltip: selected.contains(p)
                        ? 'Tap to remove ${p.label}'
                        : 'Tap to add ${p.label}',
                    onSelected: (on) => tripStore.setMembership(p, on),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}
