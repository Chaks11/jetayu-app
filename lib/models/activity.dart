/// What an activity came from. Events have a fixed start time set by the
/// venue, so the planner never suggests moving them.
enum ActivityKind { place, event, custom }

/// One thing planned on one day of a trip.
///
/// Times are minutes after midnight in the destination's local time
/// (13:30 -> 810). Kept in memory for now; later this maps to the Trips API.
class Activity {
  Activity({
    required this.id,
    required this.title,
    this.kind = ActivityKind.custom,
    this.startMinutes,
    this.durationMinutes = 60,
    this.address,
    this.latitude,
    this.longitude,
    this.category,
    this.placeType,
    this.cost,
    this.costPerPerson = true,
    this.costEstimated = false,
  });

  final String id;
  String title;
  final ActivityKind kind;

  /// Null means "anytime that day" (no time chosen yet).
  int? startMinutes;
  int durationMinutes;

  final String? address;
  final double? latitude;
  final double? longitude;

  /// Places category or event genre, e.g. "Food", "Music". Display only.
  final String? category;

  /// Google's type for a place, e.g. "Museum", "Hiking Area". Used to
  /// suggest how long a visit takes.
  final String? placeType;

  /// What it costs: per person when [costPerPerson], otherwise for the
  /// whole group (e.g. a souvenir). Null means not priced yet.
  double? cost;
  bool costPerPerson;

  /// True when [cost] is jetayu's estimate rather than a known price.
  bool costEstimated;

  bool get hasTime => startMinutes != null;
  bool get hasLocation => latitude != null && longitude != null;

  /// Events start when the venue says, so they can't be moved.
  bool get fixedTime => kind == ActivityKind.event && startMinutes != null;

  /// Minutes after midnight when it ends, or null without a start time.
  int? get endMinutes =>
      startMinutes == null ? null : startMinutes! + durationMinutes;

  Activity copyWith({
    String? id,
    int? startMinutes,
    int? durationMinutes,
    double? cost,
    bool? costEstimated,
  }) =>
      Activity(
        id: id ?? this.id,
        title: title,
        kind: kind,
        startMinutes: startMinutes ?? this.startMinutes,
        durationMinutes: durationMinutes ?? this.durationMinutes,
        address: address,
        latitude: latitude,
        longitude: longitude,
        category: category,
        placeType: placeType,
        cost: cost ?? this.cost,
        costPerPerson: costPerPerson,
        costEstimated: costEstimated ?? this.costEstimated,
      );
}

/// Sensible default lengths, used to pre-fill the time dialog.
int defaultDurationFor(String? category, ActivityKind kind) {
  if (kind == ActivityKind.event) return 150;
  switch (category) {
    case 'Food':
      return 60;
    case 'Nightlife':
      return 120;
    case 'Outdoors':
      return 120;
    case 'Culture':
    case 'Attractions':
      return 120;
    default:
      return 60;
  }
}

/// How long a visit usually takes, from the place's type and name, in
/// minutes. An instant first guess; the time dialog then asks jetayu's AI
/// for well-known places (World of Coca-Cola, Edge of the World Trail...).
int suggestedDurationFor({
  required String name,
  String? placeType,
  String? category,
  ActivityKind kind = ActivityKind.place,
}) {
  if (kind == ActivityKind.event) return 150;
  final hay = '${placeType ?? ''} $name'.toLowerCase();
  // Whole words only ("mall" must not match "Small Batch Coffee").
  bool has(List<String> words) => words.any(
        (w) => RegExp('(^|[^a-z])${RegExp.escape(w)}(s|es)?(\$|[^a-z])').hasMatch(hay),
      );

  // Most specific first.
  if (has(['theme park', 'amusement park', 'water park', 'six flags', 'disney', 'universal studios'])) return 360;
  if (has(['national park', 'state park'])) return 180;
  if (has(['zoo', 'safari', 'wildlife park'])) return 180;
  if (has(['aquarium'])) return 150;
  if (has(['golf'])) return 240;
  if (has(['ski', 'snow resort'])) return 300;
  if (has(['beach'])) return 180;
  if (has(['hiking', 'trail', 'trailhead', 'trek'])) return 120;
  if (has(['stadium', 'arena', 'concert', 'theater', 'theatre', 'performing arts'])) return 150;
  if (has(['movie', 'cinema'])) return 150;
  if (has(['spa', 'massage'])) return 120;
  if (has(['outlet', 'shopping mall', 'mall'])) return 150;
  if (has(['winery', 'vineyard', 'brewery', 'distillery'])) return 90;
  if (has(['night club', 'nightclub'])) return 150;
  if (has(['bar', 'pub', 'lounge'])) return 90;
  if (has(['science center', 'science museum', "children's museum", 'history museum'])) return 120;
  if (has(['art gallery', 'gallery'])) return 60;
  if (has(['museum', 'world of', 'experience', 'exhibit'])) return 90;
  if (has(['botanical garden', 'garden', 'arboretum'])) return 90;
  if (has(['cave', 'cavern'])) return 90;
  if (has(['lake', 'river', 'falls', 'waterfall'])) return 60;
  if (has(['escape room', 'bowling', 'arcade', 'mini golf', 'go-kart', 'trampoline'])) return 90;
  if (has(['tour'])) return 120;
  if (has(['market', 'bazaar'])) return 60;
  if (has(['coffee', 'cafe', 'café', 'bakery', 'ice cream', 'dessert', 'tea house'])) return 45;
  if (has(['restaurant', 'diner', 'steakhouse', 'bbq', 'pizza', 'grill', 'kitchen', 'eatery'])) return 75;
  if (has(['observation', 'overlook', 'viewpoint', 'scenic', 'lookout'])) return 30;
  if (has(['church', 'cathedral', 'temple', 'mosque', 'shrine', 'gurdwara', 'chapel'])) return 45;
  if (has(['monument', 'memorial', 'statue', 'landmark', 'historic', 'fort', 'castle', 'palace'])) return 45;
  if (has(['park', 'plaza', 'square'])) return 60;
  if (has(['store', 'shop', 'boutique'])) return 45;
  return defaultDurationFor(category, kind);
}
