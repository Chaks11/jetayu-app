import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../data/cities.dart';

/// One row in the dropdown: either a known city or the user's own text.
class DestinationSuggestion {
  const DestinationSuggestion.city(City this.city) : custom = null;
  const DestinationSuggestion.custom(String this.custom) : city = null;

  final City? city;
  final String? custom;

  bool get isCustom => city == null;
  String get label => city?.label ?? custom!;
}

/// Destination search box with a dropdown of known cities.
/// Anything not in the list can still be added as typed.
class DestinationField extends StatefulWidget {
  const DestinationField({super.key, required this.onSubmitted});

  /// Called with the chosen label, e.g. "Boston, MA" or "Savannah Beach".
  final ValueChanged<String> onSubmitted;

  @override
  State<DestinationField> createState() => _DestinationFieldState();
}

class _DestinationFieldState extends State<DestinationField> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();

  List<DestinationSuggestion> _suggestionsFor(String text) {
    final typed = text.trim();
    if (typed.isEmpty) return const [];

    final matches = [
      for (final city in searchCities(typed))
        DestinationSuggestion.city(city),
    ];
    if (isKnownCity(typed)) return matches;

    // Offer the typed text too. First if nothing matched, otherwise last,
    // so Enter picks the best city match when there is one.
    final custom = DestinationSuggestion.custom(typed);
    return matches.isEmpty ? [custom] : [...matches, custom];
  }

  void _select(DestinationSuggestion suggestion) {
    widget.onSubmitted(suggestion.label);
    _controller.clear();
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;

        return RawAutocomplete<DestinationSuggestion>(
          textEditingController: _controller,
          focusNode: _focusNode,
          displayStringForOption: (s) => s.label,
          optionsBuilder: (value) => _suggestionsFor(value.text),
          onSelected: _select,
          fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
            return TextField(
              controller: controller,
              focusNode: focusNode,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => onFieldSubmitted(),
              decoration: InputDecoration(
                hintText: 'Search a city or type your own',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_forward),
                  tooltip: 'Add trip',
                  onPressed: onFieldSubmitted,
                ),
                filled: true,
                fillColor: scheme.surfaceContainerHigh,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(28),
                  borderSide: BorderSide.none,
                ),
              ),
            );
          },
          optionsViewBuilder: (context, onSelected, options) {
            return Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Material(
                  elevation: 3,
                  color: scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: SizedBox(
                    width: width,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 340),
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        shrinkWrap: true,
                        itemCount: options.length,
                        itemBuilder: (context, i) {
                          final suggestion = options.elementAt(i);
                          return _SuggestionTile(
                            suggestion: suggestion,
                            highlighted:
                                AutocompleteHighlightedOption.of(context) == i,
                            onTap: () => onSelected(suggestion),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _SuggestionTile extends StatelessWidget {
  const _SuggestionTile({
    required this.suggestion,
    required this.highlighted,
    required this.onTap,
  });

  final DestinationSuggestion suggestion;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    // Keep the keyboard-highlighted row visible when using arrow keys.
    if (highlighted) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          Scrollable.ensureVisible(context, alignment: 0.5);
        }
      });
    }

    final city = suggestion.city;
    return ListTile(
      onTap: onTap,
      tileColor: highlighted ? scheme.secondaryContainer : null,
      leading: Icon(
        suggestion.isCustom
            ? Icons.edit_location_alt_outlined
            : Icons.location_on_outlined,
        color: scheme.primary,
      ),
      title: Text(
        suggestion.isCustom ? 'Use "${suggestion.custom}"' : city!.name,
      ),
      subtitle: Text(
        suggestion.isCustom ? 'Add as your own destination' : city!.subtitle,
      ),
    );
  }
}
