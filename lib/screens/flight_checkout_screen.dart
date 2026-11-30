import 'package:flutter/material.dart';

import '../models/transport.dart';
import '../services/transport_api.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

/// Travelers' details and booking for one flight offer.
/// Pops with the [FlightBooking] once booked.
class FlightCheckoutScreen extends StatefulWidget {
  const FlightCheckoutScreen({
    super.key,
    required this.offer,
    required this.passengerIds,
    required this.testMode,
  });

  final FlightOffer offer;

  /// From the search; one per traveler.
  final List<String> passengerIds;
  final bool testMode;

  @override
  State<FlightCheckoutScreen> createState() => _FlightCheckoutScreenState();
}

class _Traveler {
  String title = 'mr';
  String gender = 'm';
  final first = TextEditingController();
  final last = TextEditingController();
  DateTime? born;

  void dispose() {
    first.dispose();
    last.dispose();
  }
}

class _FlightCheckoutScreenState extends State<FlightCheckoutScreen> {
  final _form = GlobalKey<FormState>();
  late final List<_Traveler> _travelers = [
    for (final _ in widget.passengerIds) _Traveler(),
  ];
  final _email = TextEditingController();
  final _phone = TextEditingController(text: '+1 ');
  bool _booking = false;
  String? _error;
  FlightBooking? _booked;

