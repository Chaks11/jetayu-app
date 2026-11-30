import 'package:flutter/material.dart';

import '../models/activity.dart';
import '../models/budget.dart';
import '../models/trip.dart';
import '../state/trip_store.dart';
import '../utils/format.dart';

double? _parseMoney(String text) {
  final cleaned = text.replaceAll(RegExp(r'[^0-9.]'), '');
  return cleaned.isEmpty ? null : double.tryParse(cleaned);
}

/// Asks for the trip budget. Returns false if cancelled.
Future<void> editTripBudget(BuildContext context, Trip trip) async {
  final controller = TextEditingController(
    text: trip.budget == null ? '' : trip.budget!.toStringAsFixed(0),
  );
  final result = await showDialog<(bool, double?)>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Trip budget'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Total for the whole trip',
              prefixText: r'$ ',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (v) => Navigator.of(ctx).pop((true, _parseMoney(v))),
          ),
          const SizedBox(height: 8),
          Text(
            'Include everyone traveling. jetayu adds up the hotel, '
            'activities and any other costs you enter, and warns you '
            'before you go over.',
            style: Theme.of(ctx).textTheme.bodySmall,
          ),
        ],
      ),
      actions: [
        if (trip.budget != null)
          TextButton(
            onPressed: () => Navigator.of(ctx).pop((true, null)),
            child: const Text('Remove budget'),
          ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(ctx).pop((true, _parseMoney(controller.text))),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  controller.dispose();
  if (result == null) return;
  final (save, amount) = result;
  if (save) tripStore.setBudget(trip, amount);
}

/// Adds a hand-entered cost (flights, car rental...).
Future<void> promptExtraCost(BuildContext context, Trip trip) async {
  final label = TextEditingController();
  final amount = TextEditingController();
  var category = BudgetCategory.flights;

  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: const Text('Add a cost'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final c in BudgetCategory.values)
                  ChoiceChip(
                    label: Text(c.label),
                    selected: category == c,
                    onSelected: (_) => setState(() => category = c),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: label,
              decoration: const InputDecoration(
                labelText: 'Description (optional)',
                hintText: 'e.g. Delta round trip',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Amount for the whole group',
                prefixText: r'$ ',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Add'),
          ),
        ],
      ),
    ),
  );

  final value = _parseMoney(amount.text);
  final text = label.text.trim();
  label.dispose();
  amount.dispose();
  if (saved != true || value == null || value <= 0) return;
  tripStore.addExtraCost(trip, text.isEmpty ? category.label : text, value, category);
}

/// The trip's budget: total planned against the budget, what it's made
/// of, and what to cut when it's over.
class BudgetCard extends StatelessWidget {
  const BudgetCard({super.key, required this.trip});
  final Trip trip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final b = budgetFor(trip);
    final remaining = b.remaining;
    final over = b.isOver;
    final fraction = b.usedFraction;

    Widget line(String label, double amount, {String? note, VoidCallback? onRemove}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: label),
                    if (note != null)
                      TextSpan(
                        text: '  $note',
                        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                  ]),
                ),
              ),
              Text(moneyLabel(amount), style: text.bodyLarge),
              if (onRemove != null)
                IconButton(
                  icon: const Icon(Icons.close, size: 16),
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Remove cost',
                  onPressed: onRemove,
                )
              else
                const SizedBox(width: 40),
            ],
          ),
        );

    final stay = trip.stay;
    final cuts = over ? biggestCosts(trip) : <(int, Activity, double)>[];

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.account_balance_wallet_outlined, color: scheme.primary),
                const SizedBox(width: 12),
                Expanded(child: Text('Budget', style: text.titleMedium)),
                TextButton(
                  onPressed: () => editTripBudget(context, trip),
                  child: Text(trip.budget == null ? 'Set budget' : 'Change'),
                ),
              ],
            ),
            if (trip.budget != null && fraction != null) ...[
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: fraction.clamp(0.0, 1.0),
                    minHeight: 10,
                    backgroundColor: scheme.surfaceContainerHighest,
                    color: over
                        ? scheme.error
                        : fraction > 0.9
                            ? Colors.orange.shade700
                            : scheme.primary,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                over
                    ? '${moneyLabel(b.total)} planned: ${moneyLabel(-remaining!)} over your '
                        '${moneyLabel(b.budget!)} budget'
                    : '${moneyLabel(b.total)} of ${moneyLabel(b.budget!)} planned · '
                        '${moneyLabel(remaining!)} left',
                style: text.bodyLarge?.copyWith(
                  color: over ? scheme.error : null,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ] else
              Padding(
                padding: const EdgeInsets.only(right: 8, bottom: 4),
                child: Text(
                  b.total > 0
                      ? '${moneyLabel(b.total)} planned so far. Set a budget to get '
                          'warnings before you overspend.'
                      : 'Set a budget and jetayu will warn you when plans go over it.',
                  style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            const Divider(height: 20),
            line(
              'Stay',
              b.stay,
              note: stay == null
                  ? 'no hotel yet'
                  : stay.isBooked
                      ? 'booked'
                      : 'estimate',
            ),
            line(
              'Activities',
              b.activities,
              note: [
                if (b.unpriced > 0) '${b.unpriced} not priced',
                if (trip.travelers > 1) 'for ${trip.travelers} travelers',
              ].join(' · ').ifEmpty(null),
            ),
            if (b.transport > 0)
              line('Flights & cars', b.transport, note: 'booked in jetayu'),
            for (final e in trip.extraCosts)
              line(
                e.label,
                e.amount,
                note: e.label == e.category.label ? null : e.category.label,
                onRemove: () => tripStore.removeExtraCost(trip, e.id),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => promptExtraCost(context, trip),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add flights, car, other costs'),
              ),
            ),
            if (over) ...[
              const Divider(height: 16),
              Text('To get back on budget', style: text.titleSmall),
              const SizedBox(height: 4),
              for (final (day, a, total) in cuts)
                Text('• Skip ${a.title} on day ${day + 1}: saves ${moneyLabel(total)}'),
              if (stay != null && !stay.isBooked && b.stay > 0)
                const Text('• Choose a cheaper hotel in Stays'),
              if (b.estimated)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Some figures are estimates. Tap an activity to enter its real price.',
                    style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

extension on String {
  /// The string, or [fallback] when it's empty.
  String? ifEmpty(String? fallback) => isEmpty ? fallback : this;
}
