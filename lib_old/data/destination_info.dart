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
