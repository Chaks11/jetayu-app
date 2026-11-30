import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/hotel.dart';
import '../models/stay.dart';
import '../models/trip.dart';
import '../services/auth_service.dart';
import '../services/hotels_api.dart';
import '../services/stays_api.dart';
import '../state/trip_store.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'stays_screen.dart';

/// Book one room offer:
///  1. the guest's details,
///  2. the room is held at a confirmed price and LiteAPI's secure payment
///     page opens in the browser (jetayu never sees the card),
///  3. once paid, the booking is confirmed and saved to the trip.
///
/// Pops with true once booked.
class StayCheckoutScreen extends StatefulWidget {
  const StayCheckoutScreen({
    super.key,
    required this.hotel,
    required this.offer,
    required this.trip,
    required this.query,
    required this.rooms,
  });

  final StayHotel hotel;
  final StayOffer offer;
  final Trip trip;
  final HotelsQuery query;
  final int rooms;

  @override
  State<StayCheckoutScreen> createState() => _StayCheckoutScreenState();
}

class _StayCheckoutScreenState extends State<StayCheckoutScreen> with WidgetsBindingObserver {
  final _form = GlobalKey<FormState>();
  final _first = TextEditingController();
  final _last = TextEditingController();
  final _email = TextEditingController(text: authService.email ?? '');
  final _requests = TextEditingController();

