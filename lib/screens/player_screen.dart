import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../services/library_service.dart';
import '../services/shader_manager.dart';
import '../theme/nothing_theme.dart';

class PlayerScreen extends StatefulWidget {
  final String title;
  final String source;

  const PlayerScreen({
    super.key,
    required this.title,
    required this.source,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final Player _player = Player(
    configuration: const PlayerConfiguration(
      title: 'NothingAnime',
    ),
  );
  late final VideoController _controller = VideoController(_player);

  UpscalePreset _upscale = ShaderManager.instance.defaultUpscale;
  AsciiMode _ascii = ShaderManager.instance.defaultAscii;
  bool _restoredPosition = false;
  Timer? _progressTimer;
  StreamSubscription<Duration>? _durSub;

  @override
  void initState() {
    super.initState();
    _initPlayback();
  }

  Future<void> _initPlayback() async {
    await ShaderManager.instance.applyToPlayer(
      _player,
      upscale: _upscale,
      ascii: _ascii,
    );

    final saved = await LibraryService.instance.getProgress(widget.source);
    _durSub = _player.stream.duration.listen((dur) {
      if (!_restoredPosition && dur.inSeconds > 15 && saved != null) {
        _restoredPosition = true;
        final target = Duration(milliseconds: saved.positionMs);
        if (target.inSeconds > 5 && target < dur - const Duration(seconds: 10)) {
          _player.seek(target);
        }
      }
    });

    await _player.open(Media(widget.source));

    _progressTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      LibraryService.instance.saveProgress(
        widget.source,
        _player.state.position,
        _player.state.duration,
      );
    });
  }

  Future<void> _cycleAscii() async {
    final next = _ascii.next();
    setState(() => _ascii = next);
    await ShaderManager.instance.applyToPlayer(
      _player,
      upscale: _upscale,
      ascii: next,
    );
  }

  Future<void> _cycleUpscale() async {
    final next = _upscale.next();
    setState(() {
      _upscale = next;
      // Switching upscale implies user wants normal video if ASCII was on
      if (_ascii != AsciiMode.off && next != UpscalePreset.off) {
        _ascii = AsciiMode.off;
      }
    });
    await ShaderManager.instance.applyToPlayer(
      _player,
      upscale: _upscale,
      ascii: _ascii,
    );
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    _durSub?.cancel();
    LibraryService.instance.saveProgress(
      widget.source,
      _player.state.position,
      _player.state.duration,
    );
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NothingColors.bg,
      body: Video(
        controller: _controller,
        fill: NothingColors.bg,
        controls: (videoState) => _NothingPlayerOverlay(
          videoState: videoState,
          player: _player,
          title: widget.title,
          upscale: _upscale,
          ascii: _ascii,
          onCycleAscii: _cycleAscii,
          onCycleUpscale: _cycleUpscale,
          onExit: () => Navigator.of(context).maybePop(),
        ),
      ),
    );
  }
}

class _NothingPlayerOverlay extends StatefulWidget {
  final VideoState videoState;
  final Player player;
  final String title;
  final UpscalePreset upscale;
  final AsciiMode ascii;
  final Future<void> Function() onCycleAscii;
  final Future<void> Function() onCycleUpscale;
  final VoidCallback onExit;

  const _NothingPlayerOverlay({
    required this.videoState,
    required this.player,
    required this.title,
    required this.upscale,
    required this.ascii,
    required this.onCycleAscii,
    required this.onCycleUpscale,
    required this.onExit,
  });

  @override
  State<_NothingPlayerOverlay> createState() => _NothingPlayerOverlayState();
}

class _NothingPlayerOverlayState extends State<_NothingPlayerOverlay> {
  final FocusNode _focusNode = FocusNode();
  bool _visible = true;
  Timer? _hideTimer;
  String? _toastText;
  Timer? _toastTimer;
  double? _dragSeconds;

  @override
  void initState() {
    super.initState();
    _restartHideTimer();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _toastTimer?.cancel();
    _focusNode.dispose();
    super.dispose();
  }

