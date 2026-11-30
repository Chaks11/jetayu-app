import 'package:flutter/material.dart';

import '../data/destination_info.dart';
import '../models/activity.dart';
import '../models/budget.dart';
import '../models/trip.dart';
import '../services/ideas_api.dart';
import '../services/day_planner.dart';
import '../services/travel_api.dart';
import '../state/trip_store.dart';
import '../utils/format.dart';

/// Miles for the US and UK (and destinations we don't recognize),
/// kilometers everywhere else.
bool usesMiles(Trip trip) {
  final country = destinationPartsFor(trip.destination).countryCode;
  return country == null || country == 'US' || country == 'GB';
}

/// "32 min drive with traffic (+8 min) · 12 mi"
String legLabel(TravelLeg leg, {required bool miles}) {
  final time = durationLabel(leg.minutes);
  final head = switch (leg.source) {
    TravelSource.traffic => leg.trafficDelay > 0
        ? '$time drive with traffic (+${durationLabel(leg.trafficDelay)})'
        : '$time drive with traffic',
    TravelSource.route => '$time drive',
    TravelSource.estimate => 'About $time drive (estimate)',
  };
  final distance = leg.distanceMeters;
  return distance == null
      ? head
      : '$head · ${distanceLabel(distance, miles: miles)}';
}

/// The time and length chosen in the dialog.
class ScheduleChoice {
  const ScheduleChoice(this.start, this.duration, this.cost);
  final int start;
  final int duration;

  /// Null when the user left the cost empty.
  final double? cost;
}

/// Asks when, and for how long, then adds [draft] to [day] and offers to
/// fix any timing clash it causes. Returns true if it was added.
Future<bool> planActivity(
  BuildContext context, {
  required Trip trip,
  required int day,
  required Activity draft,
}) async {
  final choice = await showDialog<ScheduleChoice>(
    context: context,
    builder: (_) => ScheduleDialog(trip: trip, day: day, activity: draft),
  );
  if (choice == null) return false;

  final activity = draft.copyWith(
    startMinutes: choice.start,
    durationMinutes: choice.duration,
  );
  activity.cost = choice.cost;
  if (choice.cost != draft.cost) activity.costEstimated = false;

  final overBefore = -(budgetFor(trip).remaining ?? 0);
  tripStore.addActivity(trip, day, activity);
  if (context.mounted) await offerFixes(context, trip, day, activity.id);
  if (context.mounted) {
    await offerBudgetCheck(context, trip, day, activity.id, overBefore: overBefore);
  }
  return true;
}

/// Changes the time of an activity that's already planned.
Future<void> rescheduleActivity(
  BuildContext context, {
  required Trip trip,
  required int day,
  required Activity activity,
}) async {
  final choice = await showDialog<ScheduleChoice>(
    context: context,
    builder: (_) => ScheduleDialog(
      trip: trip,
      day: day,
      activity: activity,
      editing: true,
    ),
  );
  if (choice == null) return;
  final overBefore = -(budgetFor(trip).remaining ?? 0);
  tripStore.reschedule(
    trip,
    day,
    activity.id,
    startMinutes: choice.start,
    durationMinutes: choice.duration,
    cost: choice.cost,
    clearCost: choice.cost == null,
  );
  if (context.mounted) await offerFixes(context, trip, day, activity.id);
  if (context.mounted) {
    await offerBudgetCheck(context, trip, day, activity.id, overBefore: overBefore);
  }
}

