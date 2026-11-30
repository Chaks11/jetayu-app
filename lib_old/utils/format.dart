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

/// One-line summary used on trip cards.
String tripSummary(Trip trip) {
  final dates = trip.hasDates
      ? dateRangeLabel(trip.startDate!, trip.endDate!)
      : 'Dates not set';
  return '$dates, ${travelersLabel(trip.travelers)}';
}
