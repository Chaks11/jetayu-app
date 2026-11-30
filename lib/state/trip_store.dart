import 'package:flutter/foundation.dart';

import '../models/activity.dart';
import '../models/budget.dart';
import '../models/hotel.dart';
import '../models/trip.dart';
import '../models/transport.dart';
import '../models/trip_type.dart';
import '../utils/loyalty.dart';

/// Holds all trips and tells listening screens when something changes.
/// Every screen that shows trips rebuilds automatically after an edit.
class TripStore extends ChangeNotifier {
  final List<Trip> _trips = [];
  int _nextId = 0;
  int _nextActivityId = 0;
  String? _selectedId;

  List<Trip> get trips => List.unmodifiable(_trips);

  /// The trip that Explore, Stays, Deals and Essentials are showing.
  /// Falls back to the newest trip if nothing has been picked yet.
  Trip? get selectedTrip {
    if (_selectedId != null) {
      final trip = byId(_selectedId!);
      if (trip != null) return trip;
    }
    return _trips.isEmpty ? null : _trips.first;
  }

  Trip? byId(String id) {
    for (final trip in _trips) {
      if (trip.id == id) return trip;
    }
    return null;
  }

  void select(String id) {
    if (_selectedId == id) return;
    _selectedId = id;
    notifyListeners();
  }

  /// The user's home city, for drive-time trip ideas. Kept for the session.
  String? homeCity;

  /// Hotel loyalty programs the user belongs to (for member-rate estimates).
  final Set<LoyaltyProgram> memberships = {};

  void toggleMembership(LoyaltyProgram program) =>
      setMembership(program, !memberships.contains(program));

  /// Adds or removes one program; any number can be selected.
  void setMembership(LoyaltyProgram program, bool member) {
    final changed = member ? memberships.add(program) : memberships.remove(program);
    if (changed) notifyListeners();
  }

  void clearMemberships() {
    if (memberships.isEmpty) return;
    memberships.clear();
    notifyListeners();
  }

  /// The trip type picked in Plan; new trips start with it.
  TripType plannedType = TripType.all;

  void setHomeCity(String? city) {
    homeCity = (city == null || city.trim().isEmpty) ? null : city.trim();
    notifyListeners();
  }

  void setPlannedType(TripType type) {
    plannedType = type;
    notifyListeners();
  }

  void setTripType(Trip trip, TripType type) {
    trip.type = type;
    notifyListeners();
  }

  Trip add(String destination, {TripType? type}) {
    final trip = Trip(
      id: '${_nextId++}',
      destination: destination,
      type: type ?? plannedType,
    );
    _trips.insert(0, trip);
    _selectedId = trip.id; // A new trip becomes the one other tabs show.
    notifyListeners();
    return trip;
  }

  void remove(String id) {
    _trips.removeWhere((t) => t.id == id);
    if (_selectedId == id) _selectedId = null;
    notifyListeners();
  }

  void setDates(Trip trip, DateTime start, DateTime end) {
    trip.startDate = start;
    trip.endDate = end;
    // If the trip got shorter, drop activities on days that no longer exist.
    trip.activities.removeWhere((day, _) => day >= trip.dayCount);
    notifyListeners();
  }

  void setTravelers(Trip trip, int count) {
    trip.travelers = count.clamp(1, 20);
    notifyListeners();
  }

  void setStay(Trip trip, HotelStay? stay) {
    trip.stay = stay;
    notifyListeners();
  }

  void setBudget(Trip trip, double? budget) {
    trip.budget = budget;
    notifyListeners();
  }

  void addExtraCost(Trip trip, String label, double amount, BudgetCategory category) {
    trip.extraCosts.add(BudgetItem(
      id: 'x${_nextActivityId++}',
      label: label,
      amount: amount,
      category: category,
    ));
    notifyListeners();
  }

  void removeExtraCost(Trip trip, String id) {
    trip.extraCosts.removeWhere((e) => e.id == id);
    notifyListeners();
  }

  void addFlight(Trip trip, FlightBooking booking) {
    trip.flights.add(booking);
    notifyListeners();
  }

  void addCar(Trip trip, CarBooking booking) {
    trip.cars.add(booking);
    notifyListeners();
  }

  /// Marks a booking cancelled (it stays visible, struck through).
  void markCancelled(Object booking) {
    if (booking is FlightBooking) booking.cancelled = true;
    if (booking is CarBooking) booking.cancelled = true;
    notifyListeners();
  }

  /// A fresh id for a new activity.
  String newActivityId() => 'a${_nextActivityId++}';

  void addActivity(Trip trip, int dayIndex, Activity activity) {
    trip.activities.putIfAbsent(dayIndex, () => []).add(activity);
    notifyListeners();
  }

  Activity? activityById(Trip trip, int dayIndex, String activityId) {
    for (final a in trip.activities[dayIndex] ?? const <Activity>[]) {
      if (a.id == activityId) return a;
    }
    return null;
  }

  void reschedule(
    Trip trip,
    int dayIndex,
    String activityId, {
    int? startMinutes,
    int? durationMinutes,
    double? cost,
    bool clearCost = false,
  }) {
    final activity = activityById(trip, dayIndex, activityId);
    if (activity == null) return;
    if (startMinutes != null) activity.startMinutes = startMinutes;
    if (durationMinutes != null) activity.durationMinutes = durationMinutes;
    if (clearCost) {
      activity.cost = null;
      activity.costEstimated = false;
    } else if (cost != null && cost != activity.cost) {
      activity.cost = cost;
      activity.costEstimated = false; // The user set it.
    }
    notifyListeners();
  }

  void removeActivity(Trip trip, int dayIndex, String activityId) {
    trip.activities[dayIndex]?.removeWhere((a) => a.id == activityId);
    notifyListeners();
  }
}

/// One shared store for the whole app.
final tripStore = TripStore();
