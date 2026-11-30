/// Bookable hotels from the jetayu backend's /api/stays (LiteAPI).

double? _d(Object? v) => (v as num?)?.toDouble();

List<String> _strings(Object? v) =>
    v is List ? [for (final s in v) if (s is String) s] : const [];

/// "2026-11-20 12:00:00" or ISO -> DateTime (local wall time as given).
DateTime? _date(Object? v) =>
    v is String ? DateTime.tryParse(v.replaceFirst(' ', 'T')) : null;

/// A hotel in search results, with its cheapest available room.
class StayHotel {
  const StayHotel({
    required this.id,
    required this.name,
    this.address,
    this.latitude,
    this.longitude,
    this.stars,
    this.rating,
    this.reviewCount,
    this.imageUrl,
    this.priceTotal,
    this.pricePerNight,
    this.currency = 'USD',
    this.refundable = false,
    this.roomName,
    this.boardName,
    this.otherSites,
    this.publicPrice,
    this.memberOnly = false,
    this.plusPrice,
    this.regularPrice,
    this.plusApplied = false,
  });

  /// What a jetayu+ member would pay (shown to signed-in non-members).
  final double? plusPrice;

  /// For members: what non-members pay (their price is already jetayu+).
  final double? regularPrice;

  /// The price shown is the jetayu+ member price.
  final bool plusApplied;

  final String id;
  final String name;
  final String? address;
  final double? latitude;
  final double? longitude;
  final double? stars;

  /// Guest rating out of 10.
  final double? rating;
  final int? reviewCount;
  final String? imageUrl;

  /// Cheapest room for the whole stay (all rooms), and per night.
  final double? priceTotal;
  final double? pricePerNight;
  final String currency;

  /// Whether that cheapest room can be cancelled for free.
  final bool refundable;
  final String? roomName;
  final String? boardName;

  /// The best price for the same stay on other booking sites, when the
  /// hotel could be matched on Google Hotels.
  final OtherSitesPrice? otherSites;

  /// The hotel's public price for the stay when jetayu's member price is
  /// lower (LiteAPI's suggested selling price).
  final double? publicPrice;

  /// True when the caller isn't signed in and sees the public price: a
  /// lower member price is available after signing in.
  final bool memberOnly;

  /// Member savings against the public price, if any.
  double? get memberSavings =>
      (publicPrice != null && priceTotal != null && publicPrice! > priceTotal!)
          ? publicPrice! - priceTotal!
          : null;

  factory StayHotel.fromJson(Map<String, dynamic> j) => StayHotel(
        id: j['id'] as String,
        name: j['name'] as String? ?? 'Unnamed hotel',
        address: j['address'] as String?,
        latitude: _d(j['latitude']),
        longitude: _d(j['longitude']),
        stars: _d(j['stars']),
        rating: _d(j['rating']),
        reviewCount: (j['reviewCount'] as num?)?.toInt(),
        imageUrl: j['image'] as String?,
        priceTotal: _d(j['priceTotal']),
        pricePerNight: _d(j['pricePerNight']),
        currency: j['currency'] as String? ?? 'USD',
        refundable: j['refundable'] as bool? ?? false,
        roomName: j['roomName'] as String?,
        boardName: j['boardName'] as String?,
        otherSites: j['otherSites'] is Map<String, dynamic>
            ? OtherSitesPrice.fromJson(j['otherSites'] as Map<String, dynamic>)
            : null,
        publicPrice: _d(j['publicPrice']),
        memberOnly: j['memberOnly'] as bool? ?? false,
        plusPrice: _d(j['plusPrice']),
        regularPrice: _d(j['regularPrice']),
        plusApplied: j['plusApplied'] as bool? ?? false,
      );
}

/// Lowest price for a hotel on other sites (Google Hotels data).
class OtherSitesPrice {
  const OtherSitesPrice({
    required this.total,
    required this.source,
    this.perNight,
    this.propertyToken,
    this.name,
  });

  final double total;
  final double? perNight;

  /// The cheapest site, e.g. "Expedia".
  final String source;

  /// Opens the full comparison of every site for this hotel.
  final String? propertyToken;

  /// The hotel's name on Google Hotels.
  final String? name;

  factory OtherSitesPrice.fromJson(Map<String, dynamic> j) => OtherSitesPrice(
        total: _d(j['total']) ?? 0,
        perNight: _d(j['perNight']),
        source: j['source'] as String? ?? 'another site',
        propertyToken: j['propertyToken'] as String?,
        name: j['name'] as String?,
      );
}

class StaysPage {
  const StaysPage({
    required this.hotels,
    required this.rooms,
    required this.sandbox,
    this.compared = false,
  });

  final List<StayHotel> hotels;

  /// True when prices were compared with other sites.
  final bool compared;

  /// Rooms per booking (large groups are split across rooms).
  final int rooms;

