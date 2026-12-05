import 'package:flutter/material.dart';

import '../models/activity.dart';
import '../models/budget.dart';
import '../models/trip.dart';
import '../models/trip_type.dart';
import '../services/day_planner.dart';
import '../state/trip_store.dart';
import '../utils/format.dart';
import '../widgets/account_button.dart';
import '../widgets/budget_card.dart';
import '../widgets/common.dart';
import '../widgets/schedule_activity.dart';
import '../widgets/weather_card.dart';
import 'activity_picker_screen.dart';
import 'getting_there_screen.dart';
import 'road_trip_screen.dart';
import 'stays_screen.dart';

/// "1 flight booked · 1 rental car" or a prompt when nothing is booked.
String _transportSummary(Trip trip) {
  final flights = trip.flights.where((f) => !f.cancelled).length;
  final cars = trip.cars.where((c) => !c.cancelled).length;
  if (flights == 0 && cars == 0) return 'Flights, trains, buses and rental cars';
  return [
    if (flights > 0) '$flights ${flights == 1 ? 'flight' : 'flights'} booked',
    if (cars > 0) '$cars rental ${cars == 1 ? 'car' : 'cars'}',
  ].join(' · ');
}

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

  /// Opens Explore for this day. Whatever is chosen there comes back here,
  /// then the time dialog checks travel against the rest of the day.
  Future<void> _addActivity(BuildContext context, Trip trip, int day) async {
    tripStore.select(trip.id); // Explore shows the selected trip.
    final draft = await Navigator.of(context).push<Activity>(
      MaterialPageRoute(
        builder: (_) => ActivityPickerScreen(trip: trip, day: day),
      ),
    );
    if (draft == null || !context.mounted) return;
    await planActivity(context, trip: trip, day: day, draft: draft);
  }

  void _openStays(BuildContext context, Trip trip) {
    tripStore.select(trip.id);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: Text('Stays in ${trip.destination}'),
            actions: const [AccountButton()],
          ),
          body: const StaysScreen(),
        ),
      ),
    );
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
        final stay = trip.stay;

        Widget divider() => Divider(
              height: 1,
              indent: 16,
              endIndent: 16,
              color: scheme.outlineVariant,
            );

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
                    divider(),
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
                    divider(),
                    ListTile(
                      leading: Icon(trip.type.icon, color: scheme.primary),
                      title: const Text('Trip type'),
                      subtitle: const Text('Shapes what Explore suggests first'),
                      trailing: DropdownButtonHideUnderline(
                        child: DropdownButton<TripType>(
                          value: trip.type,
                          items: [
                            for (final t in TripType.values)
                              DropdownMenuItem(value: t, child: Text(t.label)),
                          ],
                          onChanged: (t) {
                            if (t != null) tripStore.setTripType(trip, t);
                          },
                        ),
                      ),
                    ),
                    divider(),
                    ListTile(
                      leading: Icon(Icons.flight_takeoff, color: scheme.primary),
                      title: const Text('Getting there'),
                      subtitle: Text(_transportSummary(trip)),
                      trailing: TextButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => GettingThereScreen(trip: trip)),
                        ),
                        child: Text(
                          trip.flights.isEmpty && trip.cars.isEmpty ? 'Plan' : 'View',
                        ),
                      ),
                    ),
                    divider(),
                    ListTile(
                      leading: Icon(Icons.directions_car_outlined, color: scheme.primary),
                      title: const Text('Drive there'),
                      subtitle: const Text('Route map with food, gas, pharmacy and more along the way'),
                      trailing: TextButton(
                        onPressed: () => openRoadTrip(context, to: trip.destination),
                        child: const Text('Map'),
                      ),
                    ),
                    divider(),
                    ListTile(
                      leading: Icon(Icons.hotel_outlined, color: scheme.primary),
                      title: const Text('Stay'),
                      subtitle: Text(
                        stay == null
                            ? 'Not chosen'
                            : [
                                stay.name,
                                if (stay.isBooked)
                                  stay.isCancelled
                                      ? 'Cancelled'
                                      : 'Booked${stay.testBooking ? ' (test)' : ''}'
                                  else if (stay.pricePerNight != null)
                                  '${moneyLabel(stay.pricePerNight!, currency: stay.currency)}/night',
                                if (!stay.isBooked && stay.source != null)
                                  'via ${stay.source}',
                              ].join(' · '),
                      ),
                      trailing: TextButton(
                        onPressed: () => _openStays(context, trip),
                        child: Text(stay == null ? 'Find hotels' : 'Change'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              WeatherCard(trip: trip),
              const SizedBox(height: 12),
              BudgetCard(trip: trip),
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
                  DayPlanCard(
                    key: ValueKey('day-$day'),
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

/// One day of the itinerary: activities in time order, the drive between
/// each pair, and a warning with a one-tap fix when you can't make it.
class DayPlanCard extends StatefulWidget {
  const DayPlanCard({
    super.key,
    required this.trip,
    required this.day,
    required this.onAdd,
  });

  final Trip trip;
  final int day;
  final VoidCallback onAdd;

  @override
  State<DayPlanCard> createState() => _DayPlanCardState();
}

class _DayPlanCardState extends State<DayPlanCard> {
  String? _signature;
  Future<DayAnalysis>? _analysis;

  /// Recomputes travel only when the day's plan (or its date) changed.
  void _sync(List<Activity> activities) {
    final date = widget.trip.dayDate(widget.day);
    final signature = '${date.toIso8601String()}|${daySignature(activities)}';
    if (signature == _signature) return;
    _signature = signature;
    _analysis = analyzeDay(activities, date);
  }

  Future<void> _applyFix(PlanFix fix) async {
    tripStore.reschedule(
      widget.trip,
      widget.day,
      fix.activity.id,
      startMinutes: fix.newStart,
      durationMinutes: fix.newDuration,
    );
    // The change can make the next activity late; offer to fix that too.
    await offerFixes(context, widget.trip, widget.day, fix.activity.id);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final trip = widget.trip;
    final day = widget.day;
    final activities = trip.activitiesFor(day);
    _sync(activities);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
        child: FutureBuilder<DayAnalysis>(
          future: _analysis,
          builder: (context, snapshot) {
            final done = snapshot.connectionState == ConnectionState.done;
            final analysis = done ? snapshot.data : null;
            final clashes = analysis?.conflicts.length ?? 0;
            final dayCost = budgetFor(trip).perDay[day] ?? 0;
            final miles = usesMiles(trip);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Day ${day + 1}', style: text.titleMedium),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            dayLabel(trip.dayDate(day)),
                            style: text.bodyMedium
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                          DayWeatherChip(trip: trip, date: trip.dayDate(day)),
                          if (dayCost > 0)
                            Text(
                              moneyLabel(dayCost),
                              style: text.labelLarge?.copyWith(color: scheme.primary),
                            ),
                          if (clashes > 0)
                            Chip(
                              avatar: Icon(Icons.warning_amber_rounded,
                                  size: 16, color: scheme.onErrorContainer),
                              label: Text(clashes == 1 ? '1 clash' : '$clashes clashes'),
                              labelStyle:
                                  TextStyle(color: scheme.onErrorContainer),
                              backgroundColor: scheme.errorContainer,
                              side: BorderSide.none,
                              visualDensity: VisualDensity.compact,
                            ),
                          if (!done && activities.length > 1)
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      onPressed: widget.onAdd,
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
                      style: text.bodyMedium
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  )
                else
                  for (final a in analysis?.ordered ?? activities) ...[
                    if (analysis?.gapBefore(a) case final gap?)
                      _GapRow(gap: gap, miles: miles, onFix: _applyFix),
                    _ActivityRow(
                      activity: a,
                      travelers: trip.travelers,
                      onEdit: () => rescheduleActivity(
                        context,
                        trip: trip,
                        day: day,
                        activity: a,
                      ),
                      onRemove: () =>
                          tripStore.removeActivity(trip, day, a.id),
                    ),
                  ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({
    required this.activity,
    required this.travelers,
    required this.onEdit,
    required this.onRemove,
  });

  final Activity activity;
  final int travelers;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final a = activity;

    final cost = a.cost;
    final details = [
      if (a.hasTime)
        '${durationLabel(a.durationMinutes)}, until ${clockLabel(a.endMinutes!)}',
      if (cost != null)
        cost == 0
            ? 'Free'
            : '${moneyLabel(cost)}'
                '${a.costPerPerson && travelers > 1 ? '/person' : ''}'
                '${a.costEstimated ? ' (est.)' : ''}',
      if (a.address != null) a.address!,
    ].join(' · ');

    return InkWell(
      onTap: onEdit,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 76,
              child: Text(
                a.hasTime ? clockLabel(a.startMinutes!) : 'Anytime',
                style: text.labelLarge?.copyWith(
                  color: a.hasTime ? scheme.primary : scheme.onSurfaceVariant,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (a.fixedTime)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Tooltip(
                            message: 'Event with a fixed start time',
                            child: Icon(Icons.confirmation_number_outlined,
                                size: 16, color: scheme.primary),
                          ),
                        ),
                      Expanded(child: Text(a.title, style: text.bodyLarge)),
                    ],
                  ),
                  if (details.isNotEmpty)
                    Text(
                      details,
                      style: text.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.schedule, size: 18),
              tooltip: a.hasTime ? 'Change time or cost' : 'Set time and cost',
              onPressed: onEdit,
            ),
            IconButton(
              icon: const Icon(Icons.close, size: 18),
              tooltip: 'Remove activity',
              onPressed: onRemove,
            ),
          ],
        ),
      ),
    );
  }
}

/// The drive between two activities, and a warning if you'd be late.
class _GapRow extends StatelessWidget {
  const _GapRow({required this.gap, required this.miles, required this.onFix});

  final PlanGap gap;
  final bool miles;
  final ValueChanged<PlanFix> onFix;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final leg = gap.leg;

    // Nothing to show between two typed activities that fit fine.
    if (leg == null && !gap.isConflict) return const SizedBox.shrink();

    final travel = leg == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(left: 76, top: 2, bottom: 2),
            child: Row(
              children: [
                Icon(Icons.directions_car_outlined,
                    size: 16, color: scheme.onSurfaceVariant),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    legLabel(leg, miles: miles),
                    style: text.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          );

    if (!gap.isConflict) return travel!;

    final fix = gap.fix;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (travel != null) travel,
        Container(
          margin: const EdgeInsets.only(left: 76, top: 4, bottom: 4, right: 8),
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
          decoration: BoxDecoration(
            color: scheme.errorContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.warning_amber_rounded,
                      size: 18, color: scheme.onErrorContainer),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      gap.problem,
                      style: text.bodyMedium
                          ?.copyWith(color: scheme.onErrorContainer),
                    ),
                  ),
                ],
              ),
              Align(
                alignment: Alignment.centerRight,
                child: fix == null
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'Try another day, or remove one.',
                          style: text.bodySmall
                              ?.copyWith(color: scheme.onErrorContainer),
                        ),
                      )
                    : TextButton.icon(
                        onPressed: () => onFix(fix),
                        icon: const Icon(Icons.auto_fix_high, size: 18),
                        label: Text(
                          fix.kind == FixKind.moveLater
                              ? 'Move ${fix.activity.title} to ${clockLabel(fix.newStart!)}'
                              : fix.label,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
