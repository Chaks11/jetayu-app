import 'package:flutter/material.dart';

import '../models/transport.dart';
import '../services/transport_api.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

/// Driver details and reservation for a pay-at-pickup rental car.
/// Pops with the [CarBooking] once reserved.
class CarCheckoutScreen extends StatefulWidget {
  const CarCheckoutScreen({
    super.key,
    required this.rate,
    required this.pickup,
    required this.dropoff,
    required this.testMode,
  });

  final CarRate rate;
  final DateTime pickup;
  final DateTime dropoff;
  final bool testMode;

  @override
  State<CarCheckoutScreen> createState() => _CarCheckoutScreenState();
}

class _CarCheckoutScreenState extends State<CarCheckoutScreen> {
  final _form = GlobalKey<FormState>();
  final _first = TextEditingController();
  final _last = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController(text: '+1 ');
  DateTime? _born;
  bool _booking = false;
  String? _error;
  CarBooking? _booked;

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _pickBirthday() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(now.year - 100),
      lastDate: DateTime(now.year - 18, now.month, now.day),
      initialDate: _born ?? DateTime(now.year - 35, 1, 1),
      initialDatePickerMode: DatePickerMode.year,
      helpText: "Driver's date of birth",
    );
    if (picked != null) setState(() => _born = picked);
  }

  Future<void> _reserve() async {
    if (_booking) return;
    final valid = _form.currentState?.validate() ?? false;
    if (!valid || _born == null) {
      setState(() => _error = _born == null ? "Add the driver's date of birth." : null);
      return;
    }
    setState(() {
      _booking = true;
      _error = null;
    });
    try {
      final booking = await transportApi.bookCar(widget.rate, {
        'givenName': _first.text.trim(),
        'familyName': _last.text.trim(),
        'email': _email.text.trim(),
        'phone': _phone.text.trim(),
        'dateOfBirth': TransportApi.isoDate(_born!),
      });
      if (!mounted) return;
      setState(() {
        _booked = booking;
        _booking = false;
      });
    } on TransportApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _booking = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final booked = _booked;
    return Scaffold(
      appBar: AppBar(
        title: Text(booked == null ? 'Reserve your car' : 'Car reserved'),
        automaticallyImplyLeading: booked == null,
      ),
      body: booked == null ? _checkout(context) : _confirmation(context, booked),
    );
  }

  Widget _checkout(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final r = widget.rate;
    InputDecoration box(String label) =>
        InputDecoration(labelText: label, border: const OutlineInputBorder());
    String? requiredField(String? v) => (v == null || v.trim().isEmpty) ? 'Required' : null;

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
                  'Test reservation: no real car is held.',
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
                  Text(r.carName ?? 'Rental car', style: text.titleLarge),
                  Text(
                    [if (r.supplier != null) r.supplier!, if (r.mileage != null) r.mileage!]
                        .join(' · '),
                    style: text.bodyMedium,
                  ),
                  if (r.pickupName != null) Text('Pickup: ${r.pickupName}'),
                  Text(
                    '${dateRangeLabel(widget.pickup, widget.dropoff)}, 10:00 AM pickup and return',
                    style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const Divider(height: 24),
                  Row(
                    children: [
                      Expanded(child: Text('Pay at pickup', style: text.titleMedium)),
                      Text(
                        moneyLabel(r.total, currency: r.currency),
                        style: text.headlineSmall?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    'Nothing is charged now. Bring the driver\'s license and a credit '
                    'card in the driver\'s name to the counter.',
                    style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          const SectionTitle('Driver'),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextFormField(
                  controller: _first,
                  textCapitalization: TextCapitalization.words,
                  decoration: box('First name'),
                  validator: requiredField,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _last,
                  textCapitalization: TextCapitalization.words,
                  decoration: box('Last name'),
                  validator: requiredField,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          InkWell(
            onTap: _pickBirthday,
            child: InputDecorator(
              decoration: box('Date of birth').copyWith(suffixIcon: const Icon(Icons.cake_outlined)),
              child: Text(_born == null ? 'Choose' : '${_born!.month}/${_born!.day}/${_born!.year}'),
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: box('Email'),
            validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v?.trim() ?? '')
                ? null
                : 'Enter a valid email',
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: box('Mobile phone with country code'),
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
              onPressed: _booking ? null : _reserve,
              icon: _booking
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check),
              label: Text(_booking ? 'Reserving…' : 'Reserve, pay at pickup'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _confirmation(BuildContext context, CarBooking b) {
    final text = Theme.of(context).textTheme;
    return PageBody(
      children: [
        const SizedBox(height: 8),
        Icon(Icons.check_circle, size: 72, color: Colors.green.shade600),
        const SizedBox(height: 12),
        Text(
          b.testMode ? 'Test car reserved' : 'Car reserved!',
          style: text.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${b.rate.supplier ?? 'Rental car'} · ${b.rate.carName ?? ''}',
                    style: text.titleMedium),
                const SizedBox(height: 8),
                SelectableText(
                  'Reference: ${b.reference ?? 'pending'}',
                  style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text('Pay at pickup: ${moneyLabel(b.rate.total, currency: b.rate.currency)}'),
                if (b.pickupDate != null)
                  Text('Pickup ${b.pickupDate} ${b.pickupTime ?? ''}'.trim()),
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
