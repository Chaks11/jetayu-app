import 'cities.dart';

/// Finds the known city for a saved trip label like "Boston, MA".
/// Returns null for destinations the user typed themselves.
City? cityForLabel(String label) {
  final q = foldText(label);
  for (final city in cities) {
    if (city.matchesExactly(q)) return city;
  }
  return null;
}

/// ISO country codes for the countries in data/cities.dart.
const Map<String, String> countryCodes = {
  'United States': 'US',
  // Not in the city list, but used by trip ideas.
  'India': 'IN',
  'Canada': 'CA',
  'Mexico': 'MX',
  'United Kingdom': 'GB',
  'Ireland': 'IE',
  'France': 'FR',
  'Monaco': 'MC',
  'Italy': 'IT',
  'Spain': 'ES',
  'Portugal': 'PT',
  'Germany': 'DE',
  'Netherlands': 'NL',
  'Belgium': 'BE',
  'Luxembourg': 'LU',
  'Switzerland': 'CH',
  'Austria': 'AT',
  'Czechia': 'CZ',
  'Hungary': 'HU',
  'Poland': 'PL',
  'Greece': 'GR',
  'Croatia': 'HR',
  'Montenegro': 'ME',
  'Slovenia': 'SI',
  'Denmark': 'DK',
  'Sweden': 'SE',
  'Norway': 'NO',
  'Finland': 'FI',
  'Iceland': 'IS',
  'Estonia': 'EE',
  'Latvia': 'LV',
  'Lithuania': 'LT',
  'Malta': 'MT',
  'Romania': 'RO',
  'Türkiye': 'TR',
};

/// The parts of a trip destination the backend searches with.
class DestinationParts {
  const DestinationParts({required this.city, this.stateCode, this.countryCode});

  /// e.g. "Atlanta"
  final String city;

  /// e.g. "GA". Only US and Canadian cities have one.
  final String? stateCode;

  /// e.g. "US"
  final String? countryCode;
}

/// Splits a trip destination into city, state and country codes.
/// Destinations the user typed themselves use the part before the first comma.
DestinationParts destinationPartsFor(String destinationLabel) {
  final known = cityForLabel(destinationLabel);
  if (known != null) {
    return DestinationParts(
      city: known.name,
      stateCode: known.regionCode,
      countryCode: countryCodes[known.country],
    );
  }
  // Typed destinations: understand "Churchill, MB" or "Lourdes, France".
  final parts = [for (final p in destinationLabel.split(',')) p.trim()];
  final city = parts.first;
  if (parts.length >= 2) {
    final tail = parts.last;
    final country = countryCodes[tail];
    if (country != null) return DestinationParts(city: city, countryCode: country);
    for (final c in cities) {
      if (c.regionCode != null && c.regionCode == tail.toUpperCase()) {
        return DestinationParts(
          city: city,
          stateCode: c.regionCode,
          countryCode: countryCodes[c.country],
        );
      }
    }
  }
  return DestinationParts(city: city);
}

/// Real emergency numbers for the countries in the city list.
/// Returns (number, country), or null if the destination isn't recognized.
(String, String)? emergencyInfoFor(String destinationLabel) {
  final city = cityForLabel(destinationLabel);
  if (city == null) return null;

  switch (city.country) {
    case 'United States':
    case 'Canada':
    case 'Mexico':
      return ('911', city.country);
    case 'United Kingdom':
    case 'Ireland':
      return ('999 or 112', city.country);
    default:
      // Every other country in the list is in Europe (plus Türkiye),
      // where 112 reaches emergency services.
      return ('112', city.country);
  }
}
