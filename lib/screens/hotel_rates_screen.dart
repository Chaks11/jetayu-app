import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/hotel.dart';
import '../models/trip.dart';
import '../services/hotels_api.dart';
import '../state/trip_store.dart';
import '../utils/booking_tips.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

/// Every booking site's price for one hotel, cheapest first, with a Book
/// button for each and money-saving tips worked out from the prices.
class HotelRatesScreen extends StatefulWidget {
  const HotelRatesScreen({
    super.key,
    required this.hotel,
    required this.trip,
    required this.query,
    this.jetayuTotal,
    this.jetayuCurrency,
  });

  final Hotel hotel;
  final Trip trip;
  final HotelsQuery query;

  /// When opened from a jetayu hotel: its cheapest bookable total, so the
  /// screen can show how it compares with other sites.
  final double? jetayuTotal;
  final String? jetayuCurrency;

  @override
  State<HotelRatesScreen> createState() => _HotelRatesScreenState();
}

class _HotelRatesScreenState extends State<HotelRatesScreen> {
  late Future<HotelRates> _rates;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _rates = hotelsApi.rates(widget.query, widget.hotel.propertyToken!);
  }

  void _say(String message, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        action: action,
        duration: const Duration(seconds: 8),
      ));
  }

  void _saveStay(HotelRate? rate, String currency) {
    final h = widget.hotel;
    final current = widget.trip.stay;
    if (current != null && current.isBooked && !current.isCancelled) {
      _say('This trip already has a jetayu booking at ${current.name}. '
          'Cancel it in Stays before choosing another hotel.');
      return;
    }
    tripStore.setStay(
      widget.trip,
      HotelStay(
        name: h.name,
        latitude: h.latitude,
        longitude: h.longitude,
        pricePerNight: rate?.pricePerNight ?? h.pricePerNight,
        currency: currency,
        source: rate?.source,
        link: rate?.link,
      ),
    );
    _say('Saved ${h.name} as your stay for ${widget.trip.destination}.');
  }

  /// Opens the site to book. Booking happens on that site; afterwards the
  /// user can save the hotel to the trip.
  Future<void> _book(HotelRate rate, String currency) async {
    final uri = Uri.tryParse(rate.link ?? '');
    final opened =
        uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!mounted) return;
    if (!opened) {
      _say("Couldn't open ${rate.source}.");
      return;
    }
    _say(
      'Booked on ${rate.source}? Save it to your trip.',
      action: SnackBarAction(
        label: 'Save as my stay',
        onPressed: () => _saveStay(rate, currency),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.hotel;
    final q = widget.query;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: Text(h.name)),
      body: FutureBuilder<HotelRates>(
        future: _rates,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            final e = snapshot.error;
            return PageBody(
              children: [
                EmptyState(
                  icon: Icons.cloud_off_outlined,
                  message: e is HotelsApiException
                      ? e.message
                      : "Couldn't load prices for this hotel.",
                  actionLabel: 'Try again',
                  onAction: () => setState(_load),
                ),
              ],
            );
          }

          final rates = snapshot.data!;
          final currency = rates.currency;
          final nights = q.checkOut.difference(q.checkIn).inDays.clamp(1, 365);
          final tips = bookingTipsFor(h, rates, nights: nights);
          final cheapest = rates.cheapest;

          return PageBody(
            children: [
              Text(h.name, style: text.headlineSmall),
              const SizedBox(height: 4),
              Text(
                '${dateRangeLabel(q.checkIn, q.checkOut)} · '
                '$nights ${nights == 1 ? 'night' : 'nights'} · '
                '${q.adults} ${q.adults == 1 ? 'adult' : 'adults'}',
                style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (cheapest != null && cheapest.compareValue != null) ...[
                const SizedBox(height: 16),
                Card(
                  margin: EdgeInsets.zero,
                  color: scheme.primaryContainer,
                  child: ListTile(
                    leading: Icon(Icons.savings_outlined,
                        color: scheme.onPrimaryContainer),
                    title: Text(
                      'Lowest: ${moneyLabel(cheapest.compareValue!, currency: currency)}'
                      '${cheapest.priceTotal != null ? ' total' : ' a night'} '
                      'on ${cheapest.source}',
                      style: TextStyle(
                        color: scheme.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      'Compared across ${rates.rates.length} '
                      '${rates.rates.length == 1 ? 'site' : 'sites'}',
                      style: TextStyle(color: scheme.onPrimaryContainer),
                    ),
                  ),
                ),
              ],
              if (widget.jetayuTotal != null &&
                  cheapest?.priceTotal != null &&
                  (widget.jetayuCurrency ?? currency) == currency) ...[
                const SizedBox(height: 8),
                _JetayuComparison(
                  jetayu: widget.jetayuTotal!,
                  best: cheapest!.priceTotal!,
                  bestSource: cheapest.source,
                  currency: currency,
                ),
              ],
              const SectionTitle('Prices by site'),
              if (rates.rates.isEmpty)
                const EmptyState(
                  icon: Icons.money_off_outlined,
                  message: 'No site has a price for these dates.',
                )
              else
                for (final (i, r) in rates.rates.indexed)
                  _RateTile(
                    rate: r,
                    currency: currency,
                    best: i == 0 && r.compareValue != null,
                    onBook: r.link == null ? null : () => _book(r, currency),
                  ),
              if (tips.isNotEmpty) ...[
                const SectionTitle('jetayu tips for this stay'),
                for (final t in tips) _TipCard(tip: t, currency: currency),
              ],
              const SizedBox(height: 16),
              Center(
                child: OutlinedButton.icon(
                  onPressed: () => _saveStay(cheapest, currency),
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: const Text('Save as my stay'),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Booking happens on the site you choose. Prices from Google '
                'Hotels; the final price is on the booking page.',
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _RateTile extends StatelessWidget {
  const _RateTile({
    required this.rate,
    required this.currency,
    required this.best,
    required this.onBook,
  });

  final HotelRate rate;
  final String currency;
  final bool best;
  final VoidCallback? onBook;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final r = rate;

    final badges = <Widget>[
      if (best) _Badge('Best price', scheme.primary, scheme.onPrimary),
      if (r.official)
        _Badge("Hotel's own site", scheme.tertiary, scheme.onTertiary),
      if (r.freeCancellation == true)
        _Badge('Free cancellation', Colors.green.shade700, Colors.white),
    ];

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: best
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: scheme.primary, width: 2),
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                width: 32,
                height: 32,
                child: r.logo == null
                    ? Icon(Icons.storefront_outlined, color: scheme.primary)
                    : Image.network(
                        r.logo!,
                        webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) =>
                            Icon(Icons.storefront_outlined, color: scheme.primary),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.source, style: text.titleMedium),
                  if (badges.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Wrap(spacing: 6, runSpacing: 4, children: badges),
                  ],
                  if (r.remarks.isNotEmpty)
                    Text(
                      r.remarks.join(' · '),
                      style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (r.pricePerNight != null)
                  Text(
                    '${moneyLabel(r.pricePerNight!, currency: currency)}/night',
                    style: text.titleMedium?.copyWith(
                      color: best ? scheme.primary : null,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                if (r.priceTotal != null)
                  Text(
                    '${moneyLabel(r.priceTotal!, currency: currency)} total',
                    style: text.bodySmall,
                  ),
                const SizedBox(height: 4),
                FilledButton(
                  onPressed: onBook,
                  child: const Text('Book'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.label, this.background, this.foreground);
  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context)
            .textTheme
            .labelSmall
            ?.copyWith(color: foreground, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _TipCard extends StatelessWidget {
  const _TipCard({required this.tip, required this.currency});
  final BookingTip tip;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.lightbulb_outline, color: scheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(tip.title, style: text.titleSmall)),
                      if (tip.saving != null && tip.saving! >= 1)
                        Text(
                          'Save ${moneyLabel(tip.saving!, currency: currency)}',
                          style: text.labelLarge?.copyWith(
                            color: Colors.green.shade700,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(tip.body, style: text.bodyMedium),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "jetayu: $412 total, $18 less than Expedia" (or more, and what to do).
class _JetayuComparison extends StatelessWidget {
  const _JetayuComparison({
    required this.jetayu,
    required this.best,
    required this.bestSource,
    required this.currency,
  });

  final double jetayu;
  final double best;
  final String bestSource;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final diff = jetayu - best;
    final cheaper = diff <= 0;
    String money(double v) => moneyLabel(v, currency: currency);

    return Card(
      margin: EdgeInsets.zero,
      color: cheaper ? Colors.green.shade50 : scheme.secondaryContainer,
      child: ListTile(
        leading: Icon(
          cheaper ? Icons.thumb_up_alt_outlined : Icons.info_outline,
          color: cheaper ? Colors.green.shade800 : scheme.onSecondaryContainer,
        ),
        title: Text('jetayu: ${money(jetayu)} total'),
        subtitle: Text(
          diff.abs() < 1
              ? 'Same as the lowest other site ($bestSource).'
              : cheaper
                  ? '${money(-diff)} less than the lowest other site ($bestSource). '
                      'Book in jetayu.'
                  : '${money(diff)} more than $bestSource. Room types and '
                      'cancellation terms can differ, so compare them; or book '
                      'with $bestSource below.',
        ),
      ),
    );
  }
}