  /// True when the backend uses a LiteAPI sandbox key: bookings are tests.
  final bool sandbox;
}

/// One bookable room option at a hotel.
class StayOffer {
  const StayOffer({
    required this.offerId,
    required this.roomName,
    this.boardName,
    this.maxOccupancy,
    this.rooms = 1,
    this.priceTotal,
    this.pricePerNight,
    this.payAtHotel,
    this.currency = 'USD',
    this.refundable = false,
    this.freeCancellationUntil,
    this.publicPrice,
    this.memberOnly = false,
    this.priceMatched = false,
    this.plusPrice,
    this.regularPrice,
    this.plusApplied = false,
  });

  /// See StayHotel.
  final double? plusPrice;
  final double? regularPrice;
  final bool plusApplied;

  /// Pass to prebook. Offers expire after a while; reload rooms if so.
  final String offerId;
  final String roomName;

  /// e.g. "Room Only", "Breakfast Included".
  final String? boardName;
  final int? maxOccupancy;
  final int rooms;
  final double? priceTotal;
  final double? pricePerNight;

  /// Taxes or fees charged by the hotel at check-in, not in the price.
  final double? payAtHotel;
  final String currency;
  final bool refundable;
  final DateTime? freeCancellationUntil;

  /// The public price when the member price is lower (see StayHotel).
  final double? publicPrice;
  final bool memberOnly;

  /// jetayu lowered its commission to match a cheaper site.
  final bool priceMatched;

  double? get memberSavings =>
      (publicPrice != null && priceTotal != null && publicPrice! > priceTotal!)
          ? publicPrice! - priceTotal!
          : null;

  factory StayOffer.fromJson(Map<String, dynamic> j) => StayOffer(
        offerId: j['offerId'] as String,
        roomName: j['roomName'] as String? ?? 'Room',
        boardName: j['boardName'] as String?,
        maxOccupancy: (j['maxOccupancy'] as num?)?.toInt(),
        rooms: (j['rooms'] as num?)?.toInt() ?? 1,
        priceTotal: _d(j['priceTotal']),
        pricePerNight: _d(j['pricePerNight']),
        payAtHotel: _d(j['payAtHotel']),
        currency: j['currency'] as String? ?? 'USD',
        refundable: j['refundable'] as bool? ?? false,
        freeCancellationUntil: _date(j['freeCancellationUntil']),
        publicPrice: _d(j['publicPrice']),
        memberOnly: j['memberOnly'] as bool? ?? false,
        priceMatched: j['priceMatched'] as bool? ?? false,
        plusPrice: _d(j['plusPrice']),
        regularPrice: _d(j['regularPrice']),
        plusApplied: j['plusApplied'] as bool? ?? false,
      );
}

/// Hotel details plus every room offer, from /api/stays/rooms.
class StayRooms {
  const StayRooms({
    required this.offers,
    required this.sandbox,
    this.name,
    this.description,
    this.address,
    this.latitude,
    this.longitude,
    this.stars,
    this.checkInTime,
    this.checkOutTime,
    this.images = const [],
    this.facilities = const [],
    this.priceMatched = false,
  });

  final List<StayOffer> offers;

  /// Prices were lowered to match another site.
  final bool priceMatched;
  final bool sandbox;
  final String? name;
  final String? description;
  final String? address;
  final double? latitude;
  final double? longitude;
  final double? stars;
  final String? checkInTime;
  final String? checkOutTime;
  final List<String> images;
  final List<String> facilities;

  factory StayRooms.fromJson(Map<String, dynamic> j) {
    final hotel = j['hotel'] as Map<String, dynamic>? ?? const {};
    final offers = j['offers'];
    return StayRooms(
      offers: offers is List
          ? [
              for (final o in offers)
                if (o is Map<String, dynamic>) StayOffer.fromJson(o),
            ]
          : const [],
      sandbox: j['sandbox'] as bool? ?? false,
      name: hotel['name'] as String?,
      description: hotel['description'] as String?,
      address: hotel['address'] as String?,
      latitude: _d(hotel['latitude']),
      longitude: _d(hotel['longitude']),
      stars: _d(hotel['stars']),
      checkInTime: hotel['checkInTime'] as String?,
      checkOutTime: hotel['checkOutTime'] as String?,
      images: _strings(hotel['images']),
      facilities: _strings(hotel['facilities']),
      priceMatched: j['priceMatched'] as bool? ?? false,
    );
  }
}

/// A room held at a confirmed price, ready to book.
class StayPrebook {
  const StayPrebook({
    required this.prebookId,
    required this.priceTotal,
    required this.currency,
    this.priceChangePercent = 0,
    this.cancellationChanged = false,
    this.boardChanged = false,
    this.refundable = false,
    this.freeCancellationUntil,
    this.roomName,
    this.boardName,
    this.termsAndConditions,
    this.sandbox = false,
  });

