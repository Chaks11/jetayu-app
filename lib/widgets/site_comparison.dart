import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/hotel.dart';
import '../screens/sign_in_screen.dart';
import '../services/auth_service.dart';
import '../services/hotels_api.dart';
import '../services/plus_service.dart';
import '../utils/format.dart';

/// jetayu's price next to every other site's price for the same hotel and
/// dates (Expedia, Priceline, Booking.com, Hotels.com, the hotel's own
/// site...), cheapest first, each with a link to book there.
///
/// Prices come from Google Hotels through the backend (one lookup per hotel,
/// cached), so the sites shown are the ones Google lists for that hotel.
class SiteComparison extends StatefulWidget {
  const SiteComparison({
    super.key,
    required this.hotelName,
    required this.query,
    this.propertyToken,
    this.jetayuTotal,
    this.currency = 'USD',
    this.plusTotal,
    this.plusApplied = false,
    this.onJoinPlus,
  });

  /// What a jetayu+ member pays (for non-members), shown as its own row.
  final double? plusTotal;

  /// [jetayuTotal] already is the member's jetayu+ price.
  final bool plusApplied;

  /// Opens the jetayu+ page.
  final VoidCallback? onJoinPlus;

  final String hotelName;
  final HotelsQuery query;

  /// Google Hotels' ID for this hotel, when the Stays list already matched
  /// it. Otherwise the hotel is looked up by name.
  final String? propertyToken;

  /// jetayu's cheapest room for the stay (taxes included).
  final double? jetayuTotal;
  final String currency;

  @override
  State<SiteComparison> createState() => _SiteComparisonState();
}

