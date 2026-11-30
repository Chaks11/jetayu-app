import 'activity.dart';
import 'budget.dart';
import 'hotel.dart';
import 'transport.dart';
import 'trip_type.dart';

/// A single trip. Kept in memory for now; later this maps to the Trips API.
class Trip {
  Trip({
    required this.id,
    required this.destination,
    this.startDate,
    this.endDate,
    this.travelers = 1,
    this.stay,
    this.budget,
    this.type = TripType.all,
    Map<int, List<Activity>>? activities,
    List<BudgetItem>? extraCosts,
  })  : activities = activities ?? {},
        extraCosts = extraCosts ?? [];

  /// Flights and rental cars booked in jetayu.
  final List<FlightBooking> flights = [];
  final List<CarBooking> cars = [];

  final String id;
  String destination;
  DateTime? startDate;
  DateTime? endDate;
  int travelers;

  /// The hotel picked in Stays, if any.
  HotelStay? stay;

  /// Beaches, hill stations, trekking... shapes Explore's suggestions.
  TripType type;

  /// Total budget for the trip in US dollars, for the whole group.
  double? budget;

  /// Costs added by hand: flights, car rental, shopping...
  final List<BudgetItem> extraCosts;

  /// Activities keyed by day index (0 = first day of the trip).
  final Map<int, List<Activity>> activities;

  bool get hasDates => startDate != null && endDate != null;

  /// Number of days in the trip, counting both the first and last day.
  int get dayCount {
    if (!hasDates) return 0;
    // Compare as UTC calendar dates so daylight-saving changes
    // don't make a day look 23 or 25 hours long.
    final s = DateTime.utc(startDate!.year, startDate!.month, startDate!.day);
    final e = DateTime.utc(endDate!.year, endDate!.month, endDate!.day);
    return e.difference(s).inDays + 1;
  }

  /// Hotel nights: one fewer than the days (a 4-day trip is 3 nights).
  int get nightCount => dayCount <= 1 ? 1 : dayCount - 1;

  /// The calendar date of a given day index.
  DateTime dayDate(int dayIndex) =>
      DateTime(startDate!.year, startDate!.month, startDate!.day + dayIndex);

  /// Activities for a day in time order. Ones without a time come last,
  /// in the order they were added.
  List<Activity> activitiesFor(int dayIndex) {
    final list = [...?activities[dayIndex]];
    final timed = list.where((a) => a.hasTime).toList()
      ..sort((a, b) => a.startMinutes!.compareTo(b.startMinutes!));
    final untimed = list.where((a) => !a.hasTime);
    return [...timed, ...untimed];
  }
}
