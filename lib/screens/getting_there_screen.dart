import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/destination_info.dart';
import '../models/transport.dart';
import '../models/trip.dart';
import '../services/transport_api.dart';
import '../state/trip_store.dart';
import '../utils/format.dart';
import '../widgets/budget_card.dart';
import '../widgets/common.dart';
import 'car_checkout_screen.dart';
import 'flight_checkout_screen.dart';
import 'sign_in_screen.dart';

Future<void> _open(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  final ok = uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text("Couldn't open the link.")));
  }
}

void _say(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

String _time(DateTime? d) => d == null ? '–' : clockLabel(d.hour * 60 + d.minute);

/// Flights, trains & buses, and rental cars for a trip.
class GettingThereScreen extends StatelessWidget {
  const GettingThereScreen({super.key, required this.trip, this.initialTab = 0});
  final Trip trip;
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      initialIndex: initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: Text('Getting to ${destinationPartsFor(trip.destination).city}'),
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.flight), text: 'Flights'),
              Tab(icon: Icon(Icons.train_outlined), text: 'Train & bus'),
              Tab(icon: Icon(Icons.directions_car_outlined), text: 'Car rental'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _FlightsTab(trip: trip),
            _TrainBusTab(trip: trip),
            _CarsTab(trip: trip),
          ],
        ),
      ),
    );
  }
}

/// Shown when the backend uses a Duffel test key.
class _TestBanner extends StatelessWidget {
  const _TestBanner();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: scheme.tertiaryContainer,
      child: ListTile(
        leading: Icon(Icons.science_outlined, color: scheme.onTertiaryContainer),
        title: Text('Test mode', style: TextStyle(color: scheme.onTertiaryContainer)),
        subtitle: Text(
          'Results come from a test airline or supplier, and bookings are '
          'simulated. Nothing is charged.',
          style: TextStyle(color: scheme.onTertiaryContainer),
        ),
      ),
    );
  }
}

// =========================================================================== //
// Flights
// =========================================================================== //

class _FlightsTab extends StatefulWidget {
  const _FlightsTab({required this.trip});
  final Trip trip;

  @override
  State<_FlightsTab> createState() => _FlightsTabState();
}

enum _FlightSort { cheapest, fastest, earliest }