/// After adding or changing [activityId]: if the trip is now over budget
/// (or further over than before), says by how much and what would help.
Future<void> offerBudgetCheck(
  BuildContext context,
  Trip trip,
  int day,
  String activityId, {
  required double overBefore,
}) async {
  final budget = budgetFor(trip);
  final remaining = budget.remaining;
  if (remaining == null || !budget.isOver) return;
  final over = -remaining;
  if (over <= overBefore + 0.5) return; // Not made worse by this change.

  final activity = tripStore.activityById(trip, day, activityId);
  if (activity == null) return;
  final thisCost = activityTotal(activity, trip.travelers);
  final others = biggestCosts(trip, excludeId: activityId);
  final stay = trip.stay;
  String money(double v) => moneyLabel(v);

  final remove = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final text = Theme.of(ctx).textTheme;
      final scheme = Theme.of(ctx).colorScheme;
      return AlertDialog(
        icon: Icon(Icons.account_balance_wallet_outlined, color: scheme.error),
        title: const Text('Over budget'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'With ${activity.title}'
                '${thisCost > 0 ? ' (${money(thisCost)})' : ''}, '
                'your trip comes to ${money(budget.total)}: '
                '${money(over)} over your ${money(budget.budget!)} budget.',
                style: text.bodyLarge,
              ),
              const SizedBox(height: 12),
              Text('Ways to get back on budget:', style: text.titleSmall),
              const SizedBox(height: 4),
              if (thisCost >= over)
                Text('• Skip ${activity.title} (saves ${money(thisCost)})'),
              for (final (d, a, total) in others)
                Text('• Skip ${a.title} on day ${d + 1} (saves ${money(total)})'),
              if (stay != null && !stay.isBooked && budget.stay > 0)
                const Text('• Pick a cheaper hotel in Stays'),
              if (stay == null && budget.stay == 0 && trip.nightCount > 0)
                Text(
                  "• Remember you haven't added a hotel yet",
                  style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
              const Text('• Or raise the budget on the trip page'),
              if (budget.estimated) ...[
                const SizedBox(height: 8),
                Text(
                  'Some costs are estimates; tap an activity to set its real price.',
                  style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('Remove ${activity.title}'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep it'),
          ),
        ],
      );
    },
  );
  if (remove == true) {
    tripStore.removeActivity(trip, day, activityId);
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Removed ${activity.title}.')));
    }
  }
}

/// Checks the day for clashes around [activityId]. For each one, explains
/// it and offers the fix. If a fix pushes the next activity late too, it
/// carries on down the day.
Future<void> offerFixes(
  BuildContext context,
  Trip trip,
  int day,
  String activityId,
) async {
  final miles = usesMiles(trip);
  var focusId = activityId;
  final seen = <String>{};

  // A handful of rounds is plenty for a day's plan, and guarantees we stop.
  for (var round = 0; round < 6; round++) {
    final analysis = await analyzeDay(trip.activitiesFor(day), trip.dayDate(day));
    final clashes = analysis
        .conflictsFor(focusId)
        .where((g) => seen.add('${g.from.id}>${g.to.id}:${g.from.endMinutes}:${g.to.startMinutes}'))
        .toList();
    if (clashes.isEmpty || !context.mounted) return;

    final gap = clashes.first;
    final fix = gap.fix;
    final apply = await showDialog<bool>(
      context: context,
      builder: (ctx) => _ClashDialog(
        gap: gap,
        fix: fix,
        dayNumber: day + 1,
        miles: miles,
      ),
    );
    if (apply != true || fix == null) return;

    tripStore.reschedule(
      trip,
      day,
      fix.activity.id,
      startMinutes: fix.newStart,
      durationMinutes: fix.newDuration,
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Updated ${fix.activity.title}.')));

    // Moving something later can make the one after it late; check that next.
    focusId = fix.activity.id;
  }
}

class _ClashDialog extends StatelessWidget {
  const _ClashDialog({
    required this.gap,
    required this.fix,
    required this.dayNumber,
    required this.miles,
  });

  final PlanGap gap;
  final PlanFix? fix;
  final int dayNumber;
  final bool miles;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final leg = gap.leg;

    return AlertDialog(
      icon: Icon(Icons.schedule, color: scheme.error),
      title: Text('Timing clash on day $dayNumber'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(gap.problem, style: text.bodyLarge),
          if (leg != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.directions_car_outlined,
                    size: 18, color: scheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    legLabel(leg, miles: miles),
                    style: text.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Text(
            switch (fix?.kind) {
              FixKind.moveLater =>
                'Suggestion: start ${gap.to.title} at ${clockLabel(fix!.newStart!)} instead.',
              FixKind.leaveEarlier =>
                '${gap.to.title} has a fixed start time. Suggestion: leave '
                    '${gap.from.title} by ${clockLabel(gap.from.startMinutes! + fix!.newDuration!)}.',
              null =>
                "There's no simple fix. Try another day or remove one of them.",
            },
            style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(fix == null ? 'OK' : 'Keep as is'),
        ),
        if (fix != null)
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(fix!.label),
          ),
      ],
    );
  }
}

