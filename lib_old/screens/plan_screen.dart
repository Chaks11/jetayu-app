import 'package:flutter/material.dart';

import '../models/trip.dart';
import '../state/trip_store.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/destination_field.dart';
import 'trip_detail_screen.dart';

class PlanScreen extends StatelessWidget {
  const PlanScreen({super.key});

  void _openTrip(BuildContext context, Trip trip) {
    // The trip you open becomes the one Explore, Deals and Essentials show.
    tripStore.select(trip.id);
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => TripDetailScreen(tripId: trip.id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    // Rebuilds whenever trips are added, edited or removed anywhere in the app.
    return ListenableBuilder(
      listenable: tripStore,
      builder: (context, _) {
        final trips = tripStore.trips;

        return PageBody(
          children: [
            const PageHeading(
              'Where to next?',
              subtitle: 'Pick a city from the list, or type any place.',
            ),
            DestinationField(onSubmitted: tripStore.add),
            const SectionTitle('Your trips'),
            if (trips.isEmpty)
              const EmptyState(
                icon: Icons.flight_takeoff,
                message:
                    'No trips yet. Add a destination above to create your first one.',
              )
            else
              for (final trip in trips)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    onTap: () => _openTrip(context, trip),
                    leading: CircleAvatar(
                      backgroundColor: scheme.primaryContainer,
                      child:
                          Icon(Icons.flight, color: scheme.onPrimaryContainer),
                    ),
                    title: Text(trip.destination),
                    subtitle: Text(tripSummary(trip)),
                    trailing: const Icon(Icons.chevron_right),
                  ),
                ),
          ],
        );
      },
    );
  }
}
