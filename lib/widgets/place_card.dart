import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/activity.dart';
import '../models/budget.dart';
import '../models/place.dart';
import '../models/trip.dart';
import '../services/places_api.dart';
import '../state/trip_store.dart';
import '../utils/format.dart';
import 'activity_pick.dart';
import 'schedule_activity.dart';

void _say(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Future<void> _open(BuildContext context, String url, String failure) async {
  final uri = Uri.tryParse(url);
  final opened =
      uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!opened && context.mounted) _say(context, failure);
}

/// 92293 -> "92,293"
String _withCommas(int n) => n
    .toString()
    .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// A place from Google, with its photo, rating, hours and actions.
class PlaceCard extends StatelessWidget {
  const PlaceCard({
    super.key,
    required this.place,
    required this.trip,
    required this.category,
    this.autoLoadPhoto = true,
  });

  final Place place;
  final Trip trip;
  final PlaceCategory category;

  /// Photos are billed one by one, so only the first few cards in a list
  /// load theirs automatically. The rest load when tapped.
  final bool autoLoadPhoto;

  /// This place as a new activity (no time yet; the time dialog asks).
  Activity _draft() => Activity(
        id: tripStore.newActivityId(),
        title: place.name,
        kind: ActivityKind.place,
        address: place.address,
        latitude: place.latitude,
        longitude: place.longitude,
        category: category.label,
        placeType: place.type,
        durationMinutes: suggestedDurationFor(
          name: place.name,
          placeType: place.type,
          category: category.label,
        ),
        cost: estimatePlaceCost(category.label, place.priceLevel),
        costEstimated: true,
      );

  Future<void> _addToPlan(BuildContext context) async {
    if (!trip.hasDates) {
      _say(context, 'Set dates for this trip first, then add activities to a day.');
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

    final added = await planActivity(context, trip: trip, day: day, draft: _draft());
    if (added && context.mounted) _say(context, 'Added to day ${day + 1}.');
  }

  void _showHours(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(place.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [for (final line in place.hours) Text(line)],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final muted = text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final pick = ActivityPick.maybeOf(context);

    final rating = place.rating == null
        ? null
        : '★ ${place.rating!.toStringAsFixed(1)}'
            '${place.ratingCount == null ? '' : ' (${_withCommas(place.ratingCount!)})'}';
    final details = [place.type, rating, place.priceLevel]
        .whereType<String>()
        .join('  ·  ');

    final credit = place.photo?.credits
        .where((c) => c.name != null && c.name!.isNotEmpty)
        .firstOrNull;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PlacePhotoView(
              photo: place.photo,
              fallbackIcon: category.icon,
              autoLoad: autoLoadPhoto,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    place.name,
                    style: text.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (details.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      details,
                      style: text.bodyMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (place.address != null) ...[
                    const SizedBox(height: 2),
                    Text(place.address!, style: muted),
                  ],
                  if (place.openNow != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      place.openNow! ? 'Open now' : 'Closed now',
                      style: text.labelMedium?.copyWith(
                        color: place.openNow! ? Colors.green.shade700 : scheme.error,
                      ),
                    ),
                  ],
                  if (credit != null) ...[
                    const SizedBox(height: 4),
                    InkWell(
                      onTap: credit.url == null
                          ? null
                          : () => _open(context, credit.url!, "Couldn't open the link."),
                      child: Text(
                        'Photo: ${credit.name}',
                        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                  Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(
                      spacing: 4,
                      alignment: WrapAlignment.end,
                      children: [
                        if (place.hours.isNotEmpty)
                          TextButton.icon(
                            onPressed: () => _showHours(context),
                            icon: const Icon(Icons.schedule, size: 18),
                            label: const Text('Hours'),
                          ),
                        if (place.mapsUrl != null)
                          TextButton.icon(
                            onPressed: () => _open(
                              context,
                              place.mapsUrl!,
                              "Couldn't open the map.",
                            ),
                            icon: const Icon(Icons.map_outlined, size: 18),
                            label: const Text('Map'),
                          ),
                        if (place.website != null)
                          TextButton.icon(
                            onPressed: () => _open(
                              context,
                              place.website!,
                              "Couldn't open the website.",
                            ),
                            icon: const Icon(Icons.open_in_new, size: 18),
                            label: const Text('Website'),
                          ),
                        if (pick != null)
                          FilledButton.icon(
                            onPressed: () => pick.onPicked(_draft()),
                            icon: const Icon(Icons.check, size: 18),
                            label: const Text('Choose'),
                          )
                        else
                          TextButton.icon(
                            onPressed: () => _addToPlan(context),
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('Add to plan'),
                          ),
                      ],
                    ),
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

/// A place's photo thumbnail. Falls back to the category icon when there's
/// no photo, the daily photo limit is reached, or the photo can't load.
class PlacePhotoView extends StatefulWidget {
  const PlacePhotoView({
    super.key,
    required this.photo,
    required this.fallbackIcon,
    this.autoLoad = true,
    this.size = 88,
  });

  final PlacePhotoRef? photo;
  final IconData fallbackIcon;
  final bool autoLoad;
  final double size;

  @override
  State<PlacePhotoView> createState() => _PlacePhotoViewState();
}

class _PlacePhotoViewState extends State<PlacePhotoView> {
  Future<String?>? _url;

  @override
  void initState() {
    super.initState();
    if (widget.autoLoad) _start();
  }

  @override
  void didUpdateWidget(PlacePhotoView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photo?.name != widget.photo?.name) {
      _url = null;
      if (widget.autoLoad) _start();
    }
  }

  void _start() {
    final photo = widget.photo;
    if (photo == null || photo.name.isEmpty) return;
    _url = placesApi.photoUrl(photo);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    Widget box(Widget child) => ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(width: widget.size, height: widget.size, child: child),
        );

    final fallback = Container(
      color: scheme.primaryContainer,
      child: Icon(widget.fallbackIcon, color: scheme.onPrimaryContainer),
    );

    final hasPhoto = widget.photo != null && widget.photo!.name.isNotEmpty;

    // Not loaded yet: offer to load it, so each billed photo is one the user wants.
    if (_url == null) {
      if (!hasPhoto) return box(fallback);
      return Tooltip(
        message: 'Load photo',
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(_start),
          child: box(
            Stack(
              fit: StackFit.expand,
              children: [
                fallback,
                Align(
                  alignment: Alignment.bottomRight,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.add_photo_alternate_outlined,
                      size: 18,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return box(
      FutureBuilder<String?>(
        future: _url,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return Container(
              color: scheme.surfaceContainerHighest,
              child: const Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          }
          final url = snapshot.data;
          if (url == null) return fallback;
          return Image.network(
            url,
            webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => fallback,
          );
        },
      ),
    );
  }
}