  void _restartHideTimer() {
    _hideTimer?.cancel();
    if (!_visible) setState(() => _visible = true);
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && widget.player.state.playing) {
        setState(() => _visible = false);
      }
    });
  }

  void _showToast(String msg) {
    _toastTimer?.cancel();
    setState(() => _toastText = msg);
    _toastTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _toastText = null);
    });
  }

  Future<void> _seekBy(Duration delta) async {
    final dur = widget.player.state.duration;
    final next = widget.player.state.position + delta;
    final clamped = next < Duration.zero
        ? Duration.zero
        : (dur > Duration.zero && next > dur ? dur : next);
    await widget.player.seek(clamped);
    _showToast(delta.isNegative
        ? '${delta.inSeconds}s'
        : '+${delta.inSeconds}s');
    _restartHideTimer();
  }

  @override
  Widget build(BuildContext context) {
    final isFullscreen = widget.videoState.isFullscreen();

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;

        if (key == LogicalKeyboardKey.space) {
          widget.player.playOrPause();
          _restartHideTimer();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowRight) {
          _seekBy(const Duration(seconds: 10));
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowLeft) {
          _seekBy(const Duration(seconds: -10));
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyA) {
          widget.onCycleAscii().then((_) {
            if (mounted) _showToast('RENDER // ${widget.ascii.shortLabel}');
          });
          _restartHideTimer();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyU) {
          widget.onCycleUpscale().then((_) {
            if (mounted) _showToast('UPSCALE // ${widget.upscale.shortLabel}');
          });
          _restartHideTimer();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyS) {
          _seekBy(const Duration(seconds: 85));
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyF) {
          widget.videoState.toggleFullscreen();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyM) {
          final currentVol = widget.player.state.volume;
          widget.player.setVolume(currentVol > 0 ? 0 : 100);
          _showToast(currentVol > 0 ? 'AUDIO // MUTED' : 'AUDIO // 100%');
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.escape && isFullscreen) {
          widget.videoState.exitFullscreen();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: MouseRegion(
        onHover: (_) => _restartHideTimer(),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () {
            if (_visible) {
              _hideTimer?.cancel();
              setState(() => _visible = false);
            } else {
              _restartHideTimer();
            }
          },
          onDoubleTap: () => widget.player.playOrPause(),
          child: Stack(
            children: [
              // HUD Overlay
              AnimatedOpacity(
                opacity: _visible ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 180),
                child: IgnorePointer(
                  ignoring: !_visible,
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0xCC000000),
                          Color(0x00000000),
                          Color(0x00000000),
                          Color(0xDD000000),
                        ],
                        stops: [0.0, 0.22, 0.72, 1.0],
                      ),
                    ),
                    child: SafeArea(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _buildTopBar(context, isFullscreen),
                          _buildBottomBar(context, isFullscreen),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // Center floating toast on hotkey / shader switch
              if (_toastText != null)
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xE60B0B0D),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: NothingColors.red, width: 1),
                    ),
                    child: Text(
                      _toastText!,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.5,
                        color: NothingColors.textPrimary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context, bool isFullscreen) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          IconButton(
            onPressed: () {
              if (isFullscreen) {
                widget.videoState.exitFullscreen();
              } else {
                widget.onExit();
              }
            },
            icon: const Icon(Icons.arrow_back_ios_new, size: 18),
            color: NothingColors.textPrimary,
          ),
          const SizedBox(width: 4),
          const NothingStatusLed(active: true),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              widget.title.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.4,
                color: NothingColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          _buildTrackButton(context),
          IconButton(
            tooltip: 'Fullscreen (F)',
            onPressed: () => widget.videoState.toggleFullscreen(),
            icon: Icon(
              isFullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
              color: NothingColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar(BuildContext context, bool isFullscreen) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Progress bar
          StreamBuilder<Duration>(
            stream: widget.player.stream.position,
            initialData: widget.player.state.position,
            builder: (context, posSnap) {
              return StreamBuilder<Duration>(
                stream: widget.player.stream.duration,
                initialData: widget.player.state.duration,
                builder: (context, durSnap) {
                  final pos = posSnap.data ?? Duration.zero;
                  final dur = durSnap.data ?? Duration.zero;
                  final maxSec =
                      dur.inMilliseconds > 0 ? dur.inMilliseconds / 1000.0 : 1.0;
                  final curSec = (_dragSeconds ??
                          (pos.inMilliseconds / 1000.0))
                      .clamp(0.0, maxSec);

                  return Column(
                    children: [
                      Slider(
                        value: curSec,
                        min: 0,
                        max: maxSec,
                        onChanged: (v) {
                          _restartHideTimer();
                          setState(() => _dragSeconds = v);
                        },
                        onChangeEnd: (v) async {
                          await widget.player.seek(
                            Duration(milliseconds: (v * 1000).round()),
                          );
                          if (mounted) setState(() => _dragSeconds = null);
                        },
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _fmt(Duration(
                                  milliseconds: (curSec * 1000).round())),
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                                color: NothingColors.textPrimary,
                              ),
                            ),
                            Text(
                              _fmt(dur),
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                                color: NothingColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
          const SizedBox(height: 8),

          // Transport & Shader Pills
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: '-10s (Left)',
                    onPressed: () => _seekBy(const Duration(seconds: -10)),
                    icon: const Icon(Icons.replay_10),
                  ),
                  StreamBuilder<bool>(
                    stream: widget.player.stream.playing,
                    initialData: widget.player.state.playing,
                    builder: (context, snap) {
                      final playing = snap.data ?? false;
                      return Container(
                        decoration: BoxDecoration(
                          color: NothingColors.textPrimary,
                          shape: BoxShape.circle,
                        ),
                        child: IconButton(
                          tooltip: 'Play / Pause (Space)',
                          onPressed: () {
                            widget.player.playOrPause();
                            _restartHideTimer();
                          },
                          icon: Icon(
                            playing ? Icons.pause : Icons.play_arrow,
                            color: Colors.black,
                          ),
                        ),
                      );
                    },
                  ),
                  IconButton(
                    tooltip: '+10s (Right)',
                    onPressed: () => _seekBy(const Duration(seconds: 10)),
                    icon: const Icon(Icons.forward_10),
                  ),
                  const SizedBox(width: 4),
                  NothingPill(
                    label: '+85S OP',
                    onTap: () => _seekBy(const Duration(seconds: 85)),
                  ),
                ],
              ),

              // Quick Shader & Speed Pills
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NothingPill(
                    label: widget.ascii == AsciiMode.off
                        ? 'ASCII: OFF'
                        : widget.ascii.shortLabel,
                    icon: Icons.terminal,
                    active: widget.ascii != AsciiMode.off,
                    accentRed: true,
                    onTap: () async {
                      await widget.onCycleAscii();
                      _restartHideTimer();
                      if (mounted) {
                        _showToast('RENDER // ${widget.ascii.shortLabel}');
                      }
                    },
                  ),
                  const SizedBox(width: 8),
                  NothingPill(
                    label: 'UP: ${widget.upscale.shortLabel}',
                    icon: Icons.auto_awesome,
                    active: widget.ascii == AsciiMode.off &&
                        widget.upscale != UpscalePreset.off,
                    onTap: () async {
                      await widget.onCycleUpscale();
                      _restartHideTimer();
                      if (mounted) {
                        _showToast('UPSCALE // ${widget.upscale.shortLabel}');
                      }
                    },
                  ),
                  const SizedBox(width: 8),
                  _buildSpeedPill(),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSpeedPill() {
    return StreamBuilder<double>(
      stream: widget.player.stream.rate,
      initialData: widget.player.state.rate,
      builder: (context, snap) {
        final rate = snap.data ?? 1.0;
        const rates = [1.0, 1.25, 1.5, 2.0, 0.75];
        return NothingPill(
          label: '${rate.toStringAsFixed(rate == rate.roundToDouble() ? 0 : 2)}X',
          onTap: () {
            final idx = rates.indexWhere((r) => (r - rate).abs() < 0.05);
            final next = rates[(idx + 1) % rates.length];
            widget.player.setRate(next);
            _showToast('SPEED // ${next}X');
            _restartHideTimer();
          },
        );
      },
    );
  }

  Widget _buildTrackButton(BuildContext context) {
    return IconButton(
      tooltip: 'Audio & Subtitles',
      icon: const Icon(Icons.subtitles_outlined, color: NothingColors.textPrimary),
      onPressed: () {
        _hideTimer?.cancel();
        showModalBottomSheet<void>(
          context: context,
          backgroundColor: NothingColors.surface,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            side: BorderSide(color: NothingColors.border),
          ),
          builder: (ctx) => _TrackPickerSheet(player: widget.player),
        ).whenComplete(_restartHideTimer);
      },
    );
  }

  static String _fmt(Duration d) {
    final totalSec = d.inSeconds.clamp(0, 359999);
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }
}

class _TrackPickerSheet extends StatelessWidget {
  final Player player;

  const _TrackPickerSheet({required this.player});

  @override
  Widget build(BuildContext context) {
    final tracks = player.state.tracks;
    final currentAudio = player.state.track.audio;
    final currentSub = player.state.track.subtitle;

    return Padding(
      padding: const EdgeInsets.all(18),
      child: ListView(
        shrinkWrap: true,
        children: [
          const Text(
            '[ AUDIO TRACKS ]',
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
              color: NothingColors.textMuted,
            ),
          ),
          const SizedBox(height: 8),
          for (final a in tracks.audio)
            ListTile(
              dense: true,
              title: Text(
                '${a.title ?? a.id} ${a.language != null ? "(${a.language})" : ""}',
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
              ),
              trailing: a.id == currentAudio.id
                  ? const NothingStatusLed(active: true)
                  : null,
              onTap: () {
                player.setAudioTrack(a);
                Navigator.pop(context);
              },
            ),
          const Divider(height: 24),
          const Text(
            '[ SUBTITLES ]',
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
              color: NothingColors.textMuted,
            ),
          ),
          const SizedBox(height: 8),
          for (final s in tracks.subtitle)
            ListTile(
              dense: true,
              title: Text(
                '${s.title ?? s.id} ${s.language != null ? "(${s.language})" : ""}',
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
              ),
              trailing: s.id == currentSub.id
                  ? const NothingStatusLed(active: true)
                  : null,
              onTap: () {
                player.setSubtitleTrack(s);
                Navigator.pop(context);
              },
            ),
        ],
      ),
    );
  }
}
