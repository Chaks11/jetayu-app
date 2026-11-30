/// Curated list of popular destinations for the destination dropdown.
/// Covers the US, Canada, Mexico and Europe. Users can still type any
/// place that isn't listed here.
class City {
  City(
    this.name,
    this.country, {
    this.region,
    this.regionCode,
    this.aliases = const [],
  });

  final String name;
  final String country;

  /// State or province, e.g. "Massachusetts" or "Quintana Roo".
  final String? region;

  /// Short state or province code, used for US and Canada labels ("MA").
  final String? regionCode;

  /// Other names people search for, e.g. "NYC" or "Cabo".
  final List<String> aliases;

  /// What gets saved on the trip: "Boston, MA", "Paris, France".
  String get label =>
      regionCode != null ? '$name, $regionCode' : '$name, $country';

  /// Second line in the dropdown: "Massachusetts, United States".
  String get subtitle => region != null ? '$region, $country' : country;

  late final String _name = foldText(name);
  late final String _label = foldText(label);
  late final List<String> _aliases = [for (final a in aliases) foldText(a)];
  late final List<String> _nameWords = _name.split(RegExp(r'[\s\-]+'));
  late final String _haystack = foldText('$label $subtitle');

  /// Lower score = better match. Null means no match.
  int? matchScore(String q) {
    if (_name == q) return 0;
    if (_name.startsWith(q)) return 1;
    for (final a in _aliases) {
      if (a == q || a.startsWith(q)) return 2;
    }
    if (_nameWords.any((w) => w.startsWith(q))) return 3;
    if (regionCode != null && regionCode!.toLowerCase() == q) return 4;
    if (q.length >= 3 && _haystack.contains(q)) return 5;
    return null;
  }

  bool matchesExactly(String q) =>
      _name == q || _label == q || _aliases.contains(q);
}

const Map<String, String> _foldMap = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', 'ą': 'a',
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'ę': 'e', 'ě': 'e',
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', 'ø': 'o', 'ő': 'o',
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ű': 'u', 'ů': 'u',
  'ñ': 'n', 'ń': 'n', 'ç': 'c', 'č': 'c', 'ć': 'c',
  'š': 's', 'ś': 's', 'ž': 'z', 'ź': 'z', 'ż': 'z',
  'ł': 'l', 'ř': 'r', 'ý': 'y', 'ð': 'd', 'þ': 'th',
  'æ': 'ae', 'ß': 'ss',
  '.': '', "'": '', '’': '',
};

/// Lowercases and strips accents so "cancun" finds "Cancún"
/// and "st johns" finds "St. John's".
String foldText(String s) {
  final buffer = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    buffer.write(_foldMap[ch] ?? ch);
  }
  return buffer.toString().trim();
}

/// Best matches for what the user has typed, best first.
List<City> searchCities(String query, {int limit = 8}) {
  final q = foldText(query);
  if (q.isEmpty) return const [];

  final scored = <(int, City)>[];
  for (final city in cities) {
    final score = city.matchScore(q);
    if (score != null) scored.add((score, city));
  }
  scored.sort((a, b) {
    final byScore = a.$1.compareTo(b.$1);
    return byScore != 0 ? byScore : a.$2.name.compareTo(b.$2.name);
  });
  return [for (final (_, city) in scored.take(limit)) city];
}

bool isKnownCity(String query) {
  final q = foldText(query);
  return cities.any((c) => c.matchesExactly(q));
}

City _us(String name, String state, String code,
        [List<String> aliases = const []]) =>
    City(name, 'United States',
        region: state, regionCode: code, aliases: aliases);

City _ca(String name, String province, String code,
        [List<String> aliases = const []]) =>
    City(name, 'Canada',
        region: province, regionCode: code, aliases: aliases);

City _mx(String name, String state, [List<String> aliases = const []]) =>
    City(name, 'Mexico', region: state, aliases: aliases);

