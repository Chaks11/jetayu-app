import 'package:flutter/foundation.dart';

import '../models/trip.dart';

/// Holds all trips and tells listening screens when something changes.
/// Every screen that shows trips rebuilds automatically after an edit.
class TripStore extends ChangeNotifier {
  final List<Trip> _trips = [];
  int _nextId = 0;
  String? _selectedId;

  List<Trip> get trips => List.unmodifiable(_trips);

  /// The trip that Explore, Deals and Essentials are showing.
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

  Trip add(String destination) {
    final trip = Trip(id: '${_nextId++}', destination: destination);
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

  void addActivity(Trip trip, int dayIndex, String activity) {
    trip.activities.putIfAbsent(dayIndex, () => []).add(activity);
    notifyListeners();
  }

  void removeActivity(Trip trip, int dayIndex, int activityIndex) {
    trip.activities[dayIndex]?.removeAt(activityIndex);
    notifyListeners();
  }
}

/// One shared store for the whole app.
final tripStore = TripStore();
