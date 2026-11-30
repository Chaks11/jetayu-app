import 'activity.dart';
import 'trip.dart';

/// Kinds of costs added by hand on top of the stay and activities.
enum BudgetCategory {
  flights('Flights'),
  car('Car rental'),
  transport('Transport & parking'),
  food('Food & drinks'),
  shopping('Shopping'),
  other('Other');

  const BudgetCategory(this.label);
  final String label;
}

/// A cost added by hand, e.g. "Flights $420".
class BudgetItem {
  const BudgetItem({
    required this.id,
    required this.label,
    required this.amount,
    this.category = BudgetCategory.other,
  });

  final String id;
  final String label;

  /// Total for the whole group.
  final double amount;
  final BudgetCategory category;
}

/// Typical per-person cost for a place, from Google's price level.
/// Used as a starting estimate the user can change.
double? estimatePlaceCost(String? categoryLabel, String? priceLevel) {
  switch (priceLevel) {
    case 'Free':
      return 0;
    case r'$':
      return categoryLabel == 'Food' ? 15 : 10;
    case r'$$':
      return categoryLabel == 'Food' ? 30 : 25;
    case r'$$$':
      return categoryLabel == 'Food' ? 60 : 45;
    case r'$$$$':
      return categoryLabel == 'Food' ? 100 : 80;
  }
  // No price level from Google: a typical figure for the category.
  switch (categoryLabel) {
    case 'Food':
      return 25;
    case 'Attractions':
      return 30;
    case 'Culture':
      return 20;
    case 'Outdoors':
      return 0;
    case 'Nightlife':
      return 35;
    default:
      return null;
  }
}

/// Total cost of an activity for the whole group.
double activityTotal(Activity a, int travelers) {
  final cost = a.cost;
  if (cost == null) return 0;
  return a.costPerPerson ? cost * travelers : cost;
}

/// Where a trip's money goes, compared with its budget.
class TripBudget {
  const TripBudget({
    required this.budget,
    required this.stay,
    required this.activities,
    required this.extras,
    required this.transport,
    required this.perDay,
    required this.unpriced,
    required this.estimated,
  });

  /// Null when the user hasn't set one.
  final double? budget;
  final double stay;
  final double activities;
  final double extras;

  /// Flights and rental cars booked in jetayu.
  final double transport;

  /// Activity totals by day index.
  final Map<int, double> perDay;

  /// Activities with no cost yet (not counted).
  final int unpriced;

  /// True when any figure is an estimate rather than an actual price.
  final bool estimated;

  double get total => stay + activities + extras + transport;

  /// Positive when there's money left, negative when over.
  double? get remaining => budget == null ? null : budget! - total;

  bool get isOver => remaining != null && remaining! < -0.5;

  /// Share of the budget used, 0..1+ (above 1 when over).
  double? get usedFraction =>
      budget == null || budget! <= 0 ? null : total / budget!;
}

TripBudget budgetFor(Trip trip, {Activity? adding, String? replacingId}) {
  final stay = trip.stay;
  final stayCost = stay == null || stay.isCancelled
      ? 0.0
      : (stay.priceTotal ??
          (stay.pricePerNight == null ? 0.0 : stay.pricePerNight! * trip.nightCount));

  var activities = 0.0;
  var unpriced = 0;
  var estimated = false;
  final perDay = <int, double>{};

  void count(int day, Activity a) {
    if (a.cost == null) {
      unpriced++;
      return;
    }
    final t = activityTotal(a, trip.travelers);
    activities += t;
    perDay[day] = (perDay[day] ?? 0) + t;
    if (a.costEstimated) estimated = true;
  }

  trip.activities.forEach((day, list) {
    for (final a in list) {
      if (a.id == replacingId) continue;
      count(day, a);
    }
  });
  if (adding != null) count(-1, adding);

  final extras = trip.extraCosts.fold<double>(0, (sum, e) => sum + e.amount);
  final transport = [
    for (final f in trip.flights)
      if (!f.cancelled) f.total,
    for (final c in trip.cars)
      if (!c.cancelled) c.rate.total,
  ].fold<double>(0, (sum, v) => sum + v);
  if (stay != null && !stay.isBooked) estimated = true;

  return TripBudget(
    budget: trip.budget,
    stay: stayCost,
    activities: activities,
    extras: extras,
    transport: transport,
    perDay: perDay,
    unpriced: unpriced,
    estimated: estimated,
  );
}

/// The biggest planned activity costs, most expensive first. Used to
/// suggest what to drop when the trip is over budget.
List<(int day, Activity activity, double total)> biggestCosts(
  Trip trip, {
  int limit = 3,
  String? excludeId,
}) {
  final all = <(int, Activity, double)>[];
  trip.activities.forEach((day, list) {
    for (final a in list) {
      if (a.id == excludeId) continue;
      final t = activityTotal(a, trip.travelers);
      if (t > 0) all.add((day, a, t));
    }
  });
  all.sort((x, y) => y.$3.compareTo(x.$3));
  return all.take(limit).toList();
}
