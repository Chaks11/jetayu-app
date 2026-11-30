import 'package:flutter/material.dart';

import '../data/destination_info.dart';
import '../data/sample_data.dart';
import '../state/trip_store.dart';
import '../widgets/common.dart';
import '../widgets/sample_note.dart';
import '../widgets/trip_selector.dart';

class EssentialsScreen extends StatelessWidget {
  const EssentialsScreen({super.key});

  void _comingSoon(BuildContext context, String what) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$what is coming soon.')));
  }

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
                'Essentials',
                subtitle: 'Medical and emergency help wherever you travel.',
              ),
              NoTripState(
                message:
                    'Add a trip in Plan to see hospitals, pharmacies and emergency numbers there.',
              ),
            ],
          );
        }

        final city = cityNameOf(trip);
        final places = carePlacesFor(trip);
        final care = places.where((p) => p.type != CareType.pharmacy);
        final pharmacies = places.where((p) => p.type == CareType.pharmacy);

        return PageBody(
          children: [
            PageHeading(
              'Essentials',
              subtitle: 'Medical and emergency help in $city.',
            ),
            TripSelector(trip: trip),
            const SizedBox(height: 16),
            _EmergencyCard(
              city: city,
              info: emergencyInfoFor(trip.destination),
            ),
            const SizedBox(height: 12),
            _InsuranceCard(
              onAdd: () => _comingSoon(context, 'Insurance setup'),
            ),
            const SampleDataNote(),
            const SectionTitle('Hospitals and urgent care'),
            for (final p in care)
              _CareCard(
                place: p,
                onTap: () => _comingSoon(context, 'Directions'),
              ),
            const SectionTitle('Pharmacies'),
            for (final p in pharmacies)
              _CareCard(
                place: p,
                onTap: () => _comingSoon(context, 'Directions'),
              ),
          ],
        );
      },
    );
  }
}

class _EmergencyCard extends StatelessWidget {
  const _EmergencyCard({required this.city, required this.info});

  final String city;
  final (String, String)? info;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final onColor = scheme.onErrorContainer;

    return Card(
      margin: EdgeInsets.zero,
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.phone_in_talk, color: onColor),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    info != null ? 'Emergency: ${info!.$1}' : 'Emergency number',
                    style: text.titleMedium?.copyWith(
                      color: onColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    info != null
                        ? 'Police, ambulance and fire in ${info!.$2}.'
                        : 'Check the local emergency number for $city before you travel.',
                    style: text.bodyMedium?.copyWith(color: onColor),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InsuranceCard extends StatelessWidget {
  const _InsuranceCard({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.shield_outlined, color: scheme.onPrimaryContainer),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Your insurance',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  const Text('Add your plan to see in-network care.'),
                ],
              ),
            ),
            const SizedBox(width: 12),
            FilledButton(onPressed: onAdd, child: const Text('Add plan')),
          ],
        ),
      ),
    );
  }
}

class _CareCard extends StatelessWidget {
  const _CareCard({required this.place, required this.onTap});

  final CarePlace place;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: onTap,
        isThreeLine: true,
        leading: Icon(place.type.icon, color: scheme.primary),
        title: Text(place.name),
        subtitle: Text(
          '${place.type.label}, ${place.distanceMiles.toStringAsFixed(1)} mi away\n${place.hours}',
        ),
        trailing: Icon(Icons.directions_outlined, color: scheme.primary),
      ),
    );
  }
}
