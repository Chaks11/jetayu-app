import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/destination_info.dart';
import '../models/activity.dart';
import '../models/trip.dart';
import '../services/shop_api.dart';
import '../state/trip_store.dart';
import '../utils/format.dart';
import 'activity_pick.dart';
import 'common.dart';
import 'schedule_activity.dart';

IconData _iconFor(String category) => switch (category) {
      'food' => Icons.bakery_dining_outlined,
      'drink' => Icons.local_bar_outlined,
      'craft' => Icons.handyman_outlined,
      'clothing' => Icons.checkroom_outlined,
      'art' => Icons.palette_outlined,
      _ => Icons.shopping_bag_outlined,
    };

/// "Shop local" in Explore: things worth buying that are special to the
/// destination, and shops nearby that sell them.
class ShopLocalSection extends StatefulWidget {
  const ShopLocalSection({super.key, required this.trip});
  final Trip trip;

  @override
  State<ShopLocalSection> createState() => _ShopLocalSectionState();
}

class _ShopLocalSectionState extends State<ShopLocalSection> {
  late Future<ShopList> _items;
  late String _destination;

  @override
  void initState() {
    super.initState();
    _destination = widget.trip.destination;
    _items = shopApi.itemsFor(_destination);
  }

  @override
  void didUpdateWidget(ShopLocalSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.trip.destination != _destination) {
      _destination = widget.trip.destination;
      _items = shopApi.itemsFor(_destination);
    }
  }

  void _retry() => setState(() {
        _items = shopApi.itemsFor(_destination, refresh: true);
      });

  @override
  Widget build(BuildContext context) {
    final city = destinationPartsFor(_destination).city;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    final items = FutureBuilder<ShopList>(
      future: _items,
      builder: (context, snapshot) {
        final header = SectionTitle('Unique to $city');
        if (snapshot.connectionState != ConnectionState.done) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              header,
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(
                  child: Column(
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 12),
                      Text('Finding local specialties…'),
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
              header,
              EmptyState(
                icon: Icons.storefront_outlined,
                message: e is ShopApiException
                    ? e.message
                    : "Couldn't load local specialties.",
                actionLabel: 'Try again',
                onAction: _retry,
              ),
            ],
          );
        }
        final list = snapshot.data!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header,
            Text(
              'Things worth bringing home from $city, and where to find them.',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            if (list.items.isEmpty)
              const EmptyState(
                icon: Icons.storefront_outlined,
                message: 'No local specialties found for this destination yet.',
              )
            else
              for (final item in list.items)
                _ShopItemCard(
                  key: ValueKey('${_destination}_${item.id}'),
                  item: item,
                  trip: widget.trip,
                ),
            if (list.note != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    Icon(
                      list.aiWritten ? Icons.auto_awesome_outlined : Icons.verified_outlined,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        list.note!,
                        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );

    // Malls load on their own, so they show even if the specialties don't.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        items,
        _MallsSection(trip: widget.trip, city: city),
      ],
    );
  }
}

class _ShopItemCard extends StatefulWidget {
  const _ShopItemCard({super.key, required this.item, required this.trip});
  final ShopItem item;
  final Trip trip;

  @override
  State<_ShopItemCard> createState() => _ShopItemCardState();
}

class _ShopItemCardState extends State<_ShopItemCard> {
  /// Loaded the first time "Where to buy" is tapped (one Google search).
  Future<List<ShopPlace>>? _shops;
  bool _open = false;

  void _toggle() => setState(() {
        _open = !_open;
        _shops ??= shopApi.shopsFor(widget.trip.destination, widget.item);
      });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final item = widget.item;

    final price = switch ((item.priceMin, item.priceMax)) {
      (final low?, final high?) when low != high =>
        'Typically ${moneyLabel(low)}–${moneyLabel(high)}',
      (final low?, _) => 'Around ${moneyLabel(low)}',
      (_, final high?) => 'Around ${moneyLabel(high)}',
      _ => null,
    };

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  backgroundColor: scheme.primaryContainer,
                  child: Icon(_iconFor(item.category), color: scheme.onPrimaryContainer),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(item.name, style: text.titleMedium),
                          if (item.ageRestricted)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(
                                color: scheme.errorContainer,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '21+',
                                style: text.labelSmall?.copyWith(
                                  color: scheme.onErrorContainer,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (item.why != null) ...[
                        const SizedBox(height: 2),
                        Text(item.why!, style: text.bodyMedium),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        [
                          if (item.whereToBuy != null) item.whereToBuy!,
                          if (price != null) price,
                        ].join(' · '),
                        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      if (item.tip != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          'Tip: ${item.tip}',
                          style: text.bodySmall?.copyWith(fontStyle: FontStyle.italic),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _toggle,
                icon: Icon(_open ? Icons.expand_less : Icons.storefront_outlined, size: 18),
                label: Text(_open ? 'Hide shops' : 'Where to buy'),
              ),
            ),
            if (_open)
              FutureBuilder<List<ShopPlace>>(
                future: _shops,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Padding(
                      padding: EdgeInsets.all(12),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (snapshot.hasError) {
                    final e = snapshot.error;
                    return Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        e is ShopApiException ? e.message : "Couldn't find shops.",
                        style: TextStyle(color: scheme.error),
                      ),
                    );
                  }
                  final shops = snapshot.data!;
                  if (shops.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(8),
                      child: Text('No shops found nearby for this item.'),
                    );
                  }
                  return Column(
                    children: [
                      for (final shop in shops)
                        _ShopRow(shop: shop, item: item, trip: widget.trip),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          'Google Maps',
                          style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _ShopRow extends StatelessWidget {
  const _ShopRow({required this.shop, required this.item, required this.trip});
  final ShopPlace shop;
  final ShopItem item;
  final Trip trip;

  /// A stop at this shop, priced at the item's typical cost (for the group).
  Activity _draft() => Activity(
        id: tripStore.newActivityId(),
        title: '${shop.name} (${item.name})',
        kind: ActivityKind.place,
        address: shop.address,
        latitude: shop.latitude,
        longitude: shop.longitude,
        category: 'Shopping',
        durationMinutes: 45,
        cost: item.typicalPrice,
        costPerPerson: false,
        costEstimated: item.typicalPrice != null,
      );

  Future<void> _openMap(BuildContext context) async {
    final uri = Uri.tryParse(shop.mapsUrl ?? '');
    final opened =
        uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text("Couldn't open the map.")));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final pick = ActivityPick.maybeOf(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(shop.name, style: text.titleSmall),
                Text(
                  [
                    if (shop.rating != null)
                      '★ ${shop.rating!.toStringAsFixed(1)}'
                          '${shop.ratingCount == null ? '' : ' (${shop.ratingCount})'}',
                    if (shop.address != null) shop.address!,
                  ].join(' · '),
                  style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (shop.mapsUrl != null)
            IconButton(
              tooltip: 'Open in Google Maps',
              icon: const Icon(Icons.map_outlined),
              onPressed: () => _openMap(context),
            ),
          if (pick != null)
            FilledButton(
              onPressed: () => pick.onPicked(_draft()),
              child: const Text('Choose'),
            )
          else
            IconButton(
              tooltip: 'Add to plan',
              icon: const Icon(Icons.add_circle_outline),
              onPressed: () => addToPlanWithDayPicker(context, trip, _draft()),
            ),
        ],
      ),
    );
  }
}

/// "Malls & outlets": the best-known shopping malls and outlet malls around
/// the destination, most popular first.
class _MallsSection extends StatefulWidget {
  const _MallsSection({required this.trip, required this.city});
  final Trip trip;
  final String city;