/// Lets the user pick a start time and length, and shows, as they pick,
/// how long the drive from the previous activity takes and whether they'd
/// be late for the next one.
class ScheduleDialog extends StatefulWidget {
  const ScheduleDialog({
    super.key,
    required this.trip,
    required this.day,
    required this.activity,
    this.editing = false,
  });

  final Trip trip;
  final int day;
  final Activity activity;

  /// True when changing an activity that's already on the day.
  final bool editing;

  @override
  State<ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<ScheduleDialog> {
  static const _durations = [15, 30, 45, 60, 90, 120, 150, 180, 240, 300, 360];

  late int _start;
  late int _duration;
  late Future<DayAnalysis> _check;
  final _costController = TextEditingController();

  /// The cost typed in the dialog, or null when empty.
  double? get _cost {
    final text = _costController.text.replaceAll(RegExp(r'[^0-9.]'), '');
    return text.isEmpty ? null : double.tryParse(text);
  }

  /// The day's other activities (everything except this one).
  late final List<Activity> _others;

  @override
  void initState() {
    super.initState();
    final a = widget.activity;
    _others = [
      for (final o in widget.trip.activitiesFor(widget.day))
        if (o.id != a.id) o,
    ];
    _duration = a.durationMinutes;
    _start = a.startMinutes ?? _firstFreeSlot();
    if (!widget.editing && a.kind == ActivityKind.place) {
      _durationNote = a.placeType == null
          ? 'Typical visit length'
          : 'Typical for a ${a.placeType!.toLowerCase()}';
      WidgetsBinding.instance.addPostFrameCallback((_) => _suggestDuration());
    }
    final cost = a.cost;
    if (cost != null) {
      _costController.text =
          cost == cost.roundToDouble() ? cost.toStringAsFixed(0) : cost.toStringAsFixed(2);
    }
    _recheck();
  }

  @override
  void dispose() {
    _costController.dispose();
    super.dispose();
  }

  /// After the last timed activity of the day, or 9:00 AM on an empty day.
  int _firstFreeSlot() {
    final ends = [
      for (final o in _others)
        if (o.endMinutes != null) o.endMinutes!,
    ];
    if (ends.isEmpty) return 9 * 60;
    final last = ends.reduce((x, y) => x > y ? x : y);
    // Leave a little room for getting there; the check below refines it.
    return roundUpToQuarter(last + 15).clamp(0, 23 * 60 + 45);
  }

  Activity get _candidate => widget.activity.copyWith(
        startMinutes: _start,
        durationMinutes: _duration,
      );

  void _recheck() {
    _check = analyzeDay([..._others, _candidate], widget.trip.dayDate(widget.day));
  }

  void _setStart(int minutes) => setState(() {
        _start = minutes.clamp(0, 24 * 60 - 15);
        _recheck();
      });

  void _setDuration(int minutes) => setState(() {
        _duration = minutes;
        _durationTouched = true;
        _recheck();
      });

  /// The user picked a length themselves: don't override it.
  bool _durationTouched = false;

  /// Why this length was suggested, shown under the time fields.
  String? _durationNote;
  bool _askingDuration = false;

  /// New places: ask how long people usually spend there.
  Future<void> _suggestDuration() async {
    final a = widget.activity;
    if (widget.editing || a.kind != ActivityKind.place) return;
    setState(() => _askingDuration = true);
    final visit = await ideasApi.visitTime(
      a.title,
      placeType: a.placeType,
      near: a.address ?? widget.trip.destination,
    );
    if (!mounted) return;
    setState(() {
      _askingDuration = false;
      if (visit == null) return;
      final minutes = (((visit.minutes + 7) ~/ 15) * 15).clamp(15, 600);
      _durationNote = 'Most visitors spend ${visit.range ?? durationLabel(minutes)}'
          '${visit.note == null ? '' : ': ${visit.note}'}';
      if (!_durationTouched && minutes != _duration) {
        _duration = minutes;
        _recheck();
      }
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _start ~/ 60, minute: _start % 60),
      helpText: 'Start time',
    );
    if (picked != null) _setStart(picked.hour * 60 + picked.minute);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final a = widget.activity;
    final durations = {..._durations, _duration}.toList()..sort();

    return AlertDialog(
      title: Text(widget.editing ? 'Change time' : 'Add to day ${widget.day + 1}'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(a.title, style: text.titleMedium),
              if (a.address != null)
                Text(
                  a.address!,
                  style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
              Text(
                dayLabel(widget.trip.dayDate(widget.day)),
                style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: a.fixedTime
                        ? InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Starts (set by the venue)',
                              border: OutlineInputBorder(),
                            ),
                            child: Text(clockLabel(_start)),
                          )
                        : InkWell(
                            onTap: _pickTime,
                            borderRadius: BorderRadius.circular(4),
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Start time',
                                border: OutlineInputBorder(),
                                suffixIcon: Icon(Icons.schedule),
                              ),
                              child: Text(clockLabel(_start)),
                            ),
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: PopupMenuButton<int>(
                      initialValue: _duration,
                      tooltip: 'How long',
                      onSelected: _setDuration,
                      itemBuilder: (_) => [
                        for (final d in durations)
                          PopupMenuItem(value: d, child: Text(durationLabel(d))),
                      ],
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'How long',
                          border: OutlineInputBorder(),
                          suffixIcon: Icon(Icons.arrow_drop_down),
                        ),
                        child: Text(durationLabel(_duration)),
                      ),
                    ),
                  ),
                ],
              ),
              if (_askingDuration || _durationNote != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 12),
                  child: Text(
                    _askingDuration
                        ? 'Checking how long people usually spend here…'
                        : '${_durationNote!}. Change it if you like.',
                    style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              const SizedBox(height: 12),
              TextField(
                controller: _costController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: a.costPerPerson ? 'Cost per person' : 'Cost (total)',
                  prefixText: r'$ ',
                  border: const OutlineInputBorder(),
                  helperText: a.costEstimated && _cost == a.cost
                      ? 'Estimated by jetayu; change it if you know the price'
                      : (a.costPerPerson && widget.trip.travelers > 1 && _cost != null
                          ? '${moneyLabel(_cost! * widget.trip.travelers)} for '
                              '${widget.trip.travelers} travelers'
                          : null),
                ),
              ),
              const SizedBox(height: 8),
              _BudgetLine(
                trip: widget.trip,
                candidate: _candidate..cost = _cost,
                replacingId: a.id,
              ),
              const SizedBox(height: 16),
              FutureBuilder<DayAnalysis>(
                future: _check,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(width: 12),
                          Text('Checking travel times…'),
                        ],
                      ),
                    );
                  }
                  final analysis = snapshot.data;
                  if (analysis == null) return const SizedBox.shrink();
                  return _CheckPanel(
                    analysis: analysis,
                    activityId: a.id,
                    canMove: !a.fixedTime,
                    miles: usesMiles(widget.trip),
                    onUseTime: _setStart,
                  );
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(ScheduleChoice(_start, _duration, _cost)),
          child: Text(widget.editing ? 'Save' : 'Add'),
        ),
      ],
    );
  }
}