class _FlightsTabState extends State<_FlightsTab> with AutomaticKeepAliveClientMixin {
  FlightPlace? _from;
  FlightPlace? _to;
  late DateTime _depart;
  DateTime? _return;
  bool _roundTrip = true;
  String _cabin = 'economy';
  _FlightSort _sort = _FlightSort.cheapest;
  Future<FlightSearchResult>? _results;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    final trip = widget.trip;
    final today = DateUtils.dateOnly(DateTime.now());
    _depart = trip.startDate ?? today.add(const Duration(days: 14));
    _return = trip.endDate ?? _depart.add(const Duration(days: 3));
    _guessPlaces();
  }

  /// Pre-fills "To" from the destination and "From" from the home city.
  Future<void> _guessPlaces() async {
    Future<FlightPlace?> first(String query) async {
      try {
        final found = await transportApi.places(query);
        if (found.isEmpty) return null;
        return found.firstWhere((p) => p.type == 'city', orElse: () => found.first);
      } on TransportApiException {
        return null;
      }
    }

    final to = await first(destinationPartsFor(widget.trip.destination).city);
    final home = tripStore.homeCity;
    final from = home == null ? null : await first(home.split(',').first);
    if (!mounted) return;
    setState(() {
      _to ??= to;
      _from ??= from;
    });
  }

  Future<void> _pickPlace(bool from) async {
    final picked = await showDialog<FlightPlace>(
      context: context,
      builder: (_) => _PlacePickerDialog(title: from ? 'Flying from' : 'Flying to'),
    );
    if (picked == null) return;
    setState(() {
      if (from) {
        _from = picked;
      } else {
        _to = picked;
      }
    });
  }

  Future<void> _pickDate(bool depart) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final initial = depart ? _depart : (_return ?? _depart);
    final picked = await showDatePicker(
      context: context,
      firstDate: depart ? today : _depart,
      lastDate: today.add(const Duration(days: 330)),
      initialDate: initial.isBefore(today) ? today : initial,
    );
    if (picked == null) return;
    setState(() {
      if (depart) {
        _depart = picked;
        if (_return != null && _return!.isBefore(picked)) _return = picked;
      } else {
        _return = picked;
      }
    });
  }

  void _search() {
    final from = _from;
    final to = _to;
    if (from == null || to == null) {
      _say(context, 'Choose where you are flying from and to.');
      return;
    }
    setState(() {
      _results = transportApi.searchFlights(
        origin: from.code,
        destination: to.code,
        departDate: _depart,
        returnDate: _roundTrip ? _return : null,
        adults: widget.trip.travelers.clamp(1, 9),
        cabin: _cabin,
      );
    });
  }

  Future<void> _book(FlightOffer offer, FlightSearchResult result) async {
    if (!await ensureSignedIn(context, reason: 'Sign in or create a free account to book this flight.')) {
      return;
    }
    if (!mounted) return;
    final booking = await Navigator.of(context).push<FlightBooking>(
      MaterialPageRoute(
        builder: (_) => FlightCheckoutScreen(
          offer: offer,
          passengerIds: result.passengerIds,
          testMode: result.testMode,
        ),
      ),
    );
    if (booking == null || !mounted) return;
    tripStore.addFlight(widget.trip, booking);
    _say(context, 'Flight booked and added to your trip.');
  }

  Future<void> _cancel(FlightBooking b) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cancel ${b.route}?'),
        content: const Text(
          'The airline decides any refund. You will see the amount after '
          'cancelling.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel flight'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final (refund, currency) = await transportApi.cancelFlight(b.orderId);
      tripStore.markCancelled(b);
      if (mounted) {
        _say(
          context,
          refund == null || refund == 0
              ? 'Flight cancelled.'
              : 'Flight cancelled. Refund: ${moneyLabel(refund, currency: currency)}.',
        );
      }
    } on TransportApiException catch (e) {
      if (mounted) _say(context, e.message);
    }
  }

  List<FlightOffer> _sorted(List<FlightOffer> offers) {
    final list = [...offers];
    switch (_sort) {
      case _FlightSort.cheapest:
        list.sort((a, b) => a.total.compareTo(b.total));
      case _FlightSort.fastest:
        list.sort((a, b) => a.totalMinutes.compareTo(b.totalMinutes));
      case _FlightSort.earliest:
        list.sort((a, b) {
          final x = a.slices.isEmpty ? null : a.slices.first.departAt;
          final y = b.slices.isEmpty ? null : b.slices.first.departAt;
          if (x == null || y == null) return 0;
          return x.compareTo(y);
        });
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final trip = widget.trip;

    Widget field(String label, String value, IconData icon, VoidCallback onTap) => InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: label,
              border: const OutlineInputBorder(),
              prefixIcon: Icon(icon),
            ),
            child: Text(value, overflow: TextOverflow.ellipsis),
          ),
        );

    return ListenableBuilder(
      listenable: tripStore,
      builder: (context, _) => PageBody(
        children: [
          if (trip.flights.isNotEmpty) ...[
            const SectionTitle('Your flights'),
            for (final b in trip.flights) _BookedFlightCard(booking: b, onCancel: () => _cancel(b)),
          ],
          const SectionTitle('Find flights'),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  field('From', _from?.label ?? 'Choose airport or city',
                      Icons.flight_takeoff, () => _pickPlace(true)),
                  const SizedBox(height: 12),
                  field('To', _to?.label ?? 'Choose airport or city', Icons.flight_land,
                      () => _pickPlace(false)),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Round trip'),
                        selected: _roundTrip,
                        onSelected: (_) => setState(() => _roundTrip = true),
                      ),
                      ChoiceChip(
                        label: const Text('One way'),
                        selected: !_roundTrip,
                        onSelected: (_) => setState(() => _roundTrip = false),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: field('Depart', shortDate(_depart), Icons.event,
                            () => _pickDate(true)),
                      ),
                      if (_roundTrip) ...[
                        const SizedBox(width: 12),
                        Expanded(
                          child: field('Return', shortDate(_return ?? _depart), Icons.event,
                              () => _pickDate(false)),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'Cabin',
                            border: OutlineInputBorder(),
                            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: _cabin,
                              isExpanded: true,
                              items: const [
                                DropdownMenuItem(value: 'economy', child: Text('Economy')),
                                DropdownMenuItem(
                                    value: 'premium_economy', child: Text('Premium economy')),
                                DropdownMenuItem(value: 'business', child: Text('Business')),
                                DropdownMenuItem(value: 'first', child: Text('First')),
                              ],
                              onChanged: (v) => setState(() => _cabin = v ?? 'economy'),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(travelersLabel(trip.travelers), style: text.bodyMedium),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      onPressed: _search,
                      icon: const Icon(Icons.search),
                      label: const Text('Search flights'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_results != null)
            FutureBuilder<FlightSearchResult>(
              future: _results,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: Column(children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 12),
                        Text('Searching airlines… this can take up to 20 seconds.'),
                      ]),
                    ),
                  );
                }
                if (snapshot.hasError) {
                  final e = snapshot.error;
                  return EmptyState(
                    icon: Icons.cloud_off_outlined,
                    message: e is TransportApiException ? e.message : "Couldn't search flights.",
                    actionLabel: 'Try again',
                    onAction: _search,
                  );
                }
                final result = snapshot.data!;
                if (result.offers.isEmpty) {
                  return const EmptyState(
                    icon: Icons.airplanemode_off,
                    message: 'No flights found. Try other dates or nearby airports.',
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 16),
                    if (result.testMode) const _TestBanner(),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final s in _FlightSort.values)
                          ChoiceChip(
                            label: Text(switch (s) {
                              _FlightSort.cheapest => 'Cheapest',
                              _FlightSort.fastest => 'Fastest',
                              _FlightSort.earliest => 'Earliest',
                            }),
                            selected: _sort == s,
                            onSelected: (_) => setState(() => _sort = s),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (final o in _sorted(result.offers))
                      _OfferCard(offer: o, onSelect: () => _book(o, result)),
                    Text(
                      'Prices are for ${travelersLabel(trip.travelers)}, taxes included.',
                      style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

class _PlacePickerDialog extends StatefulWidget {
  const _PlacePickerDialog({required this.title});
  final String title;

  @override
  State<_PlacePickerDialog> createState() => _PlacePickerDialogState();
}

class _PlacePickerDialogState extends State<_PlacePickerDialog> {
  Timer? _debounce;
  Future<List<FlightPlace>>? _results;

  void _changed(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      setState(() => _results = q.trim().length < 2 ? null : transportApi.places(q));
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        height: 360,
        child: Column(
          children: [
            TextField(
              autofocus: true,
              onChanged: _changed,
              decoration: const InputDecoration(
                hintText: 'City or airport, e.g. Atlanta or ATL',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _results == null
                  ? const Center(child: Text('Start typing to search.'))
                  : FutureBuilder<List<FlightPlace>>(
                      future: _results,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState != ConnectionState.done) {
                          return const Center(child: CircularProgressIndicator());
                        }
                        if (snapshot.hasError) {
                          final e = snapshot.error;
                          return Center(
                            child: Text(e is TransportApiException ? e.message : 'Search failed.'),
                          );
                        }
                        final places = snapshot.data!;
                        if (places.isEmpty) return const Center(child: Text('No matches.'));
                        return ListView(
                          children: [
                            for (final p in places)
                              ListTile(
                                leading: Icon(
                                  p.type == 'city' ? Icons.location_city : Icons.local_airport,
                                ),
                                title: Text(p.name),
                                subtitle: Text(
                                  [
                                    p.code,
                                    if (p.cityName != null && p.cityName != p.name) p.cityName!,
                                    if (p.type == 'city') 'all airports',
                                  ].join(' · '),
                                ),
                                onTap: () => Navigator.of(context).pop(p),
                              ),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
      ],
    );
  }
}

class _SliceRow extends StatelessWidget {
  const _SliceRow({required this.slice});
  final FlightSlice slice;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final s = slice;
    final dep = s.departAt;
    final arr = s.arriveAt;
    final extraDays = dep == null || arr == null
        ? 0
        : DateUtils.dateOnly(arr).difference(DateUtils.dateOnly(dep)).inDays;
    final duration = s.durationMinutes;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 150,
            child: Text(
              '${_time(dep)} → ${_time(arr)}${extraDays > 0 ? ' +$extraDays' : ''}',
              style: text.titleSmall,
            ),
          ),
          Expanded(
            child: Text(
              [
                '${s.from}–${s.to}',
                if (duration != null) durationLabel(duration),
                s.stops == 0 ? 'Nonstop' : '${s.stops} stop${s.stops > 1 ? 's' : ''}',
                if (dep != null) shortDate(dep),
              ].join(' · '),
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

String _ruleLabel(String what, FareRule? rule) {
  if (rule == null) return '';
  if (!rule.allowed) return 'No ${what}s';
  final penalty = rule.penalty;
  return penalty == null || penalty == 0
      ? 'Free ${what}s'
      : '${what[0].toUpperCase()}${what.substring(1)} fee ${moneyLabel(penalty, currency: rule.currency)}';
}

class _OfferCard extends StatelessWidget {
  const _OfferCard({required this.offer, required this.onSelect});
  final FlightOffer offer;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final o = offer;
    final rules = [
      _ruleLabel('change', o.change),
      _ruleLabel('refund', o.refund),
    ].where((r) => r.isNotEmpty).join(' · ');

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onSelect,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 32,
                height: 32,
                child: o.logo == null
                    ? Icon(Icons.flight, color: scheme.primary)
                    : Image.network(
                        o.logo!,
                        webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                        errorBuilder: (context, error, stackTrace) =>
                            Icon(Icons.flight, color: scheme.primary),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(o.airline ?? 'Airline', style: text.titleSmall),
                    for (final s in o.slices) _SliceRow(slice: s),
                    if (rules.isNotEmpty)
                      Text(rules,
                          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    moneyLabel(o.total, currency: o.currency),
                    style: text.titleLarge?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  FilledButton(onPressed: onSelect, child: const Text('Select')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookedFlightCard extends StatelessWidget {
  const _BookedFlightCard({required this.booking, required this.onCancel});
  final FlightBooking booking;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final b = booking;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: b.cancelled ? scheme.surfaceContainerHigh : scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${b.airline ?? 'Flight'} · ${b.route}',
              style: text.titleSmall?.copyWith(
                decoration: b.cancelled ? TextDecoration.lineThrough : null,
              ),
            ),
            for (final s in b.slices) _SliceRow(slice: s),
            Text(
              [
                if (b.cancelled) 'Cancelled' else 'Booked${b.testMode ? ' (test)' : ''}',
                if (b.bookingReference != null) 'Confirmation ${b.bookingReference}',
                moneyLabel(b.total, currency: b.currency),
              ].join(' · '),
              style: text.bodySmall,
            ),
            if (!b.cancelled)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: onCancel, child: const Text('Cancel flight')),
              ),
          ],
        ),
      ),
    );
  }
}

// =========================================================================== //
// Train & bus
// =========================================================================== //

class _Operator {
  const _Operator(this.name, this.url, this.note);
  final String name;
  final String url;
  final String note;
}

const _usOperators = [
  _Operator('Amtrak', 'https://www.amtrak.com', 'Trains across the US'),
  _Operator('Greyhound', 'https://www.greyhound.com', 'Buses nationwide'),
  _Operator('FlixBus', 'https://www.flixbus.com', 'Low-cost buses'),
  _Operator('Megabus', 'https://us.megabus.com', 'Buses between big cities'),
  _Operator('Wanderu', 'https://www.wanderu.com', 'Compares buses and trains'),
];
const _canadaOperators = [
  _Operator('VIA Rail', 'https://www.viarail.ca', 'Trains across Canada'),
  _Operator('FlixBus', 'https://www.flixbus.ca', 'Buses'),
  _Operator('Wanderu', 'https://www.wanderu.com', 'Compares buses and trains'),
];
const _europeOperators = [
  _Operator('Omio', 'https://www.omio.com', 'Compares trains, buses and flights'),
  _Operator('Trainline', 'https://www.thetrainline.com', 'European trains'),
  _Operator('FlixBus', 'https://www.flixbus.com', 'Buses across Europe'),
];
const _mexicoOperators = [
  _Operator('ADO', 'https://www.ado.com.mx', "Mexico's main bus line"),
  _Operator('Omio', 'https://www.omio.com', 'Compares buses and flights'),
];

class _TrainBusTab extends StatefulWidget {
  const _TrainBusTab({required this.trip});
  final Trip trip;

  @override
  State<_TrainBusTab> createState() => _TrainBusTabState();
}

class _TrainBusTabState extends State<_TrainBusTab> with AutomaticKeepAliveClientMixin {
  late final TextEditingController _from =
      TextEditingController(text: tripStore.homeCity ?? '');

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _from.dispose();
    super.dispose();
  }

  void _openMaps() {
    final from = _from.text.trim();
    if (from.isEmpty) {
      _say(context, 'Enter where you are starting from.');
      return;
    }
    tripStore.setHomeCity(from);
    final uri = Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'origin': from,
      'destination': widget.trip.destination,
      'travelmode': 'transit',
    });
    _open(context, uri.toString());
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final country = destinationPartsFor(widget.trip.destination).countryCode;
    final operators = switch (country) {
      'CA' => _canadaOperators,
      'MX' => _mexicoOperators,
      null || 'US' => _usOperators,
      _ => _europeOperators,
    };

    return PageBody(
      children: [
        const SectionTitle('Routes and schedules'),
        Text(
          'Google Maps shows which trains and buses run between your city and '
          '${widget.trip.destination}, with times and transfers.',
          style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _from,
          decoration: const InputDecoration(
            labelText: 'Starting from',
            hintText: 'e.g. Atlanta, GA',
            prefixIcon: Icon(Icons.home_outlined),
            border: OutlineInputBorder(),
          ),
          onSubmitted: (_) => _openMaps(),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: _openMaps,
            icon: const Icon(Icons.map_outlined),
            label: const Text('See train & bus options'),
          ),
        ),
        const SectionTitle('Book with the operator'),
        Text(
          "Train and bus companies don't offer booking to apps like jetayu yet, "
          'so tickets are bought on their sites.',
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        for (final op in operators)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(Icons.confirmation_number_outlined),
              title: Text(op.name),
              subtitle: Text(op.note),
              trailing: const Icon(Icons.open_in_new),
              onTap: () => _open(context, op.url),
            ),
          ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => promptExtraCost(context, widget.trip),
          icon: const Icon(Icons.account_balance_wallet_outlined),
          label: const Text('Add ticket cost to my budget'),
        ),
      ],
    );
  }
}