  @override
  State<_MallsSection> createState() => _MallsSectionState();
}

class _MallsSectionState extends State<_MallsSection> {
  late Future<List<ShopPlace>> _malls;
  late String _destination;

  @override
  void initState() {
    super.initState();
    _destination = widget.trip.destination;
    _malls = shopApi.mallsFor(_destination);
  }

  @override
  void didUpdateWidget(_MallsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.trip.destination != _destination) {
      _destination = widget.trip.destination;
      _malls = shopApi.mallsFor(_destination);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle('Malls & outlets near ${widget.city}'),
        FutureBuilder<List<ShopPlace>>(
          future: _malls,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError) {
              final e = snapshot.error;
              return EmptyState(
                icon: Icons.local_mall_outlined,
                message: e is ShopApiException ? e.message : "Couldn't load malls.",
                actionLabel: 'Try again',
                onAction: () => setState(() {
                  _malls = shopApi.mallsFor(_destination, refresh: true);
                }),
              );
            }
            final malls = snapshot.data!;
            if (malls.isEmpty) {
              return const EmptyState(
                icon: Icons.local_mall_outlined,
                message: 'No well-known malls found near this destination.',
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final m in malls) _MallCard(mall: m, trip: widget.trip),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'Google Maps',
                    style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// 21000 -> "21k", 1500 -> "1.5k", 950 -> "950"
String _compactCount(int n) {
  if (n >= 10000) return '${(n / 1000).round()}k';
  if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}k';
  return '$n';
}

class _MallCard extends StatelessWidget {
  const _MallCard({required this.mall, required this.trip});
  final ShopPlace mall;
  final Trip trip;

  /// A shopping stop. Spending at a mall varies too much to estimate, so
  /// the cost starts empty for the user to fill in.
  Activity _draft() => Activity(
        id: tripStore.newActivityId(),
        title: mall.name,
        kind: ActivityKind.place,
        address: mall.address,
        latitude: mall.latitude,
        longitude: mall.longitude,
        category: 'Shopping',
        durationMinutes: 150,
        costPerPerson: false,
      );

  Future<void> _openMap(BuildContext context) async {
    final uri = Uri.tryParse(mall.mapsUrl ?? '');
    final opened =
        uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text("Couldn't open the map.")));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final pick = ActivityPick.maybeOf(context);
    final m = mall;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor:
                  m.isOutlet ? scheme.tertiaryContainer : scheme.secondaryContainer,
              child: Icon(
                m.isOutlet ? Icons.sell_outlined : Icons.local_mall_outlined,
                color: m.isOutlet
                    ? scheme.onTertiaryContainer
                    : scheme.onSecondaryContainer,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(m.name, style: text.titleMedium),
                      if (m.isOutlet)
                        Container(
                          padding:
                              const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: scheme.tertiaryContainer,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'Outlets',
                            style: text.labelSmall?.copyWith(
                              color: scheme.onTertiaryContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  Text(
                    [
                      if (m.rating != null)
                        '★ ${m.rating!.toStringAsFixed(1)}'
                            '${m.ratingCount == null ? '' : ' (${_compactCount(m.ratingCount!)} reviews)'}',
                      if (m.address != null) m.address!,
                    ].join(' · '),
                    style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (m.mapsUrl != null)
              IconButton(
                tooltip: 'Open in Google Maps',
                icon: const Icon(Icons.map_outlined),
                onPressed: () => _openMap(context),
              ),
            if (pick != null)
              FilledButton(
                onPressed: () => pick.onPicked(_draft()),
                child: const Text('Choose'),
              )
            else
              IconButton(
                tooltip: 'Add to plan',
                icon: const Icon(Icons.add_circle_outline),
                onPressed: () => addToPlanWithDayPicker(context, trip, _draft()),
              ),
          ],
        ),
      ),
    );
  }
}
