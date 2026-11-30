import '../models/activity.dart';
import '../utils/format.dart';
import 'travel_api.dart';

/// A way to resolve a clash between two activities.
enum FixKind {
  /// Start the later activity when you can actually get there.
  moveLater,

  /// The later one is an event with a fixed time, so leave the earlier
  /// one sooner instead.
  leaveEarlier,
}

class PlanFix {
  const PlanFix({
    required this.kind,
    required this.activity,
    this.newStart,
    this.newDuration,
  });

  final FixKind kind;

  /// The activity this fix changes.
  final Activity activity;
  final int? newStart;
  final int? newDuration;

  /// Button text, e.g. "Move to 3:00 PM".
  String get label => switch (kind) {
        FixKind.moveLater => 'Move to ${clockLabel(newStart!)}',
        FixKind.leaveEarlier =>
          'Leave by ${clockLabel(activity.startMinutes! + newDuration!)}',
      };
}

/// The trip from one timed activity to the next one on the same day.
class PlanGap {
  const PlanGap({required this.from, required this.to, this.leg});

  final Activity from;
  final Activity to;

  /// Null when either activity has no location (typed by hand).
  final TravelLeg? leg;

  int get travelMinutes => leg?.minutes ?? 0;

  /// When you'd get to [to] if you leave [from] as it ends.
  int get arrival => from.endMinutes! + travelMinutes;

  /// Minutes late for [to]. Zero or less means on time.
  int get lateBy => arrival - to.startMinutes!;

  bool get isConflict => lateBy > 0;

  /// The suggested fix, or null when nothing simple works (for example
  /// both are fixed-time events, or the move would run past midnight).
  PlanFix? get fix {
    if (!isConflict) return null;

    if (!to.fixedTime) {
      final newStart = roundUpToQuarter(arrival);
      if (newStart + to.durationMinutes > 24 * 60) return null;
      return PlanFix(kind: FixKind.moveLater, activity: to, newStart: newStart);
    }

    if (from.fixedTime) return null;
    final mustLeaveBy = to.startMinutes! - travelMinutes;
    // Round down to a quarter hour so the suggestion looks like a real plan.
    final newDuration = ((mustLeaveBy - from.startMinutes!) ~/ 15) * 15;
    if (newDuration < 15) return null;
    return PlanFix(
      kind: FixKind.leaveEarlier,
      activity: from,
      newDuration: newDuration,
    );
  }

  /// "You'd arrive at 3:00 PM, 1 h after it starts."
  String get problem {
    final arrive = clockLabel(arrival);
    if (leg == null) {
      return '${from.title} runs until ${clockLabel(from.endMinutes!)}, '
          '${durationLabel(lateBy)} into ${to.title}.';
    }
    return 'Leaving ${from.title} at ${clockLabel(from.endMinutes!)}, '
        "you'd reach ${to.title} around $arrive, "
        '${durationLabel(lateBy)} after it starts.';
  }
}

/// A day's activities in time order, with the travel between them.
class DayAnalysis {
  const DayAnalysis({required this.ordered, required this.gaps});

  final List<Activity> ordered;

  /// Keyed by the id of the activity you're traveling *to*.
  final Map<String, PlanGap> gaps;

  PlanGap? gapBefore(Activity a) => gaps[a.id];

  List<PlanGap> get conflicts =>
      [for (final g in gaps.values) if (g.isConflict) g];

  /// Conflicts that involve [activityId] on either side.
  List<PlanGap> conflictsFor(String activityId) => [
        for (final g in conflicts)
          if (g.from.id == activityId || g.to.id == activityId) g,
      ];
}

/// Times first (in order), then the ones without a time.
List<Activity> sortedByTime(Iterable<Activity> activities) {
  final timed = activities.where((a) => a.hasTime).toList()
    ..sort((a, b) => a.startMinutes!.compareTo(b.startMinutes!));
  return [...timed, ...activities.where((a) => !a.hasTime)];
}

/// Works out travel between consecutive timed activities on [date].
Future<DayAnalysis> analyzeDay(List<Activity> activities, DateTime date) async {
  final ordered = sortedByTime(activities);
  final timed = ordered.where((a) => a.hasTime).toList();

  final futures = <Future<PlanGap>>[];
  for (var i = 1; i < timed.length; i++) {
    futures.add(gapBetween(timed[i - 1], timed[i], date));
  }
  final gaps = await Future.wait(futures);
  return DayAnalysis(
    ordered: ordered,
    gaps: {for (final g in gaps) g.to.id: g},
  );
}

/// Travel from [from] (leaving when it ends) to [to].
Future<PlanGap> gapBetween(Activity from, Activity to, DateTime date) async {
  if (!from.hasLocation || !to.hasLocation || from.endMinutes == null) {
    return PlanGap(from: from, to: to);
  }
  final departAt = DateTime(date.year, date.month, date.day)
      .add(Duration(minutes: from.endMinutes!));
  final leg = await travelApi.drivingTime(
    fromLat: from.latitude!,
    fromLng: from.longitude!,
    toLat: to.latitude!,
    toLng: to.longitude!,
    departAt: departAt,
  );
  return PlanGap(from: from, to: to, leg: leg);
}

/// Changes something whenever the day's plan changes, so screens know
/// when to recompute travel times.
String daySignature(Iterable<Activity> activities) => [
      for (final a in activities)
        '${a.id}:${a.startMinutes ?? '-'}:${a.durationMinutes}',
    ].join(',');