// =========================================================================== //
// Car rental
// =========================================================================== //

const _carCompanies = [
  _Operator('Enterprise', 'https://www.enterprise.com', ''),
  _Operator('Hertz', 'https://www.hertz.com', ''),
  _Operator('Avis', 'https://www.avis.com', ''),
  _Operator('Budget', 'https://www.budget.com', ''),
  _Operator('National', 'https://www.nationalcar.com', ''),
  _Operator('Alamo', 'https://www.alamo.com', ''),
  _Operator('Turo', 'https://turo.com', 'Cars from local owners'),
  _Operator('KAYAK', 'https://www.kayak.com/cars', 'Compares rental companies'),
];

class _CarsTab extends StatefulWidget {
  const _CarsTab({required this.trip});
  final Trip trip;

  @override
  State<_CarsTab> createState() => _CarsTabState();
}

class _CarsTabState extends State<_CarsTab> with AutomaticKeepAliveClientMixin {
  late final TextEditingController _place =
      TextEditingController(text: widget.trip.destination);
  late DateTime _pickup;
  late DateTime _dropoff;
  int _age = 30;
  Future<(List<CarRate>, bool)>? _results;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    final today = DateUtils.dateOnly(DateTime.now());
    _pickup = widget.trip.startDate ?? today.add(const Duration(days: 14));
    _dropoff = widget.trip.endDate ?? _pickup.add(const Duration(days: 3));
  }

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  void _search() {
    setState(() {
      _results = transportApi.searchCars(
        place: _place.text.trim(),
        pickupDate: _pickup,
        dropoffDate: _dropoff,
        driverAge: _age,
      );
    });
  }

  Future<void> _pickDates() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final range = await showDateRangePicker(
      context: context,
      firstDate: today,
      lastDate: today.add(const Duration(days: 330)),
      initialDateRange: DateTimeRange(
        start: _pickup.isBefore(today) ? today : _pickup,
        end: _dropoff.isBefore(today) ? today : _dropoff,
      ),
      helpText: 'Pickup and drop-off',
    );
    if (range == null) return;
    setState(() {
      _pickup = range.start;
      _dropoff = range.end;
    });
  }

  Future<void> _reserve(CarRate rate, bool testMode) async {
    if (!await ensureSignedIn(context, reason: 'Sign in or create a free account to reserve this car.')) {
      return;
    }
    if (!mounted) return;
    final booking = await Navigator.of(context).push<CarBooking>(
      MaterialPageRoute(
        builder: (_) => CarCheckoutScreen(
          rate: rate,
          pickup: _pickup,
          dropoff: _dropoff,
          testMode: testMode,
        ),
      ),
    );
    if (booking == null || !mounted) return;
    tripStore.addCar(widget.trip, booking);
    _say(context, 'Car reserved and added to your trip.');
  }

  Future<void> _cancel(CarBooking b) async {
    try {
      await transportApi.cancelCar(b.bookingId);
      tripStore.markCancelled(b);
      if (mounted) _say(context, 'Car reservation cancelled.');
    } on TransportApiException catch (e) {
      if (mounted) _say(context, e.message);
    }
  }

  Widget _companyLinks(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Rent from a company directly'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in _carCompanies)
              ActionChip(
                avatar: const Icon(Icons.open_in_new, size: 16),
                label: Text(c.name),
                tooltip: c.note.isEmpty ? null : c.note,
                onPressed: () => _open(context, c.url),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text('Booked elsewhere? Add the cost so your budget stays right.',
            style: text.bodySmall),
        TextButton.icon(
          onPressed: () => promptExtraCost(context, widget.trip),
          icon: const Icon(Icons.account_balance_wallet_outlined),
          label: const Text('Add car cost to my budget'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final trip = widget.trip;

    return ListenableBuilder(
      listenable: tripStore,
      builder: (context, _) => PageBody(
        children: [
          if (trip.cars.isNotEmpty) ...[
            const SectionTitle('Your rental cars'),
            for (final c in trip.cars) _BookedCarCard(booking: c, onCancel: () => _cancel(c)),
          ],
          const SectionTitle('Find a rental car'),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  TextField(
                    controller: _place,
                    decoration: const InputDecoration(
                      labelText: 'Pick up near',
                      hintText: 'City or airport, e.g. ATL airport',
                      prefixIcon: Icon(Icons.place_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: _pickDates,
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Dates (10:00 AM pickup and return)',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.date_range),
                            ),
                            child: Text(dateRangeLabel(_pickup, _dropoff)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 120,
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'Driver age',
                            border: OutlineInputBorder(),
                            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<int>(
                              value: _age,
                              isExpanded: true,
                              items: [
                                for (final a in [21, 23, 25, 30, 40, 50, 60, 70])
                                  DropdownMenuItem(
                                    value: a,
                                    child: Text(a == 30 ? '30–65' : '$a'),
                                  ),
                              ],
                              onChanged: (v) => setState(() => _age = v ?? 30),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      onPressed: _search,
                      icon: const Icon(Icons.search),
                      label: const Text('Search cars'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_results != null)
            FutureBuilder<(List<CarRate>, bool)>(
              future: _results,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snapshot.hasError) {
                  final e = snapshot.error;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 12),
                      EmptyState(
                        icon: Icons.car_rental,
                        message: e is TransportApiException
                            ? e.message
                            : "Couldn't search rental cars.",
                        actionLabel: 'Try again',
                        onAction: _search,
                      ),
                      _companyLinks(context),
                    ],
                  );
                }
                final (rates, testMode) = snapshot.data!;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 16),
                    if (testMode) const _TestBanner(),
                    if (rates.isEmpty)
                      const EmptyState(
                        icon: Icons.car_rental,
                        message: 'No cars found for these dates.',
                      )
                    else
                      for (final r in rates)
                        _CarCard(rate: r, onReserve: () => _reserve(r, testMode)),
                    _companyLinks(context),
                  ],
                );
              },
            )
          else
            _companyLinks(context),
        ],
      ),
    );
  }
}