  StayCheckout? _checkout;
  StayBooking? _booked;
  bool _busy = false;
  bool _opened = false;
  String? _error;
  Timer? _poll;
  DateTime? _pollUntil;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _first.dispose();
    _last.dispose();
    _email.dispose();
    _requests.dispose();
    super.dispose();
  }

  /// Coming back from the browser: check right away.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _opened && _booked == null) {
      _refreshStatus();
    }
  }

  // ---------------------------------------------------------------- steps
  Future<void> _start() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final c = await staysApi.startCheckout(
        offerId: widget.offer.offerId,
        firstName: _first.text.trim(),
        lastName: _last.text.trim(),
        email: _email.text.trim(),
        rooms: widget.rooms,
        remarks: _requests.text.trim(),
        hotelName: widget.hotel.name,
        hotelImage: widget.hotel.imageUrl,
        hotelAddress: widget.hotel.address,
      );
      if (!mounted) return;
      setState(() {
        _checkout = c;
        _busy = false;
      });
    } on StaysApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
      if (e.needsVerifiedEmail) await _verifyEmailDialog();
    }
  }

  Future<void> _openPayment() async {
    final url = _checkout?.payUrl;
    if (url == null) return;
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!mounted) return;
    if (!ok) {
      setState(() => _error = "Couldn't open the payment page. Copy this link into your browser: $url");
      return;
    }
    setState(() {
      _opened = true;
      _error = null;
    });
    _startPolling();
  }

  void _startPolling() {
    _poll?.cancel();
    _pollUntil = DateTime.now().add(const Duration(minutes: 30));
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _refreshStatus());
  }

  Future<void> _refreshStatus() async {
    final c = _checkout;
    if (c == null || _booked != null) return;
    if (_pollUntil != null && DateTime.now().isAfter(_pollUntil!)) {
      _poll?.cancel();
      return;
    }
    try {
      final latest = await staysApi.checkoutStatus(c.sessionId);
      if (!mounted) return;
      _apply(latest);
    } on StaysApiException {
      // Temporary network trouble: the next tick tries again.
    }
  }

  /// "I've paid" (or, with no payment page, "confirm test booking").
  Future<void> _complete() async {
    final c = _checkout;
    if (c == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final latest = await staysApi.completeCheckout(c.sessionId);
      if (!mounted) return;
      setState(() => _busy = false);
      _apply(latest);
      if (!latest.booked && !latest.failed && latest.message != null) {
        setState(() => _error = latest.message);
      }
    } on StaysApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
      if (e.needsVerifiedEmail) await _verifyEmailDialog();
    }
  }

  void _apply(StayCheckout latest) {
    final payUrl = _checkout?.payUrl;
    setState(() => _checkout = latest.withPayUrl(payUrl));
    if (latest.booked) {
      _poll?.cancel();
      _saveToTrip(latest.booking!, latest.prebook);
    } else if (latest.failed) {
      _poll?.cancel();
    }
  }

  void _saveToTrip(StayBooking booking, StayPrebook pre) {
    if (_booked != null) return;
    final h = widget.hotel;
    final nights = widget.query.checkOut.difference(widget.query.checkIn).inDays;
    final total = booking.priceTotal ?? pre.priceTotal;
    tripStore.setStay(
      widget.trip,
      HotelStay(
        name: booking.hotelName ?? h.name,
        latitude: h.latitude,
        longitude: h.longitude,
        priceTotal: total,
        pricePerNight: nights > 0 ? total / nights : null,
        currency: booking.currency,
        source: 'jetayu',
        hotelId: h.id,
        bookingId: booking.bookingId,
        confirmationCode: booking.confirmationCode,
        bookingStatus: booking.status,
        roomName: booking.roomName ?? pre.roomName ?? widget.offer.roomName,
        refundable: booking.refundable,
        freeCancellationUntil: booking.freeCancellationUntil,
        testBooking: booking.sandbox,
      ),
    );
    setState(() => _booked = booking);
  }

  Future<void> _verifyEmailDialog() async {
    await showDialog<void>(
      context: context,
      builder: (context) => const VerifyEmailDialog(),
    );
    if (mounted && authService.emailVerified) setState(() => _error = null);
  }

  // ---------------------------------------------------------------- UI
  @override
  Widget build(BuildContext context) {
    final booked = _booked;
    final c = _checkout;
    // Mid-payment, "back" asks first: the guest may already have paid.
    final askBeforeLeaving = booked == null && c != null && !c.failed;
    return Scaffold(
      appBar: AppBar(
        title: Text(booked != null
            ? 'Booked'
            : c == null
                ? 'Book your stay'
                : 'Pay for your stay'),
        automaticallyImplyLeading: booked == null && !askBeforeLeaving,
        leading: askBeforeLeaving
            ? IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back),
                onPressed: _confirmLeave,
              )
            : null,
      ),
      body: booked != null
          ? _Confirmation(
              booking: booked,
              hotelName: widget.hotel.name,
              query: widget.query,
              onDone: () => Navigator.of(context).pop(true),
            )
          : c == null
              ? _detailsForm(context)
              : _payment(context, c),
    );
  }

  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave checkout?'),
        content: const Text(
          "If you've already paid, stay here: the booking is being confirmed. "
          "If you haven't paid, you can leave; the room is released automatically.",
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Stay')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Leave')),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop(false);
  }

  Widget _summaryCard(BuildContext context, {StayPrebook? pre}) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final q = widget.query;
    final o = widget.offer;
    final nights = q.checkOut.difference(q.checkIn).inDays.clamp(1, 365);
    final price = pre?.priceTotal ?? o.priceTotal;
    final currency = pre?.currency ?? o.currency;
    final refundable = pre?.refundable ?? o.refundable;
    final deadline = pre?.freeCancellationUntil ?? o.freeCancellationUntil;
    final savings = pre == null ? o.memberSavings : null;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.hotel.name, style: text.titleLarge),
            const SizedBox(height: 4),
            Text(
              [
                pre?.roomName ?? o.roomName,
                if ((pre?.boardName ?? o.boardName) case final board?) board,
                if (widget.rooms > 1) '${widget.rooms} rooms',
              ].join(' · '),
              style: text.bodyMedium,
            ),
            Text(
              '${dateRangeLabel(q.checkIn, q.checkOut)} · $nights '
              '${nights == 1 ? 'night' : 'nights'} · ${q.adults} '
              '${q.adults == 1 ? 'adult' : 'adults'}',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(pre == null ? 'Total' : 'Total (confirmed)', style: text.titleMedium),
                ),
                if (price != null)
                  Text(
                    moneyLabel(price, currency: currency),
                    style: text.headlineSmall?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
            if (savings != null && o.publicPrice != null)
              Text(
                'Member price: ${moneyLabel(savings, currency: currency)} less than the '
                'public rate of ${moneyLabel(o.publicPrice!, currency: currency)}',
                style: text.bodySmall?.copyWith(color: Colors.green.shade700),
              ),
            if (o.priceMatched)
              Text(
                'Price matched to beat another site',
                style: text.bodySmall?.copyWith(color: Colors.green.shade700),
              ),
            if (o.payAtHotel != null)
              Text(
                '+ ${moneyLabel(o.payAtHotel!, currency: o.currency)} taxes/fees '
                'paid at the hotel',
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  refundable ? Icons.event_available : Icons.block,
                  size: 18,
                  color: refundable ? Colors.green.shade700 : scheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    refundable
                        ? 'Free cancellation'
                            '${deadline == null ? '' : ' until ${dateTimeLabel(deadline)}'}'
                        : 'Non-refundable: you pay even if you cancel.',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailsForm(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final namePattern = RegExp(r'^[^\d<>"{}\[\]\\/@#$%^*=+|~`]{1,60}$');
    String? name(String? v) {
      final value = v?.trim() ?? '';
      if (value.isEmpty) return 'Required';
      return namePattern.hasMatch(value) ? null : 'Letters only, as on the ID';
    }

    return Form(
      key: _form,
      child: PageBody(
        children: [
          _summaryCard(context),
          const SectionTitle('Lead guest'),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextFormField(
                  controller: _first,
                  textCapitalization: TextCapitalization.words,
                  autofillHints: const [AutofillHints.givenName],
                  decoration: const InputDecoration(
                    labelText: 'First name',
                    border: OutlineInputBorder(),
                  ),
                  validator: name,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _last,
                  textCapitalization: TextCapitalization.words,
                  autofillHints: const [AutofillHints.familyName],
                  decoration: const InputDecoration(
                    labelText: 'Last name',
                    border: OutlineInputBorder(),
                  ),
                  validator: name,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: const InputDecoration(
              labelText: 'Email (for the confirmation)',
              border: OutlineInputBorder(),
            ),
            validator: (v) {
              final value = v?.trim() ?? '';
              return RegExp(r'^[^@\s<>"]+@[^@\s<>"]+\.[^@\s<>"]+$').hasMatch(value)
                  ? null
                  : 'Enter a valid email';
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _requests,
            maxLength: 300,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Special requests (optional)',
              hintText: 'e.g. quiet room, late arrival',
              border: OutlineInputBorder(),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: scheme.error)),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _busy ? null : _start,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.lock_outline),
              label: Text(_busy ? 'Holding your room…' : 'Continue to secure payment'),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'We hold the room at the confirmed price for 30 minutes while you pay.',
            textAlign: TextAlign.center,
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _payment(BuildContext context, StayCheckout c) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final pre = c.prebook;
    final change = pre.priceChangePercent;
    final notices = <String>[
      if (change.abs() >= 0.5)
        change > 0
            ? 'The price went up ${change.toStringAsFixed(1)}% since you searched.'
            : 'Good news: the price dropped ${(-change).toStringAsFixed(1)}% since you searched.',
      if (pre.cancellationChanged) 'The cancellation policy changed since you searched.',
      if (pre.boardChanged) 'The meal plan changed since you searched.',
    ];
    final price = moneyLabel(pre.priceTotal, currency: pre.currency);

    if (c.failed) {
      return PageBody(
        children: [
          EmptyState(
            icon: Icons.event_busy,
            message: c.message ??
                (c.status == 'expired'
                    ? 'The 30-minute hold ran out. Pick the room again to get a fresh price.'
                    : "This booking couldn't be completed."),
            actionLabel: 'Pick another room',
            onAction: () => Navigator.of(context).pop(false),
          ),
        ],
      );
    }

    return PageBody(
      children: [
        if (pre.sandbox) ...[
          const TestModeBanner(),
          const SizedBox(height: 12),
        ],
        _summaryCard(context, pre: pre),
        for (final n in notices) ...[
          const SizedBox(height: 8),
          Card(
            margin: EdgeInsets.zero,
            color: scheme.secondaryContainer,
            child: ListTile(
              leading: Icon(Icons.info_outline, color: scheme.onSecondaryContainer),
              title: Text(n, style: TextStyle(color: scheme.onSecondaryContainer)),
            ),
          ),
        ],
        if (pre.termsAndConditions != null)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Hotel terms'),
            children: [Text(pre.termsAndConditions!, style: text.bodySmall)],
          ),
        const SizedBox(height: 16),
        if (c.payUrl == null) ...[
          // Sandbox without a payment page: LiteAPI's test card is used.
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _busy ? null : _complete,
              icon: const Icon(Icons.check),
              label: Text(_busy ? 'Booking…' : 'Confirm test booking · $price'),
            ),
          ),
        ] else ...[
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _busy ? null : _openPayment,
              icon: const Icon(Icons.lock_outline),
              label: Text(_opened ? 'Open payment page again' : 'Pay $price securely'),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            pre.sandbox
                ? 'Opens in your browser. Test card: 4242 4242 4242 4242, any future '
                    'date, any 3-digit code.'
                : 'Opens in your browser. Card payment is handled by our booking '
                    'partner LiteAPI; jetayu never sees your card number.',
            textAlign: TextAlign.center,
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (_opened) ...[
            const SizedBox(height: 20),
            const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 12),
                Flexible(child: Text('Waiting for your payment…')),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : _complete,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.task_alt),
              label: const Text("I've paid, confirm my booking"),
            ),
          ],
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: scheme.error), textAlign: TextAlign.center),
        ],
      ],
    );
  }
}

