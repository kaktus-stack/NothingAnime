import 'package:material_ui/material_ui.dart';

/// Dark cinema + subtle Nothing accent color tokens.
abstract final class NothingColors {
  static const Color bg = Color(0xFF07070A);
  static const Color surface = Color(0xFF101015);
  static const Color card = Color(0xFF16161D);
  static const Color cardHover = Color(0xFF1E1E27);
  static const Color border = Color(0xFF262630);
  static const Color textPrimary = Color(0xFFF4F4F6);
  static const Color textMuted = Color(0xFF9494A3);
  static const Color red = Color(0xFFE11D2E);
  static const Color redSoft = Color(0x28E11D2E);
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
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: NothingColors.textPrimary,
        ),
      ),
      dividerColor: NothingColors.border,
      sliderTheme: const SliderThemeData(
        activeTrackColor: NothingColors.red,
        inactiveTrackColor: NothingColors.border,
        thumbColor: NothingColors.textPrimary,
        overlayColor: NothingColors.redSoft,
        trackHeight: 3,
        thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
      ),
    );
  }
}

/// Clean filter / action pill chip.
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
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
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
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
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

/// Minimal indicator dot used for live status and selections.
class NothingStatusLed extends StatelessWidget {
  final bool active;
  final Color? color;

  const NothingStatusLed({super.key, this.active = true, this.color});

  @override
  Widget build(BuildContext context) {
    final c = color ?? (active ? NothingColors.red : NothingColors.textMuted);
    return Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(
        color: c,
        shape: BoxShape.circle,
        boxShadow: active
            ? [BoxShadow(color: c.withValues(alpha: 0.55), blurRadius: 6)]
            : null,
      ),
    );
  }
}