String _accessLabel(String? access) => switch (access) {
      'in_terminal' => 'In the terminal',
      'shuttle' => 'Free shuttle',
      'meet_and_greet' => 'Meet & greet',
      'call_for_pickup' => 'Call for pickup',
      _ => '',
    };

class _CarCard extends StatelessWidget {
  const _CarCard({required this.rate, required this.onReserve});
  final CarRate rate;
  final VoidCallback onReserve;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final r = rate;
    final details = [
      if (r.category != null) r.category!.replaceAll('_', ' '),
      if (r.transmission != null) r.transmission!,
      if (r.seats != null) '${r.seats} seats',
      if (r.bags != null) '${r.bags} bags',
    ].join(' · ');
    final pickup = [
      if (r.pickupName != null) r.pickupName!,
      if (_accessLabel(r.pickupAccess).isNotEmpty) _accessLabel(r.pickupAccess),
    ].join(' · ');

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 96,
              height: 64,
              child: r.image == null
                  ? Icon(Icons.directions_car, size: 40, color: scheme.primary)
                  : Image.network(
                      r.image!,
                      webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) =>
                          Icon(Icons.directions_car, size: 40, color: scheme.primary),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.carName ?? 'Rental car', style: text.titleSmall),
                  if (details.isNotEmpty) Text(details, style: text.bodySmall),
                  Text(
                    [if (r.supplier != null) r.supplier!, if (r.mileage != null) r.mileage!]
                        .join(' · '),
                    style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  if (pickup.isNotEmpty)
                    Text(pickup,
                        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: r.payAtPickup ? Colors.green.shade50 : scheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      r.payAtPickup ? 'Pay at pickup' : 'Pay in advance',
                      style: text.labelSmall?.copyWith(
                        color: r.payAtPickup ? Colors.green.shade800 : scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  moneyLabel(r.total, currency: r.currency),
                  style: text.titleLarge?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text('total', style: text.bodySmall),
                const SizedBox(height: 6),
                Tooltip(
                  message: r.payAtPickup
                      ? 'Reserve now, pay the rental company at pickup'
                      : "Prepaid cars can't be booked in jetayu yet",
                  child: FilledButton(
                    onPressed: r.payAtPickup ? onReserve : null,
                    child: const Text('Reserve'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BookedCarCard extends StatelessWidget {
  const _BookedCarCard({required this.booking, required this.onCancel});
  final CarBooking booking;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final b = booking;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: b.cancelled ? scheme.surfaceContainerHigh : scheme.secondaryContainer,
      child: ListTile(
        leading: const Icon(Icons.directions_car),
        title: Text(
          '${b.rate.supplier ?? 'Rental car'} · ${b.rate.carName ?? ''}',
          style: TextStyle(decoration: b.cancelled ? TextDecoration.lineThrough : null),
        ),
        subtitle: Text(
          [
            if (b.cancelled) 'Cancelled' else 'Reserved${b.testMode ? ' (test)' : ''}',
            if (b.reference != null) 'Ref ${b.reference}',
            '${moneyLabel(b.rate.total, currency: b.rate.currency)} at pickup',
            if (b.pickupDate != null) 'Pickup ${b.pickupDate} ${b.pickupTime ?? ''}'.trim(),
          ].join(' · '),
          style: text.bodySmall,
        ),
        trailing: b.cancelled
            ? null
            : TextButton(onPressed: onCancel, child: const Text('Cancel')),
      ),
    );
  }
}
