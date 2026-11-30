/// Hotel loyalty programs: which brands belong to which chain, typical
/// member-rate savings, and each chain's price-match guarantee.
///
/// Member rates can't be fetched (they need the member to sign in on the
/// chain's site), so jetayu estimates them from the lowest public price
/// using the typical saving below. Figures are from 2026 published
/// summaries and change over time; the app labels them as estimates.
enum LoyaltyProgram {
  hilton(
    'Hilton Honors',
    'hilton.com',
    0.03,
    'from about 2% below public rates',
    'Hilton matches a lower public price you find within 24 hours of booking '
        'direct, and in the Americas adds a \$50 credit.',
    [
      'hilton', 'hampton', 'doubletree', 'embassy suites', 'homewood suites',
      'home2 suites', 'tru by hilton', 'curio collection', 'tapestry collection',
      'canopy by hilton', 'conrad', 'waldorf astoria', 'motto by hilton',
      'signia by hilton', 'tempo by hilton', 'spark by hilton', 'livsmart',
    ],
  ),
  marriott(
    'Marriott Bonvoy',
    'marriott.com',
    0.035,
    'typically 2–5% below public rates',
    'Marriott matches a lower public price found within 24 hours of booking '
        'direct, plus 25% off that rate or 5,000 points per night.',
    [
      'marriott', 'courtyard', 'residence inn', 'fairfield', 'springhill suites',
      'towneplace suites', 'sheraton', 'westin', 'le meridien', 'le méridien',
      'aloft', 'moxy', 'ac hotel', 'renaissance', 'autograph collection',
      'four points', 'element by westin', 'ritz-carlton', 'st. regis', 'st regis',
      'delta hotels', 'gaylord', 'tribute portfolio', 'luxury collection', 'edition',
    ],
  ),
  ihg(
    'IHG One Rewards',
    'ihg.com',
    0.03,
    'a few percent below public rates (varies by hotel)',
    'IHG matches a lower public price found within 24 hours of booking '
        'direct, plus 5x points (up to 40,000 per night).',
    [
      'holiday inn', 'crowne plaza', 'intercontinental', 'kimpton', 'hotel indigo',
      'staybridge', 'candlewood', 'avid hotel', 'voco', 'even hotel', 'regent',
      'six senses', 'atwell suites', 'garner',
    ],
  ),
  hyatt(
    'World of Hyatt',
    'hyatt.com',
    0.05,
    'up to 10% below public rates',
    'Hyatt matches a lower public price found within 24 hours of booking '
        'direct, plus 20% off that rate.',
    ['hyatt', 'andaz', 'thompson', 'alila', 'caption by hyatt', 'jdv by hyatt'],
  ),
  wyndham(
    'Wyndham Rewards',
    'wyndhamhotels.com',
    0.03,
    'at least 2% below public rates (4% for cardmembers)',
    'Wyndham matches a lower public price found soon after booking direct, '
        'plus bonus points (check current terms).',
    [
      'wyndham', 'days inn', 'super 8', 'la quinta', 'ramada', 'microtel',
      'wingate', 'baymont', 'howard johnson', 'travelodge', 'hawthorn suites',
      'trademark collection', 'echo suites',
    ],
  ),
  choice(
    'Choice Privileges',
    'choicehotels.com',
    0.045,
    'typically 2–7% below public rates',
    'Choice matches a lower public price found soon after booking direct, '
        'plus bonus points (check current terms).',
    [
      'comfort inn', 'comfort suites', 'quality inn', 'sleep inn', 'clarion',
      'econo lodge', 'rodeway', 'cambria', 'mainstay', 'suburban studios',
      'woodspring', 'ascend collection', 'everhome', 'radisson',
      'country inn & suites', 'park plaza',
    ],
  ),
  bestWestern(
    'Best Western Rewards',
    'bestwestern.com',
    0.03,
    'usually a few percent below public rates',
    "Best Western has a best-rate policy for direct bookings; check its "
        'current terms before claiming.',
    ['best western', 'surestay', 'worldhotels', 'aiden by best western', 'sadie', 'vib'],
  );

  const LoyaltyProgram(
    this.label,
    this.website,
    this.typicalDiscount,
    this.discountText,
    this.priceMatch,
    this.brands,
  );

  final String label;
  final String website;

  /// Used to estimate the member rate (e.g. 0.03 = 3% off).
  final double typicalDiscount;
  final String discountText;

  /// The chain's best-rate guarantee, in a sentence.
  final String priceMatch;

  /// Lowercase brand names that belong to this program.
  final List<String> brands;
}

/// The loyalty program a hotel belongs to, from its name, or null.
LoyaltyProgram? programForHotel(String hotelName) {
  final name = hotelName.toLowerCase();
  for (final p in LoyaltyProgram.values) {
    for (final brand in p.brands) {
      if (name.contains(brand)) return p;
    }
  }
  return null;
}

/// What a member would roughly pay booking direct, from the lowest public
/// price (other sites when known, otherwise jetayu's).
double estimateMemberPrice(LoyaltyProgram program, double publicPrice) =>
    publicPrice * (1 - program.typicalDiscount);
