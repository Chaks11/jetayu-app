import 'package:flutter/material.dart';

/// Kinds of places the backend can search for (GET /api/places?category=...).
enum PlaceCategory {
  attractions('attractions', 'Attractions', Icons.attractions),
  food('food', 'Food', Icons.restaurant_outlined),
  culture('culture', 'Culture', Icons.museum_outlined),
  outdoors('outdoors', 'Outdoors', Icons.park_outlined),
  nightlife('nightlife', 'Nightlife', Icons.nightlife_outlined);

  const PlaceCategory(this.apiValue, this.label, this.icon);

  /// Value sent to the backend.
  final String apiValue;
  final String label;
  final IconData icon;

  /// Nightlife has no kids' version.
  bool supports(Audience audience) =>
      !(this == PlaceCategory.nightlife && audience == Audience.kids);
}

/// Who the suggestions are for (GET /api/places?audience=...).
enum Audience {
  all('all', 'Everyone'),
  kids('kids', 'Kids'),
  adults('adults', 'Adults'),
  seniors('seniors', 'Seniors');

  const Audience(this.apiValue, this.label);
  final String apiValue;
  final String label;
}

/// Cuisines offered as quick filters for Food. Null value means any cuisine.
const List<(String?, String)> cuisineChoices = [
  (null, 'Any'),
  ('american', 'American'),
  ('bbq', 'BBQ'),
  ('chinese', 'Chinese'),
  ('indian', 'Indian'),
  ('italian', 'Italian'),
  ('japanese', 'Japanese'),
  ('mediterranean', 'Mediterranean'),
  ('mexican', 'Mexican'),
  ('seafood', 'Seafood'),
  ('thai', 'Thai'),
  ('vegetarian', 'Vegetarian'),
];

/// A place returned by the jetayu backend (Google Places data).
///
/// Google's terms don't allow storing this content, so places live only in
/// memory while the app is open. Never write them to disk.
class Place {
  const Place({
    required this.id,
    required this.name,
    this.type,
    this.address,
    this.latitude,
    this.longitude,
    this.rating,
    this.ratingCount,
    this.priceLevel,
    this.openNow,
    this.hours = const [],
    this.website,
    this.mapsUrl,
    this.photo,
  });

  final String id;
  final String name;

  /// e.g. "Aquarium", "Italian restaurant"
  final String? type;

  /// Short address, e.g. "225 Baker St NW, Atlanta"
  final String? address;
  final double? latitude;
  final double? longitude;

  /// Google rating out of 5, and how many people rated.
  final double? rating;
  final int? ratingCount;

  /// "$", "$$", "$$$", "$$$$", "Free" or null.
  final String? priceLevel;

  /// Null when Google doesn't know.
  final bool? openNow;

  /// e.g. ["Monday: 9:00 AM – 5:00 PM", ...]
  final List<String> hours;
  final String? website;
  final String? mapsUrl;
  final PlacePhotoRef? photo;

  factory Place.fromJson(Map<String, dynamic> json) {
    final photoJson = json['photo'];
    final hoursJson = json['hours'];
    return Place(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Unnamed place',
      type: json['type'] as String?,
      address: json['address'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      rating: (json['rating'] as num?)?.toDouble(),
      ratingCount: (json['ratingCount'] as num?)?.toInt(),
      priceLevel: json['priceLevel'] as String?,
      openNow: json['openNow'] as bool?,
      hours: hoursJson is List
          ? [for (final h in hoursJson) if (h is String) h]
          : const [],
      website: json['website'] as String?,
      mapsUrl: json['mapsUrl'] as String?,
      photo: photoJson is Map<String, dynamic>
          ? PlacePhotoRef.fromJson(photoJson)
          : null,
    );
  }
}

/// A reference to a Google photo. The image itself is fetched separately
/// through the backend, one billed request per photo.
class PlacePhotoRef {
  const PlacePhotoRef({required this.name, this.credits = const []});

  /// e.g. "places/ChIJ.../photos/Aa-ng..."
  final String name;

  /// Photographers who must be credited wherever the photo is shown.
  final List<PhotoCredit> credits;

  factory PlacePhotoRef.fromJson(Map<String, dynamic> json) {
    final creditsJson = json['attributions'];
    return PlacePhotoRef(
      name: json['name'] as String? ?? '',
      credits: creditsJson is List
          ? [
              for (final c in creditsJson)
                if (c is Map<String, dynamic>) PhotoCredit.fromJson(c),
            ]
          : const [],
    );
  }
}

class PhotoCredit {
  const PhotoCredit({this.name, this.url});

  final String? name;
  final String? url;

  factory PhotoCredit.fromJson(Map<String, dynamic> json) => PhotoCredit(
        name: json['name'] as String?,
        url: json['url'] as String?,
      );
}