City _eu(String name, String country, [List<String> aliases = const []]) =>
    City(name, country, aliases: aliases);

final List<City> cities = [
  // ---------------- United States ----------------
  _us('New York City', 'New York', 'NY', ['NYC', 'New York', 'Manhattan']),
  _us('Los Angeles', 'California', 'CA', ['LA']),
  _us('San Francisco', 'California', 'CA', ['SF']),
  _us('San Diego', 'California', 'CA'),
  _us('Palm Springs', 'California', 'CA'),
  _us('Napa', 'California', 'CA', ['Napa Valley']),
  _us('Santa Barbara', 'California', 'CA'),
  _us('Sacramento', 'California', 'CA'),
  _us('Chicago', 'Illinois', 'IL'),
  _us('Las Vegas', 'Nevada', 'NV', ['Vegas']),
  _us('Miami', 'Florida', 'FL'),
  _us('Orlando', 'Florida', 'FL', ['Disney World']),
  _us('Tampa', 'Florida', 'FL'),
  _us('Key West', 'Florida', 'FL'),
  _us('Fort Lauderdale', 'Florida', 'FL'),
  _us('Washington', 'District of Columbia', 'DC', ['DC', 'Washington DC']),
  _us('Boston', 'Massachusetts', 'MA'),
  _us('Seattle', 'Washington', 'WA'),
  _us('Portland', 'Oregon', 'OR'),
  _us('Portland', 'Maine', 'ME'),
  _us('New Orleans', 'Louisiana', 'LA', ['NOLA']),
  _us('Nashville', 'Tennessee', 'TN'),
  _us('Memphis', 'Tennessee', 'TN'),
  _us('Austin', 'Texas', 'TX'),
  _us('Houston', 'Texas', 'TX'),
  _us('Dallas', 'Texas', 'TX'),
  _us('San Antonio', 'Texas', 'TX'),
  _us('Atlanta', 'Georgia', 'GA'),
  _us('Savannah', 'Georgia', 'GA'),
  _us('Charleston', 'South Carolina', 'SC'),
  _us('Charlotte', 'North Carolina', 'NC'),
  _us('Asheville', 'North Carolina', 'NC'),
  _us('Raleigh', 'North Carolina', 'NC'),
  _us('Denver', 'Colorado', 'CO'),
  _us('Aspen', 'Colorado', 'CO'),
  _us('Phoenix', 'Arizona', 'AZ'),
  _us('Scottsdale', 'Arizona', 'AZ'),
  _us('Sedona', 'Arizona', 'AZ'),
  _us('Philadelphia', 'Pennsylvania', 'PA', ['Philly']),
  _us('Pittsburgh', 'Pennsylvania', 'PA'),
  _us('Honolulu', 'Hawaii', 'HI', ['Oahu', 'Waikiki']),
  _us('Maui', 'Hawaii', 'HI'),
  _us('Anchorage', 'Alaska', 'AK'),
  _us('Salt Lake City', 'Utah', 'UT'),
  _us('Minneapolis', 'Minnesota', 'MN'),
  _us('Detroit', 'Michigan', 'MI'),
  _us('St. Louis', 'Missouri', 'MO', ['Saint Louis']),
  _us('Kansas City', 'Missouri', 'MO'),
  _us('Baltimore', 'Maryland', 'MD'),
  _us('Richmond', 'Virginia', 'VA'),
  _us('Cleveland', 'Ohio', 'OH'),
  _us('Columbus', 'Ohio', 'OH'),
  _us('Indianapolis', 'Indiana', 'IN'),
  _us('Milwaukee', 'Wisconsin', 'WI'),
  _us('Santa Fe', 'New Mexico', 'NM'),
  _us('Albuquerque', 'New Mexico', 'NM'),
  _us('Jackson', 'Wyoming', 'WY', ['Jackson Hole']),
  _us('Buffalo', 'New York', 'NY'),

  // ---------------- Canada ----------------
  _ca('Toronto', 'Ontario', 'ON'),
  _ca('Ottawa', 'Ontario', 'ON'),
  _ca('Niagara Falls', 'Ontario', 'ON', ['Niagara']),
  _ca('Montréal', 'Quebec', 'QC'),
  _ca('Québec City', 'Quebec', 'QC'),
  _ca('Vancouver', 'British Columbia', 'BC'),
  _ca('Victoria', 'British Columbia', 'BC'),
  _ca('Whistler', 'British Columbia', 'BC'),
  _ca('Calgary', 'Alberta', 'AB'),
  _ca('Edmonton', 'Alberta', 'AB'),
  _ca('Banff', 'Alberta', 'AB'),
  _ca('Jasper', 'Alberta', 'AB'),
  _ca('Halifax', 'Nova Scotia', 'NS'),
  _ca('Winnipeg', 'Manitoba', 'MB'),
  _ca("St. John's", 'Newfoundland and Labrador', 'NL'),
  _ca('Charlottetown', 'Prince Edward Island', 'PE'),

  // ---------------- Mexico ----------------
  City('Mexico City', 'Mexico', aliases: ['CDMX']),
  _mx('Cancún', 'Quintana Roo'),
  _mx('Playa del Carmen', 'Quintana Roo'),
  _mx('Tulum', 'Quintana Roo'),
  _mx('Cozumel', 'Quintana Roo'),
  _mx('Los Cabos', 'Baja California Sur', ['Cabo', 'Cabo San Lucas']),
  _mx('La Paz', 'Baja California Sur'),
  _mx('Tijuana', 'Baja California'),
  _mx('Ensenada', 'Baja California'),
  _mx('Puerto Vallarta', 'Jalisco'),
  _mx('Guadalajara', 'Jalisco'),
  _mx('Oaxaca', 'Oaxaca'),
  _mx('Huatulco', 'Oaxaca'),
  _mx('San Miguel de Allende', 'Guanajuato'),
  _mx('Guanajuato', 'Guanajuato'),
  _mx('Mérida', 'Yucatán'),
  _mx('Monterrey', 'Nuevo León'),
  _mx('Puebla', 'Puebla'),
  _mx('Querétaro', 'Querétaro'),
  _mx('Mazatlán', 'Sinaloa'),
  _mx('Acapulco', 'Guerrero'),

  // ---------------- Europe ----------------
  _eu('London', 'United Kingdom', ['UK', 'England']),
  _eu('Edinburgh', 'United Kingdom', ['Scotland']),
  _eu('Glasgow', 'United Kingdom', ['Scotland']),
  _eu('Manchester', 'United Kingdom'),
  _eu('Liverpool', 'United Kingdom'),
  _eu('Bath', 'United Kingdom'),
  _eu('Oxford', 'United Kingdom'),
  _eu('Belfast', 'United Kingdom', ['Northern Ireland']),
  _eu('Dublin', 'Ireland'),
  _eu('Galway', 'Ireland'),
  _eu('Cork', 'Ireland'),
  _eu('Paris', 'France'),
  _eu('Nice', 'France', ['French Riviera']),
  _eu('Cannes', 'France'),
  _eu('Lyon', 'France'),
  _eu('Marseille', 'France'),
  _eu('Bordeaux', 'France'),
  _eu('Strasbourg', 'France'),
  _eu('Monaco', 'Monaco', ['Monte Carlo']),
  _eu('Rome', 'Italy', ['Roma']),
  _eu('Florence', 'Italy', ['Firenze', 'Tuscany']),
  _eu('Venice', 'Italy', ['Venezia']),
  _eu('Milan', 'Italy', ['Milano']),
  _eu('Naples', 'Italy', ['Napoli']),
  _eu('Amalfi', 'Italy', ['Amalfi Coast', 'Positano']),
  _eu('Bologna', 'Italy'),
  _eu('Verona', 'Italy'),
  _eu('Pisa', 'Italy'),
  _eu('Cinque Terre', 'Italy'),
  _eu('Como', 'Italy', ['Lake Como']),
  _eu('Palermo', 'Italy', ['Sicily']),
  _eu('Taormina', 'Italy', ['Sicily']),
  _eu('Barcelona', 'Spain'),
  _eu('Madrid', 'Spain'),
  _eu('Seville', 'Spain', ['Sevilla']),
  _eu('Valencia', 'Spain'),
  _eu('Granada', 'Spain'),
  _eu('Málaga', 'Spain', ['Costa del Sol']),
  _eu('Palma de Mallorca', 'Spain', ['Mallorca', 'Majorca']),
  _eu('Ibiza', 'Spain'),
  _eu('San Sebastián', 'Spain'),
  _eu('Bilbao', 'Spain'),
  _eu('Lisbon', 'Portugal', ['Lisboa']),
  _eu('Porto', 'Portugal'),
  _eu('Faro', 'Portugal', ['Algarve']),
  _eu('Funchal', 'Portugal', ['Madeira']),
  _eu('Berlin', 'Germany'),
  _eu('Munich', 'Germany', ['München']),
  _eu('Hamburg', 'Germany'),
  _eu('Frankfurt', 'Germany'),
  _eu('Cologne', 'Germany', ['Köln']),
  _eu('Heidelberg', 'Germany'),
  _eu('Amsterdam', 'Netherlands', ['Holland']),
  _eu('Rotterdam', 'Netherlands'),
  _eu('The Hague', 'Netherlands'),
  _eu('Brussels', 'Belgium'),
  _eu('Bruges', 'Belgium', ['Brugge']),
  _eu('Antwerp', 'Belgium'),
  _eu('Luxembourg City', 'Luxembourg'),
  _eu('Zurich', 'Switzerland', ['Zürich']),
  _eu('Geneva', 'Switzerland'),
  _eu('Lucerne', 'Switzerland', ['Luzern']),
  _eu('Interlaken', 'Switzerland'),
  _eu('Zermatt', 'Switzerland', ['Matterhorn']),
  _eu('Vienna', 'Austria', ['Wien']),
  _eu('Salzburg', 'Austria'),
  _eu('Innsbruck', 'Austria'),
  _eu('Hallstatt', 'Austria'),
  _eu('Prague', 'Czechia', ['Praha', 'Czech Republic']),
  _eu('Český Krumlov', 'Czechia'),
  _eu('Budapest', 'Hungary'),
  _eu('Kraków', 'Poland'),
  _eu('Warsaw', 'Poland'),
  _eu('Gdańsk', 'Poland'),
  _eu('Athens', 'Greece'),
  _eu('Santorini', 'Greece'),
  _eu('Mykonos', 'Greece'),
  _eu('Chania', 'Greece', ['Crete']),
  _eu('Dubrovnik', 'Croatia'),
  _eu('Split', 'Croatia'),
  _eu('Zagreb', 'Croatia'),
  _eu('Kotor', 'Montenegro'),
  _eu('Ljubljana', 'Slovenia'),
  _eu('Bled', 'Slovenia', ['Lake Bled']),
  _eu('Copenhagen', 'Denmark'),
  _eu('Stockholm', 'Sweden'),
  _eu('Gothenburg', 'Sweden'),
  _eu('Oslo', 'Norway'),
  _eu('Bergen', 'Norway'),
  _eu('Tromsø', 'Norway'),
  _eu('Helsinki', 'Finland'),
  _eu('Rovaniemi', 'Finland', ['Lapland']),
  _eu('Reykjavík', 'Iceland'),
  _eu('Tallinn', 'Estonia'),
  _eu('Riga', 'Latvia'),
  _eu('Vilnius', 'Lithuania'),
  _eu('Valletta', 'Malta'),
  _eu('Bucharest', 'Romania'),
  _eu('Istanbul', 'Türkiye', ['Turkey']),
];
