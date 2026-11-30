import 'package:flutter/material.dart';

import '../models/trip.dart';
import '../state/trip_store.dart';
import '../utils/format.dart';
import 'common.dart';

/// Shows which trip a tab is about, with a button to switch trips.
class TripSelector extends StatelessWidget {
  const TripSelector({super.key, required this.trip});
  final Trip trip;

  void _showPicker(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final scheme = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text(
                  'Choose a trip',
                  style: Theme.of(sheetContext).textTheme.titleMedium,
                ),
              ),
              for (final t in tripStore.trips)
                ListTile(
                  leading: Icon(
                    t.id == trip.id
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    color: scheme.primary,
                  ),
                  title: Text(t.destination),
                  subtitle: Text(tripSummary(t)),
                  onTap: () {
                    tripStore.select(t.id);
                    Navigator.of(sheetContext).pop();
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final canSwitch = tripStore.trips.length > 1;

    return Card(
      margin: EdgeInsets.zero,
      color: scheme.secondaryContainer,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: canSwitch ? () => _showPicker(context) : null,
        leading:
            Icon(Icons.luggage_outlined, color: scheme.onSecondaryContainer),
        title: Text(
          trip.destination,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          trip.hasDates
              ? dateRangeLabel(trip.startDate!, trip.endDate!)
              : 'Dates not set',
        ),
        trailing: canSwitch
            ? TextButton.icon(
                onPressed: () => _showPicker(context),
                icon: const Icon(Icons.swap_horiz),
                label: const Text('Change'),
              )
            : null,
      ),
    );
  }
}

/// Shown on Explore, Deals and Essentials when there are no trips yet.
class NoTripState extends StatelessWidget {
  const NoTripState({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.luggage_outlined,
      message: message,
      actionLabel: 'Go to Plan',
      onAction: () => DefaultTabController.of(context).animateTo(0),
    );
  }
}
