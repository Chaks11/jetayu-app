import 'package:flutter/material.dart';

import '../models/trip.dart';
import '../models/trip_type.dart';
import '../services/ideas_api.dart';
import '../state/trip_store.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/destination_field.dart';
import 'road_trip_screen.dart';
import 'trip_detail_screen.dart';

const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July',
  'August', 'September', 'October', 'November', 'December',
];

class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key});

  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  TripRange _range = TripRange.drive4;
  int _month = DateTime.now().month;
  late final TextEditingController _home =
      TextEditingController(text: tripStore.homeCity ?? '');
  Future<TripIdeas>? _ideas;

  @override
  void dispose() {
    _home.dispose();
    super.dispose();
  }

  void _openTrip(Trip trip) {
    // The trip you open becomes the one Explore, Stays and Essentials show.
    tripStore.select(trip.id);
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => TripDetailScreen(tripId: trip.id)),
    );
  }

  void _getIdeas() {
    final home = _home.text.trim();
    if (_range.needsHome && home.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
          content: Text('Enter your home city to see places within driving distance.'),
        ));
      return;
    }
    tripStore.setHomeCity(home);
    FocusScope.of(context).unfocus();
    setState(() {
      _ideas = ideasApi.ideas(
        type: tripStore.plannedType,
        range: _range,
        month: _month,
        home: home.isEmpty ? null : home,
      );
    });
  }

  void _planIdea(TripIdea idea) {
    final trip = tripStore.add(idea.label, type: tripStore.plannedType);
    _openTrip(trip);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    // Rebuilds whenever trips are added, edited or removed anywhere in the app.
    return ListenableBuilder(
      listenable: tripStore,
      builder: (context, _) {
        final trips = tripStore.trips;
        final type = tripStore.plannedType;

        return PageBody(
          children: [
            const PageHeading(
              'Where to next?',
              subtitle: 'Tell us the kind of trip, and we will suggest places. '
                  'Or type a destination you already have in mind.',
            ),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Trip type',
                              border: OutlineInputBorder(),
                              contentPadding:
                                  EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<TripType>(
                                value: type,
                                isExpanded: true,
                                items: [
                                  for (final t in TripType.values)
                                    DropdownMenuItem(
                                      value: t,
                                      child: Row(
                                        children: [
                                          Icon(t.icon, size: 20, color: scheme.primary),
                                          const SizedBox(width: 10),
                                          Text(t.label),
                                        ],
                                      ),
                                    ),
                                ],
                                onChanged: (t) {
                                  if (t == null) return;
                                  tripStore.setPlannedType(t);
                                  if (_ideas != null) _getIdeas();
                                },
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Traveling in',
                              border: OutlineInputBorder(),
                              contentPadding:
                                  EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<int>(
                                value: _month,
                                isExpanded: true,
                                items: [
                                  for (var m = 1; m <= 12; m++)
                                    DropdownMenuItem(
                                      value: m,
                                      child: Text(_monthNames[m - 1]),
                                    ),
                                ],
                                onChanged: (m) {
                                  if (m == null) return;
                                  setState(() => _month = m);
                                  if (_ideas != null) _getIdeas();
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final r in TripRange.values)
                          Tooltip(
                            message: r.hint,
                            child: ChoiceChip(
                              label: Text(r.label),
                              selected: _range == r,
                              onSelected: (_) => setState(() => _range = r),
                            ),
                          ),
                      ],
                    ),
                    if (_range.needsHome) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: _home,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _getIdeas(),
                        decoration: const InputDecoration(
                          labelText: 'Starting from',
                          hintText: 'Your home city, e.g. Atlanta, GA',
                          prefixIcon: Icon(Icons.home_outlined),
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.icon(
                        onPressed: _getIdeas,
                        icon: const Icon(Icons.auto_awesome),
                        label: const Text('Get ideas'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_ideas != null)
              _IdeasList(
                future: _ideas!,
                type: type,
                month: _month,
                onPlan: _planIdea,
                onRetry: _getIdeas,
              ),
            const SectionTitle('Or go straight to a destination'),
            DestinationField(onSubmitted: (label) => tripStore.add(label, type: type)),
            const SectionTitle('Your trips'),
            if (trips.isEmpty)
              const EmptyState(
                icon: Icons.flight_takeoff,
                message: 'No trips yet. Get ideas above, or add a destination '
                    'to create your first one.',
              )
            else
              for (final trip in trips)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    onTap: () => _openTrip(trip),
                    leading: CircleAvatar(
                      backgroundColor: scheme.primaryContainer,
                      child: Icon(
                        trip.type == TripType.all ? Icons.flight : trip.type.icon,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                    title: Text(trip.destination),
                    subtitle: Text(
                      trip.type == TripType.all
                          ? tripSummary(trip)
                          : '${trip.type.label} · ${tripSummary(trip)}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                  ),
                ),
          ],
        );
      },
    );
  }
}

class _IdeasList extends StatelessWidget {
  const _IdeasList({
    required this.future,
    required this.type,
    required this.month,
    required this.onPlan,
    required this.onRetry,
  });

  final Future<TripIdeas> future;
  final TripType type;
  final int month;
  final ValueChanged<TripIdea> onPlan;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return FutureBuilder<TripIdeas>(
      future: future,
      builder: (context, snapshot) {
        final title = SectionTitle(
          type == TripType.all
              ? 'Ideas for ${_monthNames[month - 1]}'
              : '${type.label} ideas for ${_monthNames[month - 1]}',
        );
        if (snapshot.connectionState != ConnectionState.done) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title,
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Column(
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 12),
                      Text('Finding places that fit…'),
                    ],
                  ),
                ),
              ),
            ],
          );
        }
        if (snapshot.hasError) {
          final e = snapshot.error;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title,
              EmptyState(
                icon: Icons.cloud_off_outlined,
                message: e is IdeasApiException ? e.message : "Couldn't load ideas.",
                actionLabel: 'Try again',
                onAction: onRetry,
              ),
            ],
          );
        }
        final result = snapshot.data!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            title,
            if (result.fromLabel != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'From ${result.fromLabel}',
                  style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            if (result.ideas.isEmpty)
              const EmptyState(
                icon: Icons.search_off,
                message: 'No ideas in that range. Try "Road trip" or "Fly anywhere".',
              )
            else
              for (final idea in result.ideas)
                _IdeaCard(idea: idea, onPlan: onPlan, from: result.fromLabel ?? tripStore.homeCity),
            if (result.note != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  result.note!,
                  style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _IdeaCard extends StatelessWidget {
  const _IdeaCard({required this.idea, required this.onPlan, this.from});
  final TripIdea idea;
  final ValueChanged<TripIdea> onPlan;

  /// Where the user drives from, for "Route & stops" on drive ideas.
  final String? from;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final i = idea;
    final hours = i.driveHours;

    final distance = [
      if (hours != null)
        hours < 1 ? 'Under 1 h drive' : '~${hours.round()} h drive',
      if (i.distanceMiles != null && hours == null) '${i.distanceMiles} mi away',
    ].join(' · ');

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(i.name, style: text.titleMedium),
                      Text(
                        [if (i.name != i.label) i.label, if (distance.isNotEmpty) distance]
                            .join(' · '),
                        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: i.goodNow ? Colors.green.shade50 : Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    i.goodNow ? 'Good time to go' : 'Off season',
                    style: text.labelSmall?.copyWith(
                      color: i.goodNow ? Colors.green.shade800 : Colors.orange.shade900,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            if (i.why != null && i.why!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(i.why!, style: text.bodyMedium),
            ],
            if (i.highlights.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final h in i.highlights)
                    Chip(
                      label: Text(h),
                      visualDensity: VisualDensity.compact,
                      side: BorderSide.none,
                      backgroundColor: scheme.surfaceContainerHigh,
                    ),
                ],
              ),
            ],
            if (i.seasonNote != null) ...[
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.wb_sunny_outlined, size: 16, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      i.seasonNote!,
                      style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  if (hours != null)
                    OutlinedButton.icon(
                      onPressed: () => openRoadTrip(context, from: from, to: i.label),
                      icon: const Icon(Icons.directions_car_outlined, size: 18),
                      label: const Text('Route & stops'),
                    ),
                  FilledButton.tonalIcon(
                    onPressed: () => onPlan(i),
                    icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                    label: const Text('Plan this trip'),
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
