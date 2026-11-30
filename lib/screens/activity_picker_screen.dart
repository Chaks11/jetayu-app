import 'package:flutter/material.dart';

import '../models/activity.dart';
import '../models/trip.dart';
import '../state/trip_store.dart';
import '../utils/format.dart';
import '../widgets/activity_pick.dart';
import 'explore_screen.dart';

/// Explore, opened from a day's "Add activity". Choosing a place or event
/// closes this screen and returns the activity to the trip, which then
/// asks for a time.
class ActivityPickerScreen extends StatelessWidget {
  const ActivityPickerScreen({super.key, required this.trip, required this.day});

  final Trip trip;
  final int day;

  Future<void> _typeOwn(BuildContext context) async {
    final title = await showDialog<String>(
      context: context,
      builder: (_) => const _CustomActivityDialog(),
    );
    if (title == null || title.trim().isEmpty || !context.mounted) return;
    Navigator.of(context).pop(
      Activity(
        id: tripStore.newActivityId(),
        title: title.trim(),
        kind: ActivityKind.custom,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final date = trip.dayDate(day);
    return Scaffold(
      appBar: AppBar(
        title: Text('Day ${day + 1} · ${dayLabel(date)}'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextButton.icon(
              onPressed: () => _typeOwn(context),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Type your own'),
            ),
          ),
        ],
      ),
      body: ActivityPick(
        day: day,
        date: date,
        onPicked: (activity) => Navigator.of(context).pop(activity),
        child: const ExploreScreen(),
      ),
    );
  }
}

class _CustomActivityDialog extends StatefulWidget {
  const _CustomActivityDialog();

  @override
  State<_CustomActivityDialog> createState() => _CustomActivityDialogState();
}

class _CustomActivityDialogState extends State<_CustomActivityDialog> {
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
      title: const Text('Your own activity'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(hintText: 'e.g. Lunch with Priya'),
          ),
          const SizedBox(height: 12),
          Text(
            "Typed activities have no location, so travel time to and from "
            "them isn't checked. Pick from Explore for that.",
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Next')),
      ],
    );
  }
}