/// The live "how do I get there / will I be late" panel in the dialog.
class _CheckPanel extends StatelessWidget {
  const _CheckPanel({
    required this.analysis,
    required this.activityId,
    required this.canMove,
    required this.miles,
    required this.onUseTime,
  });

  final DayAnalysis analysis;
  final String activityId;
  final bool canMove;
  final bool miles;
  final ValueChanged<int> onUseTime;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    PlanGap? before;
    PlanGap? after;
    for (final g in analysis.gaps.values) {
      if (g.to.id == activityId) before = g;
      if (g.from.id == activityId) after = g;
    }

    if (before == null && after == null) {
      return Text(
        'Nothing else is planned around this time.',
        style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
      );
    }

    Widget line(IconData icon, String message, {bool bad = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 18, color: bad ? scheme.error : scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: text.bodyMedium?.copyWith(
                    color: bad ? scheme.error : null,
                  ),
                ),
              ),
            ],
          ),
        );

    final children = <Widget>[];

    if (before != null) {
      final leg = before.leg;
      children.add(line(
        leg == null ? Icons.schedule : Icons.directions_car_outlined,
        leg == null
            ? 'After ${before.from.title} (ends ${clockLabel(before.from.endMinutes!)}).'
            : 'From ${before.from.title} (ends ${clockLabel(before.from.endMinutes!)}): '
                '${legLabel(leg, miles: miles)}. '
                'Earliest arrival ${clockLabel(before.arrival)}.',
      ));
      if (before.isConflict) {
        final earliest = roundUpToQuarter(before.arrival);
        children.add(line(
          Icons.warning_amber_rounded,
          "You'd be ${durationLabel(before.lateBy)} late.",
          bad: true,
        ));
        if (canMove && earliest < 24 * 60) {
          children.add(Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              onPressed: () => onUseTime(earliest),
              icon: const Icon(Icons.update, size: 18),
              label: Text('Start at ${clockLabel(earliest)}'),
            ),
          ));
          children.add(const SizedBox(height: 8));
        }
      }
    }

    if (after != null) {
      final leg = after.leg;
      children.add(line(
        Icons.arrow_forward,
        leg == null
            ? 'Next: ${after.to.title} at ${clockLabel(after.to.startMinutes!)}.'
            : 'Next: ${after.to.title} at ${clockLabel(after.to.startMinutes!)}, '
                '${legLabel(leg, miles: miles)}.',
      ));
      if (after.isConflict) {
        children.add(line(
          Icons.warning_amber_rounded,
          "This would make you ${durationLabel(after.lateBy)} late for "
          '${after.to.title}. You can adjust it after adding.',
          bad: true,
        ));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}

/// "Trip total with this: $1,240 of $1,500 · $260 left" (red when over).
class _BudgetLine extends StatelessWidget {
  const _BudgetLine({
    required this.trip,
    required this.candidate,
    required this.replacingId,
  });

  final Trip trip;
  final Activity candidate;
  final String replacingId;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final budget = budgetFor(trip, adding: candidate, replacingId: replacingId);
    final remaining = budget.remaining;

    if (remaining == null) {
      return Text(
        'Set a trip budget on the trip page to see how this fits.',
        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
      );
    }
    final over = budget.isOver;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          over ? Icons.warning_amber_rounded : Icons.account_balance_wallet_outlined,
          size: 18,
          color: over ? scheme.error : scheme.primary,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Trip total with this: ${moneyLabel(budget.total)} of '
            '${moneyLabel(budget.budget!)}. '
            '${over ? '${moneyLabel(-remaining)} over budget.' : '${moneyLabel(remaining)} left.'}',
            style: text.bodyMedium?.copyWith(color: over ? scheme.error : null),
          ),
        ),
      ],
    );
  }
}

/// Asks which day of the trip, then the time (with travel and budget
/// checks), and adds [draft]. Used by cards outside the trip screen.
Future<void> addToPlanWithDayPicker(
  BuildContext context,
  Trip trip,
  Activity draft,
) async {
  void say(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  if (!trip.hasDates) {
    say('Set dates for this trip first, then add activities to a day.');
    return;
  }
  final day = await showDialog<int>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Add to which day?'),
      children: [
        for (var i = 0; i < trip.dayCount; i++)
          SimpleDialogOption(
            onPressed: () => Navigator.of(ctx).pop(i),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text('Day ${i + 1}: ${dayLabel(trip.dayDate(i))}'),
            ),
          ),
      ],
    ),
  );
  if (day == null || !context.mounted) return;
  final added = await planActivity(context, trip: trip, day: day, draft: draft);
  if (added && context.mounted) say('Added to day ${day + 1}.');
}
