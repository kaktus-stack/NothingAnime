import 'package:material_ui/material_ui.dart';

/// Nothing OS inspired color tokens.
abstract final class NothingColors {
  static const Color bg = Color(0xFF000000);
  static const Color surface = Color(0xFF0B0B0D);
  static const Color card = Color(0xFF141417);
  static const Color border = Color(0xFF28282D);
  static const Color textPrimary = Color(0xFFF5F5F7);
  static const Color textMuted = Color(0xFF8E8E93);
  static const Color red = Color(0xFFD71921);
  static const Color redSoft = Color(0x33D71921);
}

abstract final class NothingTheme {
  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: NothingColors.red,
      secondary: NothingColors.textPrimary,
      surface: NothingColors.surface,
      onPrimary: Colors.white,
      onSecondary: Colors.black,
      onSurface: NothingColors.textPrimary,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: NothingColors.bg,
      canvasColor: NothingColors.bg,
      fontFamily: 'monospace',
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          fontFamily: 'monospace',
          fontSize: 16,
          fontWeight: FontWeight.w700,
          letterSpacing: 2.0,
          color: NothingColors.textPrimary,
        ),
      ),
      dividerColor: NothingColors.border,
      sliderTheme: SliderThemeData(
        activeTrackColor: NothingColors.red,
        inactiveTrackColor: NothingColors.border,
        thumbColor: NothingColors.textPrimary,
        overlayColor: NothingColors.redSoft,
        trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      ),
    );
  }
}

/// Subtle Nothing-style dotted matrix background.
class DotGridBackground extends StatelessWidget {
  final Widget child;
  final double spacing;

  const DotGridBackground({
    super.key,
    required this.child,
    this.spacing = 22,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _DotGridPainter(spacing: spacing),
      child: child,
    );
  }
}

class _DotGridPainter extends CustomPainter {
  final double spacing;

  const _DotGridPainter({required this.spacing});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF1F1F24)
      ..style = PaintingStyle.fill;

    for (double y = spacing / 2; y < size.height; y += spacing) {
      for (double x = spacing / 2; x < size.width; x += spacing) {
        canvas.drawCircle(Offset(x, y), 1.0, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotGridPainter oldDelegate) =>
      oldDelegate.spacing != spacing;
}

/// Crisp Nothing-style pill chip with optional red active state.
class NothingPill extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool active;
  final bool accentRed;
  final VoidCallback? onTap;

  const NothingPill({
    super.key,
    required this.label,
    this.icon,
    this.active = false,
    this.accentRed = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Color bgColor;
    final Color borderColor;
    final Color fgColor;

    if (active) {
      bgColor = accentRed ? NothingColors.red : NothingColors.textPrimary;
      borderColor = bgColor;
      fgColor = accentRed ? Colors.white : Colors.black;
    } else {
      bgColor = NothingColors.card;
      borderColor = NothingColors.border;
      fgColor = NothingColors.textPrimary;
    }

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: fgColor),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                  color: fgColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dotted matrix indicator LED used in headers and status bars.
class NothingStatusLed extends StatelessWidget {
  final bool active;
  final Color? color;

  const NothingStatusLed({super.key, this.active = true, this.color});

  @override
  Widget build(BuildContext context) {
    final c = color ?? (active ? NothingColors.red : NothingColors.textMuted);
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        color: c,
        shape: BoxShape.circle,
        boxShadow: active
            ? [BoxShadow(color: c.withValues(alpha: 0.6), blurRadius: 6)]
            : null,
      ),
    );
  }
}