class _SiteComparisonState extends State<SiteComparison> {
  late Future<HotelRates?> _rates;
  bool _showAll = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _rates = () async {
      var token = widget.propertyToken;
      if (token == null) {
        final found = await hotelsApi.lookup(widget.query, widget.hotelName);
        token = found?.propertyToken;
        // Google opened the hotel's own page: its prices came with the lookup.
        if (token == null && found != null && found.prices.isNotEmpty) {
          return HotelRates(rates: found.prices, currency: widget.currency);
        }
      }
      if (token == null) return null;
      return hotelsApi.rates(widget.query, token);
    }();
  }

  int get _nights => widget.query.checkOut.difference(widget.query.checkIn).inDays.clamp(1, 365);

  /// The whole stay at this site; estimated from the nightly price when the
  /// site only shows that.
  (double, bool)? _total(HotelRate r) {
    if (r.priceTotal != null) return (r.priceTotal!, false);
    if (r.pricePerNight != null) return (r.pricePerNight! * _nights, true);
    return null;
  }

  Future<void> _open(String link) async {
    final ok = await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't open that site.")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    Widget shell(List<Widget> children) => Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.compare_arrows, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Compare prices', style: text.titleMedium)),
                  ],
                ),
                Text(
                  'Whole stay, $_nights ${_nights == 1 ? 'night' : 'nights'} · '
                  '${widget.query.adults} ${widget.query.adults == 1 ? 'adult' : 'adults'}',
                  style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                ...children,
              ],
            ),
          ),
        );

    return FutureBuilder<HotelRates?>(
      future: _rates,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return shell(const [
            Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  SizedBox(width: 12),
                  Flexible(child: Text('Checking Expedia, Priceline, Booking.com and more…')),
                ],
              ),
            ),
          ]);
        }
        if (snapshot.hasError) {
          final e = snapshot.error;
          return shell([
            Text(e is HotelsApiException ? e.message : "Couldn't load other sites' prices."),
            TextButton(
              onPressed: () => setState(_load),
              child: const Text('Try again'),
            ),
          ]);
        }
        final rates = snapshot.data;
        final priced = <(HotelRate, double, bool)>[
          for (final r in rates?.rates ?? const <HotelRate>[])
            if (_total(r) case (final total, final estimated)) (r, total, estimated),
        ]..sort((a, b) => a.$2.compareTo(b.$2));
        if (priced.isEmpty) {
          return shell([
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                rates == null
                    ? "We couldn't find ${widget.hotelName} on other booking sites."
                    : 'No other site has prices for these dates.',
              ),
            ),
          ]);
        }

        final currency = rates?.currency ?? widget.currency;
        String money(double v) => moneyLabel(v, currency: currency);
        final jetayu = widget.jetayuTotal;
        final plusTotal = widget.plusApplied ? null : widget.plusTotal;
        final cheapestOther = priced.first;
        // Which row is cheapest: 'plus', 'jetayu' or another site.
        final ours = [
          if (jetayu != null) ('jetayu', jetayu),
          if (plusTotal != null) ('plus', plusTotal),
        ]..sort((a, b) => a.$2.compareTo(b.$2));
        final bestOurs = ours.isEmpty ? null : ours.first;
        final bestOverall = bestOurs != null && bestOurs.$2 <= cheapestOther.$2 + 0.5
            ? bestOurs.$1
            : cheapestOther.$1.source;
        final shown = _showAll ? priced : priced.take(6).toList();

        Widget row({
          required String name,
          required double amount,
          bool estimated = false,
          bool best = false,
          bool official = false,
          bool? freeCancel,
          String? link,
          bool isJetayu = false,
          String? note,
          VoidCallback? onJoin,
        }) {
          final tags = [
            if (note != null) note,
            if (isJetayu && note == null) 'Book below',
            if (official) 'Hotel website',
            if (freeCancel == true) 'Free cancellation',
            if (estimated) 'from nightly price',
          ];
          return Container(
            margin: const EdgeInsets.symmetric(vertical: 2),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: best ? const Color(0x1A2E7D32) : null,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: text.bodyLarge?.copyWith(
                          fontWeight: isJetayu || best ? FontWeight.w700 : null,
                        ),
                      ),
                      if (tags.isNotEmpty)
                        Text(
                          tags.join(' · '),
                          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
                Text(
                  '${estimated ? '≈ ' : ''}${money(amount)}',
                  style: text.titleMedium?.copyWith(
                    fontWeight: best ? FontWeight.w700 : null,
                    color: best ? Colors.green.shade800 : null,
                  ),
                ),
                SizedBox(
                  width: 64,
                  child: onJoin != null
                      ? TextButton(onPressed: onJoin, child: const Text('Join'))
                      : link == null
                          ? null
                          : TextButton(
                              onPressed: () => _open(link),
                              child: const Text('Visit'),
                            ),
                ),
              ],
            ),
          );
        }

        // One line verdict.
        String? verdict;
        if (plusTotal != null && plusTotal < cheapestOther.$2 - 1 &&
            (jetayu == null || jetayu > cheapestOther.$2 - 1)) {
          verdict = 'jetayu+ members pay ${money(cheapestOther.$2 - plusTotal)} less than '
              '${cheapestOther.$1.source}.';
        } else if (jetayu != null) {
          final diff = cheapestOther.$2 - jetayu;
          if (diff >= 1) {
            verdict = 'jetayu is ${money(diff)} cheaper than the best other site '
                '(${cheapestOther.$1.source}).';
          } else if (diff <= -1) {
            verdict = '${cheapestOther.$1.source} is ${money(-diff)} cheaper right now. '
                'Check what its price includes (taxes, cancellation) before booking.';
          } else {
            verdict = 'jetayu matches the best price elsewhere.';
          }
        }

        return shell([
          if (plusTotal == null &&
              !widget.plusApplied &&
              authService.enabled &&
              !authService.signedIn &&
              plusService.status.savingsPercent != null)
            Container(
              margin: const EdgeInsets.symmetric(vertical: 2),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('jetayu+',
                            style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w700)),
                        Text(
                          'Members save about '
                          '${plusService.status.savingsPercent!.toStringAsFixed(0)}%. '
                          'Sign in to see the price.',
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => ensureSignedIn(
                      context,
                      reason: 'Sign in to see jetayu+ member prices.',
                    ),
                    child: const Text('Sign in'),
                  ),
                ],
              ),
            ),
          if (plusTotal != null)
            row(
              name: 'jetayu+',
              amount: plusTotal,
              best: bestOverall == 'plus',
              isJetayu: true,
              note: 'Members · ${money(jetayu != null ? jetayu - plusTotal : 0)} less',
              onJoin: widget.onJoinPlus,
            ),
          if (jetayu != null)
            row(
              name: widget.plusApplied ? 'jetayu+ (your price)' : 'jetayu',
              amount: jetayu,
              best: bestOverall == 'jetayu',
              isJetayu: true,
            ),
          for (final (r, total, estimated) in shown)
            row(
              name: r.source,
              amount: total,
              estimated: estimated,
              best: bestOverall != 'jetayu' && bestOverall != 'plus' &&
                  identical(r, cheapestOther.$1),
              official: r.official,
              freeCancel: r.freeCancellation,
              link: r.link,
            ),
          if (priced.length > shown.length || _showAll)
            TextButton(
              onPressed: () => setState(() => _showAll = !_showAll),
              child: Text(_showAll ? 'Show fewer' : 'Show all ${priced.length} sites'),
            ),
          if (verdict != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(verdict, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              'Other sites\' prices from Google Hotels and can change. Some sites leave '
              'out taxes or fees until checkout.',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ]);
      },
    );
  }
}
