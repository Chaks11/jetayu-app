import 'package:flutter/material.dart';

import '../models/hotel.dart';
import '../models/trip.dart';
import '../screens/hotel_rates_screen.dart';
import '../services/hotels_api.dart';
import '../utils/format.dart';
import 'common.dart';

/// Vacation rentals (homes, apartments, cabins) for the trip. Prices come
/// from sites such as Vrbo and Booking.com; booking happens on the site
/// the user picks.
class VacationRentalsSection extends StatefulWidget {
  const VacationRentalsSection({super.key, required this.trip, required this.query});
  final Trip trip;
  final HotelsQuery query;

  @override
  State<VacationRentalsSection> createState() => _VacationRentalsSectionState();
}

class _VacationRentalsSectionState extends State<VacationRentalsSection> {
  late Future<HotelsPage> _page;
  late String _key;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(VacationRentalsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query.cacheKey != _key) _load();
  }

  void _load({bool refresh = false}) {
    _key = widget.query.cacheKey;
    _page = hotelsApi.searchRentals(widget.query, refresh: refresh);
  }

  void _open(Hotel rental) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => HotelRatesScreen(hotel: rental, trip: widget.trip, query: widget.query),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return FutureBuilder<HotelsPage>(
      future: _page,
      builder: (context, snapshot) {
        final header = Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            const Expanded(child: SectionTitle('Vacation rentals')),
            IconButton(
              tooltip: 'Refresh prices',
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(() => _load(refresh: true)),
            ),
          ],
        );
        if (snapshot.connectionState != ConnectionState.done) {
          return Column(children: [
            header,
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
          ]);
        }
        if (snapshot.hasError) {
          final e = snapshot.error;
          return Column(children: [
            header,
            EmptyState(
              icon: Icons.cottage_outlined,
              message: e is HotelsApiException ? e.message : "Couldn't load vacation rentals.",
              actionLabel: 'Try again',
              onAction: () => setState(() => _load(refresh: true)),
            ),
          ]);
        }
        final rentals = snapshot.data!.hotels;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header,
            if (rentals.isEmpty)
              const EmptyState(
                icon: Icons.cottage_outlined,
                message: 'No vacation rentals with prices for these dates.',
              )
            else
              for (final r in rentals)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: r.propertyToken == null ? null : () => _open(r),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: SizedBox(
                              width: 104,
                              height: 104,
                              child: r.imageUrl == null
                                  ? Container(
                                      color: scheme.primaryContainer,
                                      child: Icon(Icons.cottage_outlined,
                                          color: scheme.onPrimaryContainer),
                                    )
                                  : Image.network(
                                      r.imageUrl!,
                                      webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                                      fit: BoxFit.cover,
                                      errorBuilder: (context, error, stackTrace) => Container(
                                        color: scheme.primaryContainer,
                                        child: Icon(Icons.cottage_outlined,
                                            color: scheme.onPrimaryContainer),
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(r.name,
                                    style: text.titleMedium,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis),
                                if (r.rating != null)
                                  Text(
                                    '★ ${r.rating!.toStringAsFixed(1)}'
                                    '${r.reviews == null ? '' : ' (${r.reviews})'}',
                                    style: text.bodyMedium
                                        ?.copyWith(color: scheme.onSurfaceVariant),
                                  ),
                                if (r.amenities.isNotEmpty)
                                  Text(
                                    r.amenities.take(4).join(' · '),
                                    style: text.bodySmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                const SizedBox(height: 6),
                                if (r.pricePerNight != null)
                                  Text.rich(TextSpan(children: [
                                    TextSpan(
                                      text: moneyLabel(r.pricePerNight!, currency: r.currency),
                                      style: text.titleLarge?.copyWith(
                                        color: scheme.primary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const TextSpan(text: ' /night'),
                                    if (r.priceTotal != null)
                                      TextSpan(
                                        text:
                                            '  ·  ${moneyLabel(r.priceTotal!, currency: r.currency)} total',
                                        style: text.bodyMedium
                                            ?.copyWith(color: scheme.onSurfaceVariant),
                                      ),
                                  ])),
                                if (r.prices.isNotEmpty)
                                  Text(
                                    'Lowest on ${r.prices.first.source}',
                                    style: text.bodySmall
                                        ?.copyWith(color: scheme.onSurfaceVariant),
                                  ),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: FilledButton.tonalIcon(
                                    onPressed: r.propertyToken == null ? null : () => _open(r),
                                    icon: const Icon(Icons.compare_arrows, size: 18),
                                    label: const Text('Compare & book'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            Text(
              'Vacation rentals are booked on the site you choose (for example '
              'Vrbo or Booking.com). Prices from Google Hotels; check cleaning '
              'and service fees on the booking page.',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        );
      },
    );
  }
}
