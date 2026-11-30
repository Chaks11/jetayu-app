import 'package:flutter/material.dart';

import '../models/activity.dart';

/// Present above Explore when it was opened from a day's "Add activity".
/// Place and event cards then show "Choose" instead of "Add to plan",
/// and choosing hands the activity back to the trip.
class ActivityPick extends InheritedWidget {
  const ActivityPick({
    super.key,
    required this.day,
    required this.date,
    required this.onPicked,
    required super.child,
  });

  /// Day index being planned (0 = first day).
  final int day;

  /// Calendar date of that day.
  final DateTime date;

  final ValueChanged<Activity> onPicked;

  static ActivityPick? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ActivityPick>();

  @override
  bool updateShouldNotify(ActivityPick oldWidget) =>
      day != oldWidget.day || date != oldWidget.date;
}