/// Asks the user to confirm their email before booking.
class VerifyEmailDialog extends StatefulWidget {
  const VerifyEmailDialog({super.key});

  @override
  State<VerifyEmailDialog> createState() => _VerifyEmailDialogState();
}

class _VerifyEmailDialogState extends State<VerifyEmailDialog> {
  bool _busy = false;
  String? _note;

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      await action();
    } on AuthException catch (e) {
      _note = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Verify your email'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'To protect bookings, jetayu needs a verified email. We sent a link to '
            '${authService.email ?? 'your email'}. Open it, then tap "I\'ve verified".',
          ),
          if (_note != null) ...[
            const SizedBox(height: 12),
            Text(_note!),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy
              ? null
              : () => _run(() async {
                    await authService.sendVerificationEmail();
                    _note = 'Sent. Check your inbox and spam folder.';
                  }),
          child: const Text('Resend email'),
        ),
        FilledButton(
          onPressed: _busy
              ? null
              : () => _run(() async {
                    final ok = await authService.checkVerified();
                    if (ok) {
                      if (context.mounted) Navigator.of(context).pop();
                    } else {
                      _note = "Not verified yet. Open the link in the email first.";
                    }
                  }),
          child: const Text("I've verified"),
        ),
      ],
    );
  }
}

class _Confirmation extends StatefulWidget {
  const _Confirmation({
    required this.booking,
    required this.hotelName,
    required this.query,
    required this.onDone,
  });

