/// Flights and rental cars (Duffel), as the app uses them.

double _d(Object? v) =>
    v is num ? v.toDouble() : (v is String ? double.tryParse(v) ?? 0 : 0);

/// "PT4H5M" -> 245 minutes.
int? isoDurationMinutes(String? iso) {
  if (iso == null) return null;
  final m = RegExp(r'P(?:(\d+)D)?T?(?:(\d+)H)?(?:(\d+)M)?').firstMatch(iso);
  if (m == null) return null;
  final days = int.tryParse(m.group(1) ?? '') ?? 0;
  final hours = int.tryParse(m.group(2) ?? '') ?? 0;
  final minutes = int.tryParse(m.group(3) ?? '') ?? 0;
  return days * 1440 + hours * 60 + minutes;
}

/// An airport or city for the flight search boxes.
class FlightPlace {
  const FlightPlace({
    required this.code,
    required this.name,
    this.type,
    this.cityName,
    this.countryCode,
  });

  /// IATA code, e.g. "ATL".
  final String code;
  final String name;

  /// "airport" or "city" (a city covers all its airports).
  final String? type;
  final String? cityName;
  final String? countryCode;

  String get label => type == 'city'
      ? '$name (all airports) · $code'
      : '$name${cityName != null && cityName != name ? ', $cityName' : ''} · $code';

  factory FlightPlace.fromJson(Map<String, dynamic> j) => FlightPlace(
        code: j['code'] as String,
        name: j['name'] as String? ?? j['code'] as String,
        type: j['type'] as String?,
        cityName: j['cityName'] as String?,
        countryCode: j['countryCode'] as String?,
      );
}

class FlightSegment {
  const FlightSegment({
    required this.from,
    required this.to,
    this.departAt,
    this.arriveAt,
    this.carrier,
    this.flightNumber,
  });

  final String from;
  final String to;

  /// Local times at each airport.
  final DateTime? departAt;
  final DateTime? arriveAt;
  final String? carrier;
  final String? flightNumber;

  factory FlightSegment.fromJson(Map<String, dynamic> j) => FlightSegment(
        from: j['from'] as String? ?? '',
        to: j['to'] as String? ?? '',
        departAt: DateTime.tryParse(j['departAt'] as String? ?? ''),
        arriveAt: DateTime.tryParse(j['arriveAt'] as String? ?? ''),
        carrier: j['carrier'] as String?,
        flightNumber: j['flightNumber'] as String?,
      );
}

/// One direction of a trip (outbound or return).
class FlightSlice {
  const FlightSlice({
    required this.from,
    required this.to,
    required this.segments,
    this.durationMinutes,
    this.fareBrand,
  });

  final String from;
  final String to;
  final List<FlightSegment> segments;
  final int? durationMinutes;
  final String? fareBrand;

  int get stops => segments.length - 1;
  DateTime? get departAt => segments.isEmpty ? null : segments.first.departAt;
  DateTime? get arriveAt => segments.isEmpty ? null : segments.last.arriveAt;

  factory FlightSlice.fromJson(Map<String, dynamic> j) {
    final segs = j['segments'];
    return FlightSlice(
      from: j['from'] as String? ?? '',
      to: j['to'] as String? ?? '',
      durationMinutes: isoDurationMinutes(j['duration'] as String?),
      fareBrand: j['fareBrand'] as String?,
      segments: segs is List
          ? [for (final s in segs) if (s is Map<String, dynamic>) FlightSegment.fromJson(s)]
          : const [],
    );
  }
}

/// A change or refund rule on a fare.
class FareRule {
  const FareRule({required this.allowed, this.penalty, this.currency});
  final bool allowed;
  final double? penalty;
  final String? currency;

  static FareRule? fromJson(Object? j) {
    if (j is! Map<String, dynamic>) return null;
    final penalty = j['penaltyAmount'];
    return FareRule(
      allowed: j['allowed'] as bool? ?? false,
      penalty: penalty == null ? null : _d(penalty),
      currency: j['penaltyCurrency'] as String?,
    );
  }
}

class FlightOffer {
  const FlightOffer({
    required this.id,
    required this.total,
    required this.currency,
    required this.slices,
    this.airline,
    this.logo,
    this.refund,
    this.change,
  });

  final String id;

  /// For all travelers, taxes included.
  final double total;
  final String currency;
  final List<FlightSlice> slices;
  final String? airline;
  final String? logo;
  final FareRule? refund;
  final FareRule? change;

  int get totalMinutes =>
      slices.fold(0, (sum, s) => sum + (s.durationMinutes ?? 0));

  factory FlightOffer.fromJson(Map<String, dynamic> j) {
    final slices = j['slices'];
    return FlightOffer(
      id: j['id'] as String,
      total: _d(j['total']),
      currency: j['currency'] as String? ?? 'USD',
      airline: j['airline'] as String?,
      logo: j['logo'] as String?,
      refund: FareRule.fromJson(j['refund']),
      change: FareRule.fromJson(j['change']),
      slices: slices is List
          ? [for (final s in slices) if (s is Map<String, dynamic>) FlightSlice.fromJson(s)]
          : const [],
    );
  }
}

