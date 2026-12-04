import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Dark cinema + Material 3 Expressive obsidian/crimson color tokens.
abstract final class NothingColors {
  static const Color bg = Color(0xFF07070A);
  static const Color surface = Color(0xFF101015);
  static const Color card = Color(0xFF16161E);
  static const Color cardHover = Color(0xFF20202C);
  static const Color border = Color(0xFF2A2A38);
  static const Color textPrimary = Color(0xFFF4F4F8);
  static const Color textMuted = Color(0xFF9696A8);
  static const Color red = Color(0xFFE11D2E);
  static const Color redBright = Color(0xFFFF4D5E);
  static const Color redSoft = Color(0x2AE11D2E);
  static const Color containerTonal = Color(0xFF281318);
  static const Color containerSurface = Color(0xFF1C1C26);
}

abstract final class NothingTheme {
  static ThemeData dark() {
    final seedScheme = ColorScheme.fromSeed(
      seedColor: NothingColors.red,
      brightness: Brightness.dark,
      dynamicSchemeVariant: DynamicSchemeVariant.expressive,
    ).copyWith(
      primary: NothingColors.red,
      onPrimary: Colors.white,
      primaryContainer: NothingColors.containerTonal,
      onPrimaryContainer: const Color(0xFFFFD9DC),
      secondary: NothingColors.textPrimary,
      onSecondary: Colors.black,
      secondaryContainer: NothingColors.containerSurface,
      onSecondaryContainer: NothingColors.textPrimary,
      surface: NothingColors.surface,
      surfaceContainerLowest: NothingColors.bg,
      surfaceContainerLow: const Color(0xFF121218),
      surfaceContainer: NothingColors.card,
      surfaceContainerHigh: NothingColors.cardHover,
      surfaceContainerHighest: const Color(0xFF282836),
      onSurface: NothingColors.textPrimary,
      onSurfaceVariant: NothingColors.textMuted,
      outline: NothingColors.border,
      outlineVariant: const Color(0xFF1F1F2B),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: seedScheme,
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
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
        },
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: NothingColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          side: BorderSide(color: NothingColors.border),
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        // ignore: deprecated_member_use
        year2023: false,
        color: NothingColors.red,
        linearTrackColor: NothingColors.border,
        circularTrackColor: NothingColors.border,
        stopIndicatorColor: NothingColors.textPrimary,
        trackGap: 6,
        linearMinHeight: 6,
        strokeWidth: 4,
      ),
      sliderTheme: const SliderThemeData(
        // ignore: deprecated_member_use
        year2023: false,
        activeTrackColor: NothingColors.red,
        inactiveTrackColor: Color(0xFF2D2D3C),
        secondaryActiveTrackColor: Color(0xFF47475E),
        thumbColor: NothingColors.textPrimary,
        overlayColor: NothingColors.redSoft,
        trackHeight: 7,
        trackGap: 6,
      ),
    );
  }
}

/// Animated expressive filter / action pill chip.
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

    return AnimatedScale(
      scale: active ? 1.0 : 0.985,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutBack,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(active ? 16 : 12),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(active ? 16 : 12),
              border: Border.all(color: borderColor, width: 1),
              boxShadow: active && accentRed
                  ? [
                      BoxShadow(
                        color: NothingColors.red.withValues(alpha: 0.28),
                        blurRadius: 12,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 15, color: fgColor),
                  const SizedBox(width: 6),
                ],
                AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 180),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: fgColor,
                  ),
                  child: Text(label),
                ),
              ],
            ),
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
    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      width: 7,
      height: 7,
      decoration: BoxDecoration(
        color: c,
        shape: BoxShape.circle,
        boxShadow: active
            ? [BoxShadow(color: c.withValues(alpha: 0.6), blurRadius: 8)]
            : null,
      ),
    );
  }
}

/// Material 3 Expressive scalloped/morphing spinner for loading states.
class ExpressiveMorphLoader extends StatefulWidget {
  final double size;
  final String? label;
  final Color color;

  const ExpressiveMorphLoader({
    super.key,
    this.size = 52,
    this.label,
    this.color = NothingColors.red,
  });

  @override
  State<ExpressiveMorphLoader> createState() => _ExpressiveMorphLoaderState();
}

class _ExpressiveMorphLoaderState extends State<ExpressiveMorphLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..repeat();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) {
            final t = _ctrl.value;
            final morph = 0.5 + 0.5 * math.sin(t * math.pi * 4);
            return SizedBox(
              width: widget.size,
              height: widget.size,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CustomPaint(
                    size: Size.square(widget.size),
                    painter: _ScallopedBlobPainter(
                      rotation: t * math.pi * 2,
                      morph: morph,
                      fillColor: widget.color.withValues(alpha: 0.16),
                      strokeColor: widget.color.withValues(alpha: 0.55),
                    ),
                  ),
                  SizedBox(
                    width: widget.size * 0.54,
                    height: widget.size * 0.54,
                    child: CircularProgressIndicator(
                      // ignore: deprecated_member_use
                      year2023: false,
                      strokeWidth: 3.6,
                      color: widget.color,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        if (widget.label != null) ...[
          const SizedBox(height: 12),
          Text(
            widget.label!,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: NothingColors.textMuted,
              letterSpacing: 0.3,
            ),
          ),
        ],
      ],
    );
  }
}

