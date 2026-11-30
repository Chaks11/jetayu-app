import 'package:flutter/material.dart';

import 'place.dart';

/// What kind of trip it is. Shapes destination ideas in Plan and what
/// Explore suggests first.
enum TripType {
  all('all', 'All', 'trip', Icons.travel_explore, PlaceCategory.attractions),
  beaches('beaches', 'Beaches', 'beach trip', Icons.beach_access_outlined,
      PlaceCategory.outdoors),
  hills('hills', 'Hill stations', 'mountain getaway', Icons.landscape_outlined,
      PlaceCategory.outdoors),
  trekking('trekking', 'Trekking', 'trekking trip', Icons.hiking,
      PlaceCategory.outdoors),
  holy('holy', 'Holy places', 'pilgrimage', Icons.account_balance_outlined,
      PlaceCategory.culture),
  nightlife('nightlife', 'Nightlife', 'nights out', Icons.nightlife_outlined,
      PlaceCategory.nightlife),
  wildlife('wildlife', 'Wildlife', 'wildlife trip', Icons.pets_outlined,
      PlaceCategory.outdoors);

  const TripType(this.apiValue, this.label, this.tripNoun, this.icon, this.placeCategory);

  /// Value sent to the backend.
  final String apiValue;
  final String label;

  /// For headings: "For your beach trip".
  final String tripNoun;
  final IconData icon;

  /// Which places category these suggestions behave like (for typical
  /// visit length and cost estimates).
  final PlaceCategory placeCategory;

  /// What Explore's themed section is called.
  String get exploreHeading => switch (this) {
        TripType.beaches => 'Beaches nearby',
        TripType.hills => 'Scenic views and overlooks',
        TripType.trekking => 'Hiking trails',
        TripType.holy => 'Temples, churches and places of worship',
        TripType.nightlife => 'Nightlife hot spots',
        TripType.wildlife => 'Wildlife and nature',
        TripType.all => 'Top attractions',
      };
}

/// How far the user is willing to go, for destination ideas.
enum TripRange {
  drive4('drive4', 'Weekend drive', 'Up to ~4 h by car'),
  drive8('drive8', 'Road trip', 'Up to ~8 h by car'),
  fly('fly', 'Fly anywhere', 'No distance limit');

  const TripRange(this.apiValue, this.label, this.hint);
  final String apiValue;
  final String label;
  final String hint;

  bool get needsHome => this != TripRange.fly;
}