  final StayBooking booking;
  final String hotelName;
  final HotelsQuery query;
  final VoidCallback onDone;

  @override
  State<_Confirmation> createState() => _ConfirmationState();
}

class _ConfirmationState extends State<_Confirmation> {
  bool _loadingReceipt = false;
  String? _receiptError;

  Future<void> _receipt() async {
    setState(() {
      _loadingReceipt = true;
      _receiptError = null;
    });
    try {
      final url = await staysApi.receiptUrl(widget.booking.bookingId);
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } on StaysApiException catch (e) {
      _receiptError = e.message;
    }
    if (mounted) setState(() => _loadingReceipt = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final b = widget.booking;
    final deadline = b.freeCancellationUntil;

    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 140,
                child: Text(label,
                    style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
              ),
              Expanded(child: SelectableText(value, style: text.bodyLarge)),
            ],
          ),
        );

    return PageBody(
      children: [
        const SizedBox(height: 8),
        Icon(Icons.check_circle, size: 72, color: Colors.green.shade600),
        const SizedBox(height: 12),
        Text(
          b.sandbox ? 'Test booking confirmed' : "You're booked!",
          style: text.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 4),
        Text(
          b.sandbox
              ? 'This was a sandbox booking: no real money moved and no real '
                  'reservation exists.'
              : 'Keep your booking ID. Your receipt and invoice are below.',
          textAlign: TextAlign.center,
          style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 20),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                row('Hotel', b.hotelName ?? widget.hotelName),
                if (b.roomName != null) row('Room', b.roomName!),
                row('Dates', dateRangeLabel(widget.query.checkIn, widget.query.checkOut)),
                if (b.priceTotal != null)
                  row('Total paid', moneyLabel(b.priceTotal!, currency: b.currency)),
                row('Booking ID', b.bookingId),
                row(
                  'Hotel confirmation',
                  b.confirmationCode ?? 'The hotel will send it shortly',
                ),
                if (b.status != null) row('Status', b.status!),
                row(
                  'Cancellation',
                  b.refundable
                      ? 'Free${deadline == null ? '' : ' until ${dateTimeLabel(deadline)}'}'
                      : 'Non-refundable',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _loadingReceipt ? null : _receipt,
          icon: const Icon(Icons.receipt_long_outlined),
          label: Text(_loadingReceipt ? 'Opening…' : 'Receipt & invoice'),
        ),
        if (_receiptError != null)
          Text(_receiptError!, style: TextStyle(color: scheme.error), textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(
          'Saved to your trip. You can cancel it from Stays.',
          textAlign: TextAlign.center,
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        FilledButton(onPressed: widget.onDone, child: const Text('Done')),
      ],
    );
  }
}