class _ScallopedBlobPainter extends CustomPainter {
  final double rotation;
  final double morph;
  final Color fillColor;
  final Color strokeColor;

  _ScallopedBlobPainter({
    required this.rotation,
    required this.morph,
    required this.fillColor,
    required this.strokeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseR = size.width * 0.43;
    final amp = size.width * (0.045 + 0.03 * morph);
    const lobes = 8;
    const steps = 72;

    final path = Path();
    for (var i = 0; i <= steps; i++) {
      final a = (i / steps) * math.pi * 2 + rotation;
      final r = baseR + amp * math.cos(lobes * (a - rotation));
      final pt = Offset(center.dx + r * math.cos(a), center.dy + r * math.sin(a));
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();

    canvas.drawPath(path, Paint()..color = fillColor);
    canvas.drawPath(
      path,
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
  }

  @override
  bool shouldRepaint(_ScallopedBlobPainter old) =>
      old.rotation != rotation ||
      old.morph != morph ||
      old.fillColor != fillColor;
}

/// Material 3 Expressive wavy playback progress bar & scrubber.
class ExpressiveWavySeekBar extends StatefulWidget {
  final double value;
  final double max;
  final double? buffered;
  final bool isPlaying;
  final double? markerStart;
  final double? markerEnd;
  final String Function(double seconds)? tooltipFormatter;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  const ExpressiveWavySeekBar({
    super.key,
    required this.value,
    required this.max,
    this.buffered,
    this.isPlaying = false,
    this.markerStart,
    this.markerEnd,
    this.tooltipFormatter,
    this.onChangeStart,
    this.onChanged,
    this.onChangeEnd,
  });

  @override
  State<ExpressiveWavySeekBar> createState() => _ExpressiveWavySeekBarState();
}

class _ExpressiveWavySeekBarState extends State<ExpressiveWavySeekBar>
    with TickerProviderStateMixin {
  late final AnimationController _waveCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  late final AnimationController _ampCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  bool _dragging = false;
  bool _hovering = false;

  @override
  void initState() {
    super.initState();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(ExpressiveWavySeekBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    if (widget.isPlaying && !_dragging) {
      if (!_waveCtrl.isAnimating) _waveCtrl.repeat();
      _ampCtrl.forward();
    } else {
      _ampCtrl.reverse().then((_) {
        if (mounted && (!widget.isPlaying || _dragging)) {
          _waveCtrl.stop();
        }
      });
    }
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    _ampCtrl.dispose();
    super.dispose();
  }

  double _valueFromDx(double dx, double width) {
    const pad = 12.0;
    final usable = (width - pad * 2).clamp(1.0, double.infinity);
    final t = ((dx - pad) / usable).clamp(0.0, 1.0);
    return t * (widget.max > 0 ? widget.max : 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final safeMax = widget.max > 0 ? widget.max : 1.0;
    final ratio = (widget.value / safeMax).clamp(0.0, 1.0);
    final bufRatio = widget.buffered != null
        ? (widget.buffered! / safeMax).clamp(0.0, 1.0)
        : 0.0;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final handleX = 12.0 + (width - 24.0) * ratio;

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (d) {
              setState(() => _dragging = true);
              _syncAnimation();
              final v = _valueFromDx(d.localPosition.dx, width);
              widget.onChangeStart?.call(v);
              widget.onChanged?.call(v);
            },
            onHorizontalDragUpdate: (d) {
              final v = _valueFromDx(d.localPosition.dx, width);
              widget.onChanged?.call(v);
            },
            onHorizontalDragEnd: (_) {
              setState(() => _dragging = false);
              _syncAnimation();
              widget.onChangeEnd?.call(widget.value);
            },
            onTapDown: (d) {
              final v = _valueFromDx(d.localPosition.dx, width);
              widget.onChangeStart?.call(v);
              widget.onChanged?.call(v);
              widget.onChangeEnd?.call(v);
            },
            child: SizedBox(
              height: 44,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  AnimatedBuilder(
                    animation: Listenable.merge([_waveCtrl, _ampCtrl]),
                    builder: (context, _) {
                      return CustomPaint(
                        size: Size(width, 44),
                        painter: _ExpressiveWavyPainter(
                          ratio: ratio,
                          bufferedRatio: bufRatio,
                          phase: _waveCtrl.value * math.pi * 2,
                          amplitudeFactor: _ampCtrl.value,
                          activeHighlight: _dragging || _hovering,
                          markerStartRatio: widget.markerStart != null
                              ? (widget.markerStart! / safeMax).clamp(0.0, 1.0)
                              : null,
                          markerEndRatio: widget.markerEnd != null
                              ? (widget.markerEnd! / safeMax).clamp(0.0, 1.0)
                              : null,
                        ),
                      );
                    },
                  ),
                  if (_dragging && widget.tooltipFormatter != null)
                    Positioned(
                      left: (handleX - 34).clamp(0.0, math.max(0.0, width - 68)),
                      top: -28,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: NothingColors.textPrimary,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.45),
                              blurRadius: 10,
                            ),
                          ],
                        ),
                        child: Text(
                          widget.tooltipFormatter!(widget.value),
                          style: const TextStyle(
                            color: Colors.black,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ExpressiveWavyPainter extends CustomPainter {
  final double ratio;
  final double bufferedRatio;
  final double phase;
  final double amplitudeFactor;
  final bool activeHighlight;
  final double? markerStartRatio;
  final double? markerEndRatio;

  _ExpressiveWavyPainter({
    required this.ratio,
    required this.bufferedRatio,
    required this.phase,
    required this.amplitudeFactor,
    required this.activeHighlight,
    this.markerStartRatio,
    this.markerEndRatio,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 12.0;
    const gap = 7.0;
    final cy = size.height / 2;
    final usableW = math.max(1.0, size.width - pad * 2);
    final thumbX = pad + usableW * ratio;
    final trackStroke = activeHighlight ? 5.2 : 4.2;

    // 1. Inactive base track (right of thumb with MD3 Expressive gap)
    final rightStart = math.min(pad + usableW, thumbX + gap);
    if (rightStart < pad + usableW) {
      canvas.drawLine(
        Offset(rightStart, cy),
        Offset(pad + usableW, cy),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.18)
          ..strokeWidth = trackStroke
          ..strokeCap = StrokeCap.round,
      );
    }

    // 2. Buffered range ahead of thumb
    final bufX = pad + usableW * bufferedRatio;
    if (bufX > rightStart + 2) {
      canvas.drawLine(
        Offset(rightStart, cy),
        Offset(bufX, cy),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.34)
          ..strokeWidth = trackStroke
          ..strokeCap = StrokeCap.round,
      );
    }

    // 3. Optional opening/ending highlight band
    if (markerStartRatio != null && markerEndRatio != null) {
      final mx1 = pad + usableW * markerStartRatio!;
      final mx2 = pad + usableW * markerEndRatio!;
      if (mx2 > mx1 + 2) {
        canvas.drawLine(
          Offset(mx1, cy),
          Offset(mx2, cy),
          Paint()
            ..color = const Color(0xFFFBBF24).withValues(alpha: 0.65)
            ..strokeWidth = trackStroke + 1.2
            ..strokeCap = StrokeCap.round,
        );
      }
    }

    // 4. Active wavy MD3 Expressive track (left of thumb minus gap)
    final activeEnd = math.max(pad, thumbX - gap);
    if (activeEnd > pad + 1) {
      final activePaint = Paint()
        ..color = NothingColors.red
        ..strokeWidth = trackStroke
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;

      final amp = 2.6 * amplitudeFactor;
      if (amp < 0.15) {
        canvas.drawLine(Offset(pad, cy), Offset(activeEnd, cy), activePaint);
      } else {
        final path = Path();
        const step = 3.0;
        const wavelength = 24.0;
        var started = false;
        for (var x = pad; x <= activeEnd; x += step) {
          final edgeFade = ((activeEnd - x) / 14.0).clamp(0.0, 1.0);
          final y = cy +
              amp *
                  edgeFade *
                  math.sin((x - pad) / wavelength * math.pi * 2 - phase);
          if (!started) {
            path.moveTo(x, y);
            started = true;
          } else {
            path.lineTo(x, y);
          }
        }
        path.lineTo(activeEnd, cy);
        canvas.drawPath(path, activePaint);
      }
    }

    // 5. Stop indicator dot at the far right end (MD3 Expressive detail)
    if (thumbX < pad + usableW - 10) {
      canvas.drawCircle(
        Offset(pad + usableW, cy),
        2.1,
        Paint()..color = NothingColors.textPrimary.withValues(alpha: 0.7),
      );
    }

    // 6. MD3 Expressive vertical pill handle
    final pillW = activeHighlight ? 5.2 : 4.2;
    final pillH = activeHighlight ? 28.0 : 22.0;
    final pillRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(thumbX, cy), width: pillW, height: pillH),
      const Radius.circular(4),
    );
    canvas.drawRRect(
      pillRect,
      Paint()..color = NothingColors.textPrimary,
    );
  }

  @override
  bool shouldRepaint(_ExpressiveWavyPainter old) =>
      old.ratio != ratio ||
      old.bufferedRatio != bufferedRatio ||
      old.phase != phase ||
      old.amplitudeFactor != amplitudeFactor ||
      old.activeHighlight != activeHighlight;
}
