/// A live event returned by the jetayu backend (GET /api/events).
///
/// Dates and times are the venue's local wall-clock time, which is what a
/// traveler cares about ("8:00 PM in Atlanta"), so they are kept as plain
/// local DateTime values rather than converted from UTC.
class Event {
  const Event({
    required this.id,
    required this.name,
    required this.venue,
    this.url,
    this.imageUrl,
    this.date,
    this.hour,
    this.minute,
    this.status,
    this.category,
    this.genre,
    this.priceMin,
    this.priceMax,
    this.currency,
  });

  final String id;
  final String name;

  /// Ticketmaster page for tickets and details.
  final String? url;
  final String? imageUrl;

  /// Calendar date at the venue. Null if the date hasn't been announced.
  final DateTime? date;

  /// Start time at the venue. Null when the time is TBA or it's all-day.
  final int? hour;
  final int? minute;

  /// Ticketmaster status: onsale, offsale, canceled, postponed, rescheduled.
  final String? status;

  /// Broad category, e.g. Music, Sports, Arts & Theatre.
  final String? category;

  /// More specific genre, e.g. Rock, Baseball.
  final String? genre;

  final double? priceMin;
  final double? priceMax;
  final String? currency;

  final Venue venue;

  bool get hasTime => hour != null && minute != null;

  /// Full start moment when known; just the date when the time is TBA.
  DateTime? get startsAt {
    final d = date;
    if (d == null) return null;
    if (!hasTime) return d;
    return DateTime(d.year, d.month, d.day, hour!, minute!);
  }

  bool get isCanceled => status == 'canceled' || status == 'cancelled';

  /// A short warning for events that aren't simply on sale, or null.
  String? get statusLabel {
    switch (status) {
      case 'postponed':
        return 'Postponed';
      case 'rescheduled':
        return 'Rescheduled';
      case 'offsale':
        return 'Tickets not currently on sale';
      default:
        return null;
    }
  }

  /// "$25", "$25–$80", or null when the provider didn't share prices.
  String? get priceLabel {
    if (priceMin == null && priceMax == null) return null;
    final low = priceMin ?? priceMax!;
    final high = priceMax ?? priceMin!;
    final symbol = _currencySymbol(currency);
    if (low == high) return '$symbol${_money(low)}';
    return '$symbol${_money(low)}–$symbol${_money(high)}';
  }

  factory Event.fromJson(Map<String, dynamic> json) {
    final (hour, minute) = _parseTime(json['startTime'] as String?);
    final venueJson = json['venue'];
    return Event(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Untitled event',
      url: json['url'] as String?,
      imageUrl: json['image'] as String?,
      date: _parseDate(json['startDate'] as String?),
      hour: hour,
      minute: minute,
      status: json['status'] as String?,
      category: json['category'] as String?,
      genre: json['genre'] as String?,
      priceMin: (json['priceMin'] as num?)?.toDouble(),
      priceMax: (json['priceMax'] as num?)?.toDouble(),
      currency: json['currency'] as String?,
      venue: Venue.fromJson(
        venueJson is Map<String, dynamic> ? venueJson : const <String, dynamic>{},
      ),
    );
  }

  /// "2026-10-01" -> DateTime(2026, 10, 1)
  static DateTime? _parseDate(String? value) {
    if (value == null) return null;
    final parts = value.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime(y, m, d);
  }

  /// "20:00:00" -> (20, 0)
  static (int?, int?) _parseTime(String? value) {
    if (value == null) return (null, null);
    final parts = value.split(':');
    if (parts.length < 2) return (null, null);
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return (null, null);
    return (h, m);
  }

  static String _currencySymbol(String? code) {
    switch (code) {
      case null:
      case 'USD':
      case 'CAD':
        return r'$';
      case 'EUR':
        return '€';
      case 'GBP':
        return '£';
      case 'MXN':
        return r'MX$';
      default:
        return '$code ';
    }
  }

  static String _money(double value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(2);
}

class Venue {
  const Venue({
    this.name,
    this.address,
    this.city,
    this.state,
    this.country,
    this.latitude,
    this.longitude,
  });

  final String? name;
  final String? address;
  final String? city;
  final String? state;
  final String? country;
  final double? latitude;
  final double? longitude;

  /// What to show on a card: the venue name, else the city.
  String get place => name ?? city ?? 'Venue TBA';

  factory Venue.fromJson(Map<String, dynamic> json) => Venue(
        name: json['name'] as String?,
        address: json['address'] as String?,
        city: json['city'] as String?,
        state: json['state'] as String?,
        country: json['country'] as String?,
        latitude: (json['latitude'] as num?)?.toDouble(),
        longitude: (json['longitude'] as num?)?.toDouble(),
      );
}
