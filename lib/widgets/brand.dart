import 'package:flutter/material.dart';

/// The jetayu Go logo: the word "jetayu" followed by a "Go" pill.
///
/// [size] is the height of the lettering. The app bar uses the default (22);
/// the sign-in screen uses a bigger one. [onDark] draws "jetayu" in white for
/// dark backgrounds; normally it follows the theme.
class JetayuLogo extends StatelessWidget {
  const JetayuLogo({super.key, this.size = 22, this.onDark = false});

  final double size;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wordColor = onDark ? Colors.white : scheme.onSurface;

    return Semantics(
      label: 'jetayu Go',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            'jetayu',
            style: TextStyle(
              fontSize: size,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
              height: 1.1,
              color: wordColor,
            ),
          ),
          SizedBox(width: size * 0.25),
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: size * 0.38,
              vertical: size * 0.08,
            ),
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: BorderRadius.circular(size * 0.45),
            ),
            child: Text(
              'Go',
              style: TextStyle(
                fontSize: size * 0.85,
                fontWeight: FontWeight.w800,
                fontStyle: FontStyle.italic,
                letterSpacing: 0.2,
                height: 1.15,
                color: scheme.onPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
