import 'package:flutter/material.dart';

import '../models/trip.dart';
import '../state/trip_store.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

class TripDetailScreen extends StatelessWidget {
  const TripDetailScreen({super.key, required this.tripId});
  final String tripId;

  Future<void> _pickDates(BuildContext context, Trip trip) async {
    final today = DateUtils.dateOnly(DateTime.now());
    // Allow an existing start date in the past so the picker doesn't fail
    // when you reopen an older trip.
    final first = (trip.startDate != null && trip.startDate!.isBefore(today))
        ? trip.startDate!
        : today;

    final range = await showDateRangePicker(
      context: context,
      firstDate: first,
      lastDate: DateTime(today.year + 2, today.month, today.day),
      initialDateRange: trip.hasDates
          ? DateTimeRange(start: trip.startDate!, end: trip.endDate!)
          : null,
      helpText: 'Select travel dates',
    );
    if (range != null) {
      tripStore.setDates(trip, range.start, range.end);
    }
  }

  Future<void> _addActivity(BuildContext context, Trip trip, int day) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _AddActivityDialog(dayNumber: day + 1),
    );
    if (text != null && text.trim().isNotEmpty) {
      tripStore.addActivity(trip, day, text.trim());
    }
  }

  Future<void> _confirmDelete(BuildContext context, Trip trip) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${trip.destination}?'),
        content: const Text('This removes the trip and its itinerary.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      Navigator.of(context).pop();
      tripStore.remove(trip.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: tripStore,
      builder: (context, _) {
        final trip = tripStore.byId(tripId);
        // The trip was just deleted and this screen is closing.
        if (trip == null) return const Scaffold(body: SizedBox.shrink());

        final scheme = Theme.of(context).colorScheme;
        final text = Theme.of(context).textTheme;

        return Scaffold(
          appBar: AppBar(
            title: Text(trip.destination),
            actions: [
              IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Delete trip',
                onPressed: () => _confirmDelete(context, trip),
              ),
            ],
          ),
          body: PageBody(
            children: [
              Card(
                margin: EdgeInsets.zero,
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(Icons.calendar_month_outlined,
                          color: scheme.primary),
                      title: const Text('Dates'),
                      subtitle: Text(
                        trip.hasDates
                            ? dateRangeLabel(trip.startDate!, trip.endDate!)
                            : 'Not set',
                      ),
                      trailing: TextButton(
                        onPressed: () => _pickDates(context, trip),
                        child: Text(trip.hasDates ? 'Change' : 'Set dates'),
                      ),
                    ),
                    Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: scheme.outlineVariant,
                    ),
                    ListTile(
                      leading:
                          Icon(Icons.group_outlined, color: scheme.primary),
                      title: const Text('Travelers'),
                      subtitle: Text(travelersLabel(trip.travelers)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.remove),
                            tooltip: 'Fewer travelers',
                            onPressed: trip.travelers > 1
                                ? () => tripStore.setTravelers(
                                    trip, trip.travelers - 1)
                                : null,
                          ),
                          Text('${trip.travelers}', style: text.titleMedium),
                          IconButton(
                            icon: const Icon(Icons.add),
                            tooltip: 'More travelers',
                            onPressed: trip.travelers < 20
                                ? () => tripStore.setTravelers(
                                    trip, trip.travelers + 1)
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SectionTitle('Itinerary'),
              if (!trip.hasDates)
                EmptyState(
                  icon: Icons.event_note_outlined,
                  message: 'Set your travel dates to plan each day.',
                  actionLabel: 'Set dates',
                  onAction: () => _pickDates(context, trip),
                )
              else
                for (var day = 0; day < trip.dayCount; day++)
                  _DayCard(
                    trip: trip,
                    day: day,
                    onAdd: () => _addActivity(context, trip, day),
                  ),
            ],
          ),
        );
      },
    );
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard({required this.trip, required this.day, required this.onAdd});

  final Trip trip;
  final int day;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final activities = trip.activitiesFor(day);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Day ${day + 1}', style: text.titleMedium),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    dayLabel(trip.dayDate(day)),
                    style: text.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
                TextButton.icon(
                  onPressed: onAdd,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add activity'),
                ),
              ],
            ),
            if (activities.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  'Nothing planned yet.',
                  style:
                      text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
              )
            else
              for (final (i, activity) in activities.indexed)
                Row(
                  children: [
                    Icon(Icons.circle, size: 8, color: scheme.primary),
                    const SizedBox(width: 12),
                    Expanded(child: Text(activity, style: text.bodyLarge)),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      tooltip: 'Remove activity',
                      onPressed: () =>
                          tripStore.removeActivity(trip, day, i),
                    ),
                  ],
                ),
          ],
        ),
      ),
    );
  }
}

class _AddActivityDialog extends StatefulWidget {
  const _AddActivityDialog({required this.dayNumber});
  final int dayNumber;

  @override
  State<_AddActivityDialog> createState() => _AddActivityDialogState();
}

class _AddActivityDialogState extends State<_AddActivityDialog> {
  final _controller = TextEditingController();

  void _submit() => Navigator.of(context).pop(_controller.text);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Add to day ${widget.dayNumber}'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        decoration: const InputDecoration(hintText: 'e.g. Freedom Trail walk'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Add')),
      ],
    );
  }
}