class FlightSearchResult {
  const FlightSearchResult({
    required this.offers,
    required this.passengerIds,
    required this.testMode,
  });
  final List<FlightOffer> offers;

  /// Duffel's ids for the travelers in this search; booking needs them.
  final List<String> passengerIds;
  final bool testMode;
}

/// A flight booked in jetayu, saved on the trip.
class FlightBooking {
  FlightBooking({
    required this.orderId,
    required this.total,
    required this.currency,
    required this.slices,
    this.bookingReference,
    this.airline,
    this.testMode = false,
    this.cancelled = false,
  });

  final String orderId;

  /// The airline confirmation code (PNR), e.g. "ABC123".
  final String? bookingReference;
  final double total;
  final String currency;
  final List<FlightSlice> slices;
  final String? airline;
  final bool testMode;
  bool cancelled;

  String get route => slices.isEmpty
      ? 'Flight'
      : slices.length == 2 && slices.first.from == slices.last.to
          ? '${slices.first.from} ⇄ ${slices.first.to}'
          : slices.map((s) => '${s.from}→${s.to}').join(', ');

  factory FlightBooking.fromJson(Map<String, dynamic> j) {
    final slices = j['slices'];
    return FlightBooking(
      orderId: j['orderId'] as String,
      bookingReference: j['bookingReference'] as String?,
      total: _d(j['total']),
      currency: j['currency'] as String? ?? 'USD',
      airline: j['airline'] as String?,
      testMode: j['testMode'] as bool? ?? false,
      slices: slices is List
          ? [for (final s in slices) if (s is Map<String, dynamic>) FlightSlice.fromJson(s)]
          : const [],
    );
  }
}

/// A rental car offer.
class CarRate {
  const CarRate({
    required this.rateId,
    required this.total,
    required this.currency,
    this.paymentType,
    this.mileage,
    this.supplier,
    this.supplierLogo,
    this.carName,
    this.category,
    this.transmission,
    this.seats,
    this.bags,
    this.image,
    this.pickupName,
    this.pickupAccess,
  });

  final String rateId;
  final double total;
  final String currency;

  /// "postpaid" (pay at pickup), "prepaid" or "guarantee".
  final String? paymentType;
  final String? mileage;
  final String? supplier;
  final String? supplierLogo;
  final String? carName;
  final String? category;
  final String? transmission;
  final int? seats;
  final int? bags;
  final String? image;
  final String? pickupName;

  /// "in_terminal", "shuttle", "meet_and_greet", "call_for_pickup".
  final String? pickupAccess;

  /// Only these can be booked in jetayu (nothing is paid in the app).
  bool get payAtPickup => paymentType == 'postpaid';

  factory CarRate.fromJson(Map<String, dynamic> j) => CarRate(
        rateId: j['rateId'] as String? ?? j['bookingId'] as String? ?? '',
        total: _d(j['total']),
        currency: j['currency'] as String? ?? 'USD',
        paymentType: j['paymentType'] as String?,
        mileage: j['mileage'] as String?,
        supplier: j['supplier'] as String?,
        supplierLogo: j['supplierLogo'] as String?,
        carName: j['carName'] as String?,
        category: j['category'] as String?,
        transmission: j['transmission'] as String?,
        seats: (j['seats'] as num?)?.toInt(),
        bags: (j['bags'] as num?)?.toInt(),
        image: j['image'] as String?,
        pickupName: j['pickupName'] as String?,
        pickupAccess: j['pickupAccess'] as String?,
      );
}

/// A rental car booked in jetayu, saved on the trip.
class CarBooking {
  CarBooking({
    required this.bookingId,
    required this.rate,
    this.reference,
    this.pickupDate,
    this.pickupTime,
    this.dropoffDate,
    this.dropoffTime,
    this.testMode = false,
    this.cancelled = false,
  });

  final String bookingId;
  final CarRate rate;

  /// The rental company's reference.
  final String? reference;
  final String? pickupDate;
  final String? pickupTime;
  final String? dropoffDate;
  final String? dropoffTime;
  final bool testMode;
  bool cancelled;

  factory CarBooking.fromJson(Map<String, dynamic> j, CarRate fallback) => CarBooking(
        bookingId: j['bookingId'] as String,
        rate: CarRate(
          rateId: fallback.rateId,
          total: j['total'] == null ? fallback.total : _d(j['total']),
          currency: j['currency'] as String? ?? fallback.currency,
          paymentType: j['paymentType'] as String? ?? fallback.paymentType,
          mileage: fallback.mileage,
          supplier: j['supplier'] as String? ?? fallback.supplier,
          supplierLogo: fallback.supplierLogo,
          carName: j['carName'] as String? ?? fallback.carName,
          category: fallback.category,
          transmission: fallback.transmission,
          seats: fallback.seats,
          bags: fallback.bags,
          image: fallback.image,
          pickupName: fallback.pickupName,
          pickupAccess: fallback.pickupAccess,
        ),
        reference: j['reference'] as String?,
        pickupDate: j['pickupDate'] as String?,
        pickupTime: j['pickupTime'] as String?,
        dropoffDate: j['dropoffDate'] as String?,
        dropoffTime: j['dropoffTime'] as String?,
        testMode: j['testMode'] as bool? ?? false,
      );
}
