import 'package:flutter/material.dart';

import '../data/sample_data.dart';
import '../state/trip_store.dart';
import '../widgets/common.dart';
import '../widgets/trip_selector.dart';

class DealsScreen extends StatelessWidget {
  const DealsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: tripStore,
      builder: (context, _) {
        final trip = tripStore.selectedTrip;
        if (trip == null) {
          return const PageBody(
            children: [
              PageHeading(
                'Deals',
                subtitle: 'Offers on stays, activities and dining for your trips.',
              ),
              NoTripState(message: 'Add a trip in Plan to see deals for it.'),
            ],
          );
        }

        final city = cityNameOf(trip);
        return PageBody(
          children: [
            PageHeading(
              'Deals',
              subtitle: 'Offers on stays, activities and dining in $city.',
            ),
            TripSelector(trip: trip),
            const SizedBox(height: 16),
            EmptyState(
              icon: Icons.local_offer_outlined,
              message:
                  'Deals for $city will appear here once deal sources are connected.',
            ),
          ],
        );
      },
    );
  }
}