  final String prebookId;
  final double priceTotal;
  final String currency;

  /// How much the price moved since search, in percent (+ is higher).
  final double priceChangePercent;
  final bool cancellationChanged;
  final bool boardChanged;
  final bool refundable;
  final DateTime? freeCancellationUntil;
  final String? roomName;
  final String? boardName;
  final String? termsAndConditions;
  final bool sandbox;

  factory StayPrebook.fromJson(Map<String, dynamic> j) => StayPrebook(
        prebookId: j['prebookId'] as String,
        priceTotal: _d(j['priceTotal']) ?? 0,
        currency: j['currency'] as String? ?? 'USD',
        priceChangePercent: _d(j['priceChangePercent']) ?? 0,
        cancellationChanged: j['cancellationChanged'] as bool? ?? false,
        boardChanged: j['boardChanged'] as bool? ?? false,
        refundable: j['refundable'] as bool? ?? false,
        freeCancellationUntil: _date(j['freeCancellationUntil']),
        roomName: j['roomName'] as String?,
        boardName: j['boardName'] as String?,
        termsAndConditions: j['termsAndConditions'] as String?,
        sandbox: j['sandbox'] as bool? ?? false,
      );
}

/// A confirmed booking.
class StayBooking {
  const StayBooking({
    required this.bookingId,
    this.status,
    this.confirmationCode,
    this.hotelName,
    this.roomName,
    this.priceTotal,
    this.currency = 'USD',
    this.refundable = false,
    this.freeCancellationUntil,
    this.sandbox = false,
  });

  final String bookingId;

  /// e.g. "CONFIRMED", "CANCELLED".
  final String? status;

  /// The hotel's own reference, if it has sent one yet.
  final String? confirmationCode;
  final String? hotelName;
  final String? roomName;
  final double? priceTotal;
  final String currency;
  final bool refundable;
  final DateTime? freeCancellationUntil;
  final bool sandbox;

  factory StayBooking.fromJson(Map<String, dynamic> j) => StayBooking(
        bookingId: j['bookingId'] as String,
        status: j['status'] as String?,
        confirmationCode: j['hotelConfirmationCode'] as String?,
        hotelName: j['hotelName'] as String?,
        roomName: j['roomName'] as String?,
        priceTotal: _d(j['priceTotal']),
        currency: j['currency'] as String? ?? 'USD',
        refundable: j['refundable'] as bool? ?? false,
        freeCancellationUntil: _date(j['freeCancellationUntil']),
        sandbox: j['sandbox'] as bool? ?? false,
      );
}

/// Result of cancelling a booking.
class StayCancellation {
  const StayCancellation({this.status, this.refundAmount, this.fee, this.currency});

  final String? status;
  final double? refundAmount;
  final double? fee;
  final String? currency;

  factory StayCancellation.fromJson(Map<String, dynamic> j) => StayCancellation(
        status: j['status'] as String?,
        refundAmount: _d(j['refundAmount']),
        fee: _d(j['cancellationFee']),
        currency: j['currency'] as String?,
      );
}

/// A checkout: the room held at a confirmed price, the secure payment page,
/// and (once paid) the booking. From /api/stays/checkout.
class StayCheckout {
  const StayCheckout({
    required this.sessionId,
    required this.status,
    required this.prebook,
    this.payUrl,
    this.message,
    this.booking,
    this.expiresAt,
  });

  final String sessionId;

  /// pending (waiting for payment), booking, booked, failed or expired.
  final String status;

  /// Price, room and cancellation terms as held for this checkout.
  final StayPrebook prebook;

  /// LiteAPI's payment form, opened in the browser. Null when the backend
  /// books sandbox tests without a payment page.
  final String? payUrl;
  final String? message;
  final StayBooking? booking;
  final DateTime? expiresAt;

  bool get booked => status == 'booked' && booking != null;
  bool get failed => status == 'failed' || status == 'expired';

  factory StayCheckout.fromJson(Map<String, dynamic> j) => StayCheckout(
        sessionId: j['sessionId'] as String,
        status: j['status'] as String? ?? 'pending',
        prebook: StayPrebook.fromJson({...j, 'prebookId': j['prebookId'] ?? ''}),
        payUrl: j['payUrl'] as String?,
        message: j['message'] as String?,
        booking: j['booking'] is Map<String, dynamic> &&
                (j['booking'] as Map<String, dynamic>)['bookingId'] is String
            ? StayBooking.fromJson(j['booking'] as Map<String, dynamic>)
            : null,
        expiresAt: j['expiresAt'] is String ? DateTime.tryParse(j['expiresAt'] as String) : null,
      );

  StayCheckout withPayUrl(String? url) => StayCheckout(
        sessionId: sessionId,
        status: status,
        prebook: prebook,
        payUrl: url ?? payUrl,
        message: message,
        booking: booking,
        expiresAt: expiresAt,
      );
}
