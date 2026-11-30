import 'dart:math';

import 'package:flutter/material.dart';

import '../models/trip.dart';

// Sample content so the Explore and Essentials screens can be designed
// before the real APIs are connected. The same trip always gets the same
// sample results. Replace these functions with API calls later; the
// screens won't need to change.

enum ExploreCategory {
  events('Events', Icons.confirmation_number_outlined),
  food('Food', Icons.restaurant_outlined),
  outdoors('Outdoors', Icons.park_outlined),
  culture('Culture', Icons.museum_outlined),
  nightlife('Nightlife', Icons.nightlife_outlined);

  const ExploreCategory(this.label, this.icon);
  final String label;
  final IconData icon;
}

class ExploreItem {
  const ExploreItem({
    required this.title,
    required this.category,
    required this.place,
    required this.price,
    this.duration,
    this.startsAt,
  });

  final String title;
  final ExploreCategory category;
  final String place;
  final String price;

  /// For things to do, e.g. "2 hr".
  final String? duration;

  /// For events only.
  final DateTime? startsAt;

  bool get isEvent => startsAt != null;
}

enum CareType {
  hospital('Hospital', Icons.local_hospital_outlined),
  urgentCare('Urgent care', Icons.medical_services_outlined),
  pharmacy('Pharmacy', Icons.local_pharmacy_outlined);

  const CareType(this.label, this.icon);
  final String label;
  final IconData icon;
}

class CarePlace {
  const CarePlace({
    required this.name,
    required this.type,
    required this.distanceMiles,
    required this.hours,
  });

  final String name;
  final CareType type;
  final double distanceMiles;
  final String hours;
}

/// "Boston, MA" -> "Boston"
String cityNameOf(Trip trip) => trip.destination.split(',').first.trim();

int _seedFor(String s) {
  var h = 7;
  for (final c in s.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return h;
}

List<T> _pick<T>(List<T> items, int count, Random random) {
  final copy = [...items]..shuffle(random);
  return copy.take(count).toList();
}

typedef _EventTemplate = (String title, String place, int hour, int minute, String price);
typedef _ThingTemplate = (String title, ExploreCategory category, String place, String duration, String price);

const List<_EventTemplate> _eventTemplates = [
  ('Live jazz night', 'Riverside Lounge', 20, 0, r'$25'),
  ('Weekend farmers market', 'Old Town Square', 9, 0, 'Free'),
  ('Food truck festival', 'Harbor Park', 11, 0, 'Free entry'),
  ('Symphony under the stars', 'Waterfront Amphitheater', 19, 30, r'$40'),
  ('Local makers craft fair', 'Market Hall', 10, 0, 'Free'),
  ('Stand-up comedy showcase', 'Main Street Theater', 21, 0, r'$20'),
  ('Guided ghost walk', 'Visitor Center', 20, 30, r'$18'),
  ('Gallery night opening', 'Arts District', 18, 0, 'Free'),
  ('Baseball game', 'City Ballpark', 19, 5, r'$15'),
  ('Wine and cheese tasting', 'Cellar 21', 17, 0, r'$35'),
];

const List<_ThingTemplate> _thingTemplates = [
  ('{city} food walking tour', ExploreCategory.food, 'Downtown', '3 hr', r'$65'),
  ('Street food market', ExploreCategory.food, 'Central Market', '1–2 hr', r'$'),
  ('Classic local brunch spot', ExploreCategory.food, 'Old Town', '1 hr', r'$$'),
  ('Waterfront bike ride', ExploreCategory.outdoors, 'Waterfront path', '2 hr', r'$20 rental'),
  ('Sunrise viewpoint hike', ExploreCategory.outdoors, 'Lookout Trail', '2–3 hr', 'Free'),
  ('Botanical garden', ExploreCategory.outdoors, '{city} Botanical Garden', '1–2 hr', r'$12'),
  ('{city} history museum', ExploreCategory.culture, 'Museum District', '2 hr', r'$18'),
  ('Old town walking tour', ExploreCategory.culture, 'Old Town', '2 hr', r'$25'),
  ('Architecture boat tour', ExploreCategory.culture, 'City Pier', '75 min', r'$45'),
  ('Rooftop bar with a view', ExploreCategory.nightlife, 'Skyline Hotel', '2 hr', r'$$'),
  ('Live music pub crawl', ExploreCategory.nightlife, 'Entertainment District', '3 hr', r'$30'),
];

/// Events during the trip (or the next two weeks if dates aren't set),
/// followed by things to do.
List<ExploreItem> exploreItemsFor(Trip trip) {
  final city = cityNameOf(trip);
  final random = Random(_seedFor(trip.destination));
  final today = DateUtils.dateOnly(DateTime.now());
  final dayCount = trip.hasDates ? trip.dayCount : 14;

  DateTime dayAt(int i) => trip.hasDates
      ? trip.dayDate(i)
      : DateTime(today.year, today.month, today.day + i);

  final events = <ExploreItem>[
    for (final (title, place, hour, minute, price)
        in _pick(_eventTemplates, 5, random))
      () {
        final day = dayAt(random.nextInt(dayCount));
        return ExploreItem(
          title: title,
          category: ExploreCategory.events,
          place: place,
          price: price,
          startsAt: DateTime(day.year, day.month, day.day, hour, minute),
        );
      }(),
  ]..sort((a, b) => a.startsAt!.compareTo(b.startsAt!));

  final things = [
    for (final (title, category, place, duration, price)
        in _pick(_thingTemplates, 7, random))
      ExploreItem(
        title: title.replaceAll('{city}', city),
        category: category,
        place: place.replaceAll('{city}', city),
        price: price,
        duration: duration,
      ),
  ];

  return [...events, ...things];
}

/// Hospitals, urgent care and pharmacies, nearest first.
List<CarePlace> carePlacesFor(Trip trip) {
  final city = cityNameOf(trip);
  final random = Random(_seedFor('care ${trip.destination}'));
  double miles() => (random.nextInt(45) + 3) / 10; // 0.3 to 4.7 mi

  return [
    CarePlace(
      name: '$city General Hospital',
      type: CareType.hospital,
      distanceMiles: miles(),
      hours: 'Open 24 hours, emergency room',
    ),
    CarePlace(
      name: "St. Mary's Medical Center",
      type: CareType.hospital,
      distanceMiles: miles(),
      hours: 'Open 24 hours, emergency room',
    ),
    CarePlace(
      name: 'Northside Urgent Care',
      type: CareType.urgentCare,
      distanceMiles: miles(),
      hours: 'Open until 9 PM',
    ),
    CarePlace(
      name: 'Downtown Walk-in Clinic',
      type: CareType.urgentCare,
      distanceMiles: miles(),
      hours: 'Open until 7 PM',
    ),
    CarePlace(
      name: 'Main Street Pharmacy',
      type: CareType.pharmacy,
      distanceMiles: miles(),
      hours: 'Open until 10 PM',
    ),
    CarePlace(
      name: 'CityCare Pharmacy',
      type: CareType.pharmacy,
      distanceMiles: miles(),
      hours: 'Open 24 hours',
    ),
    CarePlace(
      name: 'Central Drugstore',
      type: CareType.pharmacy,
      distanceMiles: miles(),
      hours: 'Open until 8 PM',
    ),
  ]..sort((a, b) => a.distanceMiles.compareTo(b.distanceMiles));
}
