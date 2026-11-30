import '../models/hotel.dart';
import 'format.dart';

/// A money-saving tip worked out from a hotel's actual prices.
class BookingTip {
  const BookingTip({required this.title, required this.body, this.saving});

  final String title;
  final String body;

  /// What following the tip could save on this stay, when we can tell.
  final double? saving;
}

/// Tips for booking [hotel] cheaper, based on its prices across sites.
///
/// These are rules applied to today's prices, not guesses: every number
/// shown comes from the rates. An AI layer can build on this later.
List<BookingTip> bookingTipsFor(Hotel hotel, HotelRates rates, {required int nights}) {
  final tips = <BookingTip>[];
  final currency = rates.currency;
  String money(double v) => moneyLabel(v, currency: currency);

  final priced = [for (final r in rates.rates) if (r.compareValue != null) r];
  if (priced.isEmpty) return tips;

  final cheapest = priced.first;
  final priciest = priced.last;
  final official = rates.official;
  final low = cheapest.compareValue!;
  final high = priciest.compareValue!;
  final isTotal = cheapest.priceTotal != null;
  final unit = isTotal ? 'for the stay' : 'a night';

  // 1. Price match: the hotel's own site is more than a booking site.
  if (official != null &&
      official.compareValue != null &&
      official.compareValue! > low * 1.02 &&
      !cheapest.official) {
    final diff = official.compareValue! - low;
    tips.add(BookingTip(
      title: 'Ask the hotel to match ${cheapest.source}',
      body: "${hotel.name}'s own site is ${money(diff)} more $unit than "
          '${cheapest.source} (${money(low)}). Many hotel chains promise to '
          'match a lower price you find elsewhere when you book direct. Check '
          "the hotel's best-rate policy, or call the front desk and quote the "
          '${cheapest.source} price. Booking direct usually also earns loyalty '
          'points and makes changes easier.',
      saving: diff,
    ));
  }

  // 2. Booking direct is already cheapest.
  if (official != null &&
      official.compareValue != null &&
      official.compareValue! <= low * 1.02) {
    tips.add(BookingTip(
      title: 'Book direct',
      body: "The hotel's own site is the lowest price (${money(official.compareValue!)} "
          '$unit). Booking direct usually earns loyalty points and makes '
          'changes and special requests easier.',
    ));
  }

  // 3. Same room, different prices.
  if (priced.length >= 2 && high > low * 1.10) {
    tips.add(BookingTip(
      title: 'Prices vary by ${money(high - low)}',
      body: 'Across ${priced.length} sites this stay ranges from '
          '${money(low)} (${cheapest.source}) to ${money(high)} '
          '(${priciest.source}) $unit. Booking through the cheapest saves '
          '${money(high - low)} over the most expensive.',
      saving: high - low,
    ));
  }

  // 4. Book refundable, then watch for drops.
  final refundable = [
    for (final r in priced)
      if (r.freeCancellation == true) r,
  ];
  if (refundable.isNotEmpty) {
    final best = refundable.first;
    tips.add(BookingTip(
      title: 'Lock in a refundable rate',
      body: '${best.source} offers free cancellation at '
          '${money(best.compareValue!)} $unit. Book it now, then check prices '
          'here again closer to the trip. If the price drops, book the lower '
          'rate and cancel the first one.',
    ));
  } else {
    tips.add(const BookingTip(
      title: 'Prefer free cancellation',
      body: "None of these prices say they're refundable. Before paying, "
          'look for a free-cancellation option on the booking page. It can '
          'cost a little more, but lets you rebook if the price drops.',
    ));
  }

  // 5. Member prices.
  tips.add(const BookingTip(
    title: 'Check member prices',
    body: "Hotel loyalty programs and booking sites often show a lower "
        "'member rate' once you sign in or join, which is free. "
        "It's worth a look before you pay.",
  ));

  // 6. Longer stays.
  if (nights >= 5) {
    tips.add(BookingTip(
      title: '$nights nights: ask about a weekly rate',
      body: 'For stays this long, some hotels and vacation rentals offer a '
          "weekly discount that doesn't show in search prices. Ask before "
          'booking.',
    ));
  }

  return tips;
}
