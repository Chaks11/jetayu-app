import '../models/trip.dart';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "Mar 3"
String shortDate(DateTime d) => '${_months[d.month - 1]} ${d.day}';

/// "Tue, Mar 3"
String dayLabel(DateTime d) => '${_weekdays[d.weekday - 1]}, ${shortDate(d)}';

/// "Mar 3 – Mar 7, 2027" or "Dec 28, 2026 – Jan 4, 2027"
String dateRangeLabel(DateTime start, DateTime end) {
  if (start.year == end.year) {
    return '${shortDate(start)} – ${shortDate(end)}, ${end.year}';
  }
  return '${shortDate(start)}, ${start.year} – ${shortDate(end)}, ${end.year}';
}

String travelersLabel(int n) => n == 1 ? '1 traveler' : '$n travelers';

/// 810 (minutes after midnight) -> "1:30 PM". Times past midnight wrap
/// around and get "(next day)".
String clockLabel(int minutes) {
  final nextDay = minutes >= 24 * 60;
  final m = minutes % (24 * 60);
  final h24 = m ~/ 60;
  final h12 = h24 % 12 == 0 ? 12 : h24 % 12;
  final mm = (m % 60).toString().padLeft(2, '0');
  return '$h12:$mm ${h24 < 12 ? 'AM' : 'PM'}${nextDay ? ' (next day)' : ''}';
}

/// 95 -> "1 h 35 min", 60 -> "1 h", 25 -> "25 min"
String durationLabel(int minutes) {
  if (minutes < 60) return '$minutes min';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0 ? '$h h' : '$h h $m min';
}

/// 16093 meters -> "10 mi" (US/UK) or "16 km" elsewhere.
String distanceLabel(int meters, {bool miles = true}) {
  if (miles) {
    final mi = meters / 1609.344;
    return mi < 10 ? '${mi.toStringAsFixed(1)} mi' : '${mi.round()} mi';
  }
  final km = meters / 1000;
  return km < 10 ? '${km.toStringAsFixed(1)} km' : '${km.round()} km';
}

/// "Nov 20, 12:00 PM"
String dateTimeLabel(DateTime d) =>
    '${shortDate(d)}, ${clockLabel(d.hour * 60 + d.minute)}';

/// Rounds minutes up to the next quarter hour: 783 (1:03 PM) -> 795 (1:15 PM).
int roundUpToQuarter(int minutes) => ((minutes + 14) ~/ 15) * 15;

String currencySymbol(String? code) {
  switch (code) {
    case null:
    case 'USD':
    case 'CAD':
      return r'$';
    case 'EUR':
      return '€';
    case 'GBP':
      return '£';
    case 'MXN':
      return r'MX$';
    default:
      return '$code ';
  }
}

/// 1234.5 -> "$1,235"
String moneyLabel(double amount, {String? currency}) {
  final whole = amount
      .round()
      .toString()
      .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return '${currencySymbol(currency)}$whole';
}

/// With cents, for prices that aren't whole dollars ("$29.99").
String exactMoneyLabel(double amount, {String? currency}) {
  if (amount == amount.roundToDouble()) return moneyLabel(amount, currency: currency);
  final parts = amount.toStringAsFixed(2).split('.');
  final whole = parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return '${currencySymbol(currency)}$whole.${parts[1]}';
}

/// One-line summary used on trip cards.
String tripSummary(Trip trip) {
  final dates = trip.hasDates
      ? dateRangeLabel(trip.startDate!, trip.endDate!)
      : 'Dates not set';
  return '$dates, ${travelersLabel(trip.travelers)}';
}
