import 'package:flutter/material.dart';

import '../data/destination_info.dart';
import '../models/trip.dart';
import '../services/weather_api.dart';
import '../utils/format.dart';

/// Weather on the trip page: what to expect on each trip day (forecast
/// when close, typical weather otherwise), seasonal warnings, and the next
/// 15 days at the destination.
class WeatherCard extends StatefulWidget {
  const WeatherCard({super.key, required this.trip});
  final Trip trip;

  @override
  State<WeatherCard> createState() => _WeatherCardState();
}

class _WeatherCardState extends State<WeatherCard> {
  bool _showForecast = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final trip = widget.trip;
    final fahrenheit = usesFahrenheit(trip);
    final city = destinationPartsFor(trip.destination).city;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: FutureBuilder<TripWeather>(
          // weatherApi reuses the same answer for an hour.
          future: weatherApi.forTrip(trip),
          builder: (context, snapshot) {
            final header = Row(
              children: [
                Icon(Icons.wb_sunny_outlined, color: scheme.primary),
                const SizedBox(width: 12),
                Expanded(child: Text('Weather in $city', style: text.titleMedium)),
              ],
            );
            if (snapshot.connectionState != ConnectionState.done) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  header,
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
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
                  Padding(
                    padding: const EdgeInsets.only(top: 8, right: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            e is WeatherApiException ? e.message : "Couldn't load the weather.",
                            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                        TextButton(
                          onPressed: () => setState(() => weatherApi.forTrip(trip, refresh: true)),
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }

            final w = snapshot.data!;
            final allForecast = w.tripDays.every((d) => d.isForecast);
            final anyForecast = w.tripDays.any((d) => d.isForecast);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                header,
                for (final a in w.alerts) ...[
                  const SizedBox(height: 8),
                  Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.orange.shade50,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.warning_amber_rounded, color: Colors.orange.shade900),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                a.title,
                                style: text.titleSmall?.copyWith(color: Colors.orange.shade900),
                              ),
                              Text(
                                a.message,
                                style: text.bodySmall?.copyWith(color: Colors.orange.shade900),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (trip.hasDates && w.tripDays.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    allForecast
                        ? 'During your trip (forecast)'
                        : anyForecast
                            ? 'During your trip (forecast, then typical weather)'
                            : 'During your trip (typical weather)',
                    style: text.labelLarge,
                  ),
                  const SizedBox(height: 6),
                  _DayStrip(days: w.tripDays, fahrenheit: fahrenheit),
                  if (!allForecast)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, right: 8),
                      child: Text(
                        'Forecasts only reach about 16 days ahead. Days marked "Typical" '
                        'show the average for that date over the last '
                        '${w.typicalYears} years; the forecast replaces them as '
                        'your trip gets closer.',
                        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                ] else if (!trip.hasDates) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Set your trip dates to see the weather for them.',
                    style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
                const SizedBox(height: 4),
                TextButton.icon(
                  onPressed: () => setState(() => _showForecast = !_showForecast),
                  icon: Icon(_showForecast ? Icons.expand_less : Icons.expand_more),
                  label: Text(
                    _showForecast
                        ? 'Hide the 15-day forecast'
                        : 'Next 15 days in $city',
                  ),
                ),
                if (_showForecast)
                  _DayStrip(
                    days: w.forecast.skip(1).take(15).toList(),
                    fahrenheit: fahrenheit,
                  ),
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8, top: 4),
                    child: Text(
                      'Weather data by Open-Meteo.com',
                      style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A horizontal row of day tiles: date, icon, high/low, chance of rain.
class _DayStrip extends StatelessWidget {
  const _DayStrip({required this.days, required this.fahrenheit});
  final List<WeatherDay> days;
  final bool fahrenheit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return SizedBox(
      height: 150,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: days.length,
        separatorBuilder: (context, index) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final d = days[i];
          final (icon, label) = weatherLook(d.code);
          return Tooltip(
            message: d.isForecast
                ? label
                : '$label (typical for this date)',
            child: Container(
              width: 84,
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
              decoration: BoxDecoration(
                color: d.isForecast
                    ? scheme.primaryContainer.withAlpha(110)
                    : scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
                border: d.isForecast
                    ? null
                    : Border.all(color: scheme.outlineVariant),
              ),
              // Scales down instead of overflowing with large system text.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.topCenter,
                child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(shortDate(d.date), style: text.labelMedium),
                  Text(
                    _weekday(d.date),
                    style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 4),
                  Icon(icon, color: scheme.primary),
                  const SizedBox(height: 4),
                  Text(
                    '${tempLabel(d.highC, fahrenheit: fahrenheit)} / '
                    '${tempLabel(d.lowC, fahrenheit: fahrenheit)}',
                    style: text.labelLarge,
                  ),
                  Text(
                    d.rainChance == null ? '' : '💧 ${d.rainChance}%',
                    style: text.labelSmall,
                  ),
                  if (!d.isForecast)
                    Text(
                      'Typical',
                      style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

String _weekday(DateTime d) =>
    const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d.weekday - 1];

/// Small "☀ 72°/55°" label for a day card header.
class DayWeatherChip extends StatelessWidget {
  const DayWeatherChip({super.key, required this.trip, required this.date});
  final Trip trip;
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return FutureBuilder<TripWeather>(
      future: weatherApi.forTrip(trip),
      builder: (context, snapshot) {
        final day = snapshot.data?.forDate(date);
        if (day == null) return const SizedBox.shrink();
        final (icon, label) = weatherLook(day.code);
        final f = usesFahrenheit(trip);
        return Tooltip(
          message: day.isForecast ? 'Forecast: $label' : 'Typical for this date: $label',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: scheme.primary),
              const SizedBox(width: 4),
              Text(
                '${tempLabel(day.highC, fahrenheit: f)}/${tempLabel(day.lowC, fahrenheit: f)}'
                '${day.isForecast ? '' : '*'}',
                style: text.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        );
      },
    );
  }
}