  @override
  void dispose() {
    for (final t in _travelers) {
      t.dispose();
    }
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _pickBirthday(_Traveler t) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(now.year - 110),
      lastDate: now,
      initialDate: t.born ?? DateTime(now.year - 30, 1, 1),
      initialDatePickerMode: DatePickerMode.year,
      helpText: 'Date of birth',
    );
    if (picked != null) setState(() => t.born = picked);
  }

  Future<void> _book() async {
    if (_booking) return;
    final valid = _form.currentState?.validate() ?? false;
    final missingBirthday = _travelers.any((t) => t.born == null);
    if (!valid || missingBirthday) {
      setState(() => _error = missingBirthday ? 'Add a date of birth for each traveler.' : null);
      return;
    }
    setState(() {
      _booking = true;
      _error = null;
    });
    try {
      final passengers = [
        for (var i = 0; i < _travelers.length; i++)
          {
            'id': widget.passengerIds[i],
            'title': _travelers[i].title,
            'gender': _travelers[i].gender,
            'givenName': _travelers[i].first.text.trim(),
            'familyName': _travelers[i].last.text.trim(),
            'bornOn': TransportApi.isoDate(_travelers[i].born!),
            // The lead traveler's contact details are used for everyone.
            'email': _email.text.trim(),
            'phone': _phone.text.trim(),
          },
      ];
      final booking = await transportApi.bookFlight(widget.offer.id, passengers);
      if (!mounted) return;
      setState(() {
        _booked = booking;
        _booking = false;
      });
    } on TransportApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _booking = false;
        _error = e.expired ? '${e.message} Go back to pick another flight.' : e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final booked = _booked;
    return Scaffold(
      appBar: AppBar(
        title: Text(booked == null ? 'Book your flight' : 'Flight booked'),
        automaticallyImplyLeading: booked == null,
      ),
      body: booked == null ? _checkout(context) : _confirmation(context, booked),
    );
  }

  Widget _checkout(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final o = widget.offer;

    return Form(
      key: _form,
      child: PageBody(
        children: [
          if (widget.testMode)
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              color: scheme.tertiaryContainer,
              child: ListTile(
                leading: Icon(Icons.science_outlined, color: scheme.onTertiaryContainer),
                title: Text(
                  'Test booking: nothing is charged and no real ticket is issued.',
                  style: TextStyle(color: scheme.onTertiaryContainer),
                ),
              ),
            ),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(o.airline ?? 'Flight', style: text.titleLarge),
                  for (final s in o.slices)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '${s.from} → ${s.to} · '
                        '${s.departAt == null ? '' : '${shortDate(s.departAt!)} ${clockLabel(s.departAt!.hour * 60 + s.departAt!.minute)}'}'
                        ' · ${s.stops == 0 ? 'Nonstop' : '${s.stops} stop${s.stops > 1 ? 's' : ''}'}'
                        '${s.fareBrand == null ? '' : ' · ${s.fareBrand}'}',
                        style: text.bodyMedium,
                      ),
                    ),
                  const Divider(height: 24),
                  Row(
                    children: [
                      Expanded(child: Text('Total', style: text.titleMedium)),
                      Text(
                        moneyLabel(o.total, currency: o.currency),
                        style: text.headlineSmall?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    'For ${_travelers.length} '
                    '${_travelers.length == 1 ? 'traveler' : 'travelers'}, taxes included. '
                    'The airline confirms the final price when you book.',
                    style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          for (var i = 0; i < _travelers.length; i++) ...[
            SectionTitle(i == 0 ? 'Traveler 1 (lead)' : 'Traveler ${i + 1}'),
            _travelerForm(context, _travelers[i]),
          ],
          const SectionTitle('Contact details'),
          TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'Email (the airline sends updates here)',
              border: OutlineInputBorder(),
            ),
            validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v?.trim() ?? '')
                ? null
                : 'Enter a valid email',
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Mobile phone with country code',
              hintText: '+1 404 555 1234',
              border: OutlineInputBorder(),
            ),
            validator: (v) {
              final digits = (v ?? '').replaceAll(RegExp(r'[\s\-()]'), '');
              return RegExp(r'^\+[1-9][0-9]{6,14}$').hasMatch(digits)
                  ? null
                  : 'Start with + and the country code';
            },
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: scheme.error)),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _booking || !widget.testMode ? null : _book,
              icon: _booking
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.lock_outline),
              label: Text(
                _booking
                    ? 'Booking…'
                    : widget.testMode
                        ? 'Confirm test booking · ${moneyLabel(o.total, currency: o.currency)}'
                        : 'Payment coming soon',
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Names must match each traveler\'s passport or ID exactly.',
            textAlign: TextAlign.center,
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _travelerForm(BuildContext context, _Traveler t) {
    InputDecoration box(String label) =>
        InputDecoration(labelText: label, border: const OutlineInputBorder());
    String? requiredField(String? v) => (v == null || v.trim().isEmpty) ? 'Required' : null;

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: InputDecorator(
                decoration: box('Title').copyWith(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: t.title,
                    isExpanded: true,
                    items: const [
                      DropdownMenuItem(value: 'mr', child: Text('Mr')),
                      DropdownMenuItem(value: 'ms', child: Text('Ms')),
                      DropdownMenuItem(value: 'mrs', child: Text('Mrs')),
                      DropdownMenuItem(value: 'miss', child: Text('Miss')),
                      DropdownMenuItem(value: 'dr', child: Text('Dr')),
                    ],
                    onChanged: (v) => setState(() => t.title = v ?? 'mr'),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: InputDecorator(
                decoration: box('Gender (as on ID)').copyWith(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: t.gender,
                    isExpanded: true,
                    items: const [
                      DropdownMenuItem(value: 'm', child: Text('Male')),
                      DropdownMenuItem(value: 'f', child: Text('Female')),
                    ],
                    onChanged: (v) => setState(() => t.gender = v ?? 'm'),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextFormField(
                controller: t.first,
                textCapitalization: TextCapitalization.words,
                decoration: box('First name'),
                validator: requiredField,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: t.last,
                textCapitalization: TextCapitalization.words,
                decoration: box('Last name'),
                validator: requiredField,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        InkWell(
          onTap: () => _pickBirthday(t),
          child: InputDecorator(
            decoration: box('Date of birth').copyWith(suffixIcon: const Icon(Icons.cake_outlined)),
            child: Text(
              t.born == null
                  ? 'Choose'
                  : '${t.born!.month}/${t.born!.day}/${t.born!.year}',
            ),
          ),
        ),
      ],
    );
  }

  Widget _confirmation(BuildContext context, FlightBooking b) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return PageBody(
      children: [
        const SizedBox(height: 8),
        Icon(Icons.check_circle, size: 72, color: Colors.green.shade600),
        const SizedBox(height: 12),
        Text(
          b.testMode ? 'Test flight booked' : "You're booked!",
          style: text.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 4),
        Text(
          b.testMode
              ? 'This was a test booking: nothing was charged and no ticket exists.'
              : 'The airline will email your e-ticket.',
          textAlign: TextAlign.center,
          style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${b.airline ?? 'Flight'} · ${b.route}', style: text.titleMedium),
                const SizedBox(height: 8),
                SelectableText(
                  'Confirmation code: ${b.bookingReference ?? 'pending'}',
                  style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text('Total: ${moneyLabel(b.total, currency: b.currency)}'),
                Text('Order: ${b.orderId}', style: text.bodySmall),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(b),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
