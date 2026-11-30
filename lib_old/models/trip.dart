/// A single trip. Kept in memory for now; later this maps to the Trips API.
class Trip {
  Trip({
    required this.id,
    required this.destination,
    this.startDate,
    this.endDate,
    this.travelers = 1,
    Map<int, List<String>>? activities,
  }) : activities = activities ?? {};

  final String id;
  String destination;
  DateTime? startDate;
  DateTime? endDate;
  int travelers;

  /// Activities keyed by day index (0 = first day of the trip).
  final Map<int, List<String>> activities;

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

  /// The calendar date of a given day index.
  DateTime dayDate(int dayIndex) =>
      DateTime(startDate!.year, startDate!.month, startDate!.day + dayIndex);

  List<String> activitiesFor(int dayIndex) =>
      activities[dayIndex] ?? const [];
}
