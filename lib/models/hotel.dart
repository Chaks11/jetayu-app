/// A hotel from GET /api/hotels (Google Hotels data via SerpApi).
class Hotel {
  const Hotel({
    required this.name,
    this.propertyToken,
    this.type,
    this.description,
    this.website,
    this.latitude,
    this.longitude,
    this.hotelClass,
    this.rating,
    this.reviews,
    this.pricePerNight,
    this.priceTotal,
    this.currency = 'USD',
    this.amenities = const [],
    this.imageUrl,
    this.checkInTime,
    this.checkOutTime,
    this.prices = const [],
  });

  final String name;

  /// Pass to GET /api/hotels/rates to compare prices across sites.
  final String? propertyToken;

  /// "hotel" or "vacation rental".
  final String? type;
  final String? description;
  final String? website;
  final double? latitude;
  final double? longitude;

  /// Stars, 1-5.
  final int? hotelClass;
  final double? rating;
  final int? reviews;

  /// Lowest price found across sites, per night and for the whole stay,
  /// including taxes and fees when the site reports them.
  final double? pricePerNight;
  final double? priceTotal;
  final String currency;
  final List<String> amenities;
  final String? imageUrl;
  final String? checkInTime;
  final String? checkOutTime;

  /// A preview of prices by site from the search. The full list, with
  /// booking links, comes from the rates call.
  final List<HotelRate> prices;

  factory Hotel.fromJson(Map<String, dynamic> json) {
    final amenitiesJson = json['amenities'];
    final pricesJson = json['prices'];
    return Hotel(
      name: json['name'] as String? ?? 'Unnamed hotel',
      propertyToken: json['propertyToken'] as String?,
      type: json['type'] as String?,
      description: json['description'] as String?,
      website: json['website'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      hotelClass: (json['hotelClass'] as num?)?.toInt(),
      rating: (json['rating'] as num?)?.toDouble(),
      reviews: (json['reviews'] as num?)?.toInt(),
      pricePerNight: (json['pricePerNight'] as num?)?.toDouble(),
      priceTotal: (json['priceTotal'] as num?)?.toDouble(),
      currency: json['currency'] as String? ?? 'USD',
      amenities: amenitiesJson is List
          ? [for (final a in amenitiesJson) if (a is String) a]
          : const [],
      imageUrl: json['image'] as String?,
      checkInTime: json['checkInTime'] as String?,
      checkOutTime: json['checkOutTime'] as String?,
      prices: pricesJson is List
          ? [
              for (final p in pricesJson)
                if (p is Map<String, dynamic>) HotelRate.fromJson(p),
            ]
          : const [],
    );
  }
}

/// One site's price for a hotel, e.g. Booking.com at $189 a night.
class HotelRate {
  const HotelRate({
    required this.source,
    this.link,
    this.logo,
    this.official = false,
    this.freeCancellation,
    this.pricePerNight,
    this.priceTotal,
    this.beforeTaxesPerNight,
    this.remarks = const [],
  });

  /// Site name, e.g. "Booking.com", "Expedia", or the hotel's own site.
  final String source;

  /// Where to book. Opens the site in the browser.
  final String? link;
  final String? logo;

  /// The hotel's own website (booking direct).
  final bool official;

  /// Null when the site didn't say.
  final bool? freeCancellation;
  final double? pricePerNight;
  final double? priceTotal;
  final double? beforeTaxesPerNight;
  final List<String> remarks;

  /// What to compare rates by: the whole stay when known, else per night.
  double? get compareValue => priceTotal ?? pricePerNight;

  factory HotelRate.fromJson(Map<String, dynamic> json) {
    final remarksJson = json['remarks'];
    return HotelRate(
      source: json['source'] as String? ?? 'Unknown site',
      link: json['link'] as String?,
      logo: json['logo'] as String?,
      official: json['official'] as bool? ?? false,
      freeCancellation: json['freeCancellation'] as bool?,
      pricePerNight: (json['pricePerNight'] as num?)?.toDouble(),
      priceTotal: (json['priceTotal'] as num?)?.toDouble(),
      beforeTaxesPerNight: (json['beforeTaxesPerNight'] as num?)?.toDouble(),
      remarks: remarksJson is List
          ? [for (final r in remarksJson) if (r is String) r]
          : const [],
    );
  }
}

/// All prices for one hotel, from GET /api/hotels/rates.
class HotelRates {
  const HotelRates({required this.rates, this.website, this.currency = 'USD'});

  /// Cheapest first.
  final List<HotelRate> rates;
  final String? website;
  final String currency;

  HotelRate? get cheapest => rates.isEmpty ? null : rates.first;

  HotelRate? get official {
    for (final r in rates) {
      if (r.official) return r;
    }
    return null;
  }
}

/// The hotel saved on a trip. When it was booked in jetayu, the booking
/// fields are filled in.
class HotelStay {
  const HotelStay({
    required this.name,
    this.latitude,
    this.longitude,
    this.pricePerNight,
    this.priceTotal,
    this.currency = 'USD',
    this.source,
    this.link,
    this.hotelId,
    this.bookingId,
    this.confirmationCode,
    this.bookingStatus,
    this.roomName,
    this.refundable = false,
    this.freeCancellationUntil,
    this.testBooking = false,
  });

  final String name;
  final double? latitude;
  final double? longitude;
  final double? pricePerNight;
  final double? priceTotal;
  final String currency;

  /// Where the user chose to book, e.g. "Expedia" or "jetayu".
  final String? source;
  final String? link;

  /// LiteAPI hotel id, for stays found through jetayu booking.
  final String? hotelId;

  /// Set when booked inside jetayu.
  final String? bookingId;
  final String? confirmationCode;

  /// e.g. "CONFIRMED", "CANCELLED".
  final String? bookingStatus;
  final String? roomName;
  final bool refundable;
  final DateTime? freeCancellationUntil;

  /// Booked with a sandbox key: not a real reservation.
  final bool testBooking;

  bool get isBooked => bookingId != null;
  bool get isCancelled => bookingStatus?.toUpperCase() == 'CANCELLED';

  /// Free cancellation is still possible.
  bool get canCancelFree =>
      isBooked &&
      !isCancelled &&
      refundable &&
      (freeCancellationUntil == null ||
          DateTime.now().isBefore(freeCancellationUntil!));

  HotelStay withStatus(String status) => HotelStay(
        name: name,
        latitude: latitude,
        longitude: longitude,
        pricePerNight: pricePerNight,
        priceTotal: priceTotal,
        currency: currency,
        source: source,
        link: link,
        hotelId: hotelId,
        bookingId: bookingId,
        confirmationCode: confirmationCode,
        bookingStatus: status,
        roomName: roomName,
        refundable: refundable,
        freeCancellationUntil: freeCancellationUntil,
        testBooking: testBooking,
      );
}
