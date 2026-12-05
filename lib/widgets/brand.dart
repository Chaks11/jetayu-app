import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// jetayu go brand colors.
class JetayuBrand {
  /// Deep navy: the bottom of the icon tile and the "jetayu" lettering.
  static const Color navy = Color(0xFF1E3A8A);

  /// Sky blue: the top of the icon tile and "go".
  static const Color sky = Color(0xFF0EA5E9);

  /// The falcon's beak.
  static const Color beak = Color(0xFFFFB020);
}

/// The jetayu go logo: the origami falcon icon, "jetayu", and an italic "go".
///
/// [size] is the height of the lettering; the icon scales with it.
/// Set [showIcon] to false where only the words fit.
class JetayuLogo extends StatelessWidget {
  const JetayuLogo({super.key, this.size = 24, this.showIcon = true});

  final double size;
  final bool showIcon;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final word = GoogleFonts.poppins(
      fontSize: size,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.02 * size,
      height: 1.15,
      color: dark ? Colors.white : JetayuBrand.navy,
    );

    return Semantics(
      label: 'jetayu go',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (showIcon) ...[
            JetayuIcon(size: size * 1.45),
            SizedBox(width: size * 0.38),
          ],
          Text('jetayu', style: word),
          SizedBox(width: size * 0.18),
          Text(
            'go',
            style: word.copyWith(fontStyle: FontStyle.italic, color: JetayuBrand.sky),
          ),
          // Room for the italic overhang so the "o" isn't clipped.
          SizedBox(width: size * 0.06),
        ],
      ),
    );
  }
}

/// The app icon: a folded-paper falcon with a gold beak on a navy-to-sky tile.
class JetayuIcon extends StatelessWidget {
  const JetayuIcon({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: const CustomPaint(painter: _FalconPainter()),
    );
  }
}

class _FalconPainter extends CustomPainter {
  const _FalconPainter();

  // Facets of the origami falcon in a 100 x 100 box: (corners, color).
  // Back to front: far wing, body top, body underside, beak, near wing, fold.
  static const List<(List<Offset>, Color)> _facets = [
    ([Offset(18, 30), Offset(52, 60), Offset(40, 64)], Color(0xFF9FD3FF)),
    ([Offset(20, 74), Offset(58, 58), Offset(80, 52)], Color(0xFFFFFFFF)),
    ([Offset(20, 74), Offset(80, 52), Offset(60, 70)], Color(0xFFCFE9FF)),
    ([Offset(80, 52), Offset(91, 57), Offset(79, 58)], JetayuBrand.beak),
    ([Offset(44, 62), Offset(72, 12), Offset(64, 58)], Color(0xFFFFFFFF)),
    ([Offset(44, 62), Offset(64, 58), Offset(56, 52)], Color(0xFFE6F4FF)),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.shortestSide / 100;
    canvas.save();
    canvas.scale(k);

    const box = Rect.fromLTWH(0, 0, 100, 100);
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(22.7)),
      Paint()
        ..isAntiAlias = true
        ..shader = const LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [JetayuBrand.navy, JetayuBrand.sky],
        ).createShader(box),
    );

    for (final (corners, color) in _facets) {
      final path = Path()..addPolygon(corners, true);
      canvas.drawPath(
        path,
        Paint()
          ..isAntiAlias = true
          ..color = color,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FalconPainter old) => false;
}
