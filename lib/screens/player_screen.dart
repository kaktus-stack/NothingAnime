import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../services/anime_models.dart';
import '../services/library_service.dart';
import '../services/shader_manager.dart';
import '../theme/nothing_theme.dart';

class PlayerScreen extends StatefulWidget {
  final String title;
  final String source;
  final String? releaseTitle;
  final List<CatalogEpisode>? episodes;
  final int initialEpisodeIndex;
  final String initialQuality;

  const PlayerScreen({
    super.key,
    required this.title,
    required this.source,
    this.releaseTitle,
    this.episodes,
    this.initialEpisodeIndex = 0,
    this.initialQuality = '1080P',
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final Player _player = Player(
    configuration: const PlayerConfiguration(
      title: 'NothingAnime',
      osc: false,
    ),
  );
  late final VideoController _controller = VideoController(
    _player,
    configuration: VideoControllerConfiguration(
      enableHardwareAcceleration: true,
      hwdec: (!kIsWeb && Platform.isAndroid) ? 'mediacodec-copy' : 'auto-copy',
    ),
  );

  UpscalePreset _upscale = ShaderManager.instance.defaultUpscale;
  AsciiMode _ascii = ShaderManager.instance.defaultAscii;
  late int _episodeIndex = widget.initialEpisodeIndex;
  late String _quality = widget.initialQuality;
  late String _activeSource = widget.source;
  bool _restoredPosition = false;
  Duration? _pendingRestorePosition;
  Timer? _progressTimer;
  StreamSubscription<Duration>? _durSub;
  StreamSubscription<bool>? _completedSub;
  StreamSubscription<VideoParams>? _videoParamsSub;
  int _videoW = 0;
  int _videoH = 0;
  bool _advancingEpisode = false;
  bool _switchingMedia = false;
  bool _disposed = false;

  CatalogEpisode? get _currentEpisode {
    final eps = widget.episodes;
    if (eps == null || _episodeIndex < 0 || _episodeIndex >= eps.length) {
      return null;
    }
    return eps[_episodeIndex];
  }

  String get _activeProgressKey => _currentEpisode != null
      ? 'anilibria_ep_${_currentEpisode!.id}'
      : _activeSource;

  String get _displayTitle {
    final ep = _currentEpisode;
    if (ep != null) {
      final prefix = widget.releaseTitle ?? widget.title;
      return '$prefix // EP ${ep.ordinalLabel}';
    }
    return widget.title;
  }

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
    if (_disposed || !mounted) return;

    _durSub = _player.stream.duration.listen((dur) {
      if (_disposed || !mounted) return;
      final restore = _pendingRestorePosition;
      if (!_restoredPosition && dur.inSeconds > 15 && restore != null) {
        _restoredPosition = true;
        _pendingRestorePosition = null;
        if (restore.inSeconds > 5 &&
            restore < dur - const Duration(seconds: 10)) {
          _player.seek(restore);
        }
      }
    });

    _completedSub = _player.stream.completed.listen((completed) {
      if (_disposed ||
          !mounted ||
          !completed ||
          _advancingEpisode ||
          _switchingMedia) {
        return;
      }
      if (_player.state.duration < const Duration(seconds: 5)) return;
      final eps = widget.episodes;
      if (eps != null && _episodeIndex + 1 < eps.length) {
        _advancingEpisode = true;
        _switchEpisode(_episodeIndex + 1).whenComplete(() {
          _advancingEpisode = false;
        });
      }
    });

    _videoParamsSub = _player.stream.videoParams.listen((vp) {
      if (_disposed || !mounted) return;
      final w = (vp.dw != null && vp.dw! > 0) ? vp.dw! : (vp.w ?? 0);
      final h = (vp.dh != null && vp.dh! > 0) ? vp.dh! : (vp.h ?? 0);
      if (w > 0 && h > 0 && (w != _videoW || h != _videoH)) {
        _videoW = w;
        _videoH = h;
        _syncRenderResolution();
      }
    });

    final initialEp = _currentEpisode;
    if (initialEp != null) {
      final resolved = initialEp.resolveStream(_quality);
      if (resolved != null) {
        _quality = resolved.quality;
        _activeSource = resolved.url;
      }
    }

    await _openCurrentMedia();
    if (_disposed || !mounted) return;

    _progressTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_disposed || !mounted) return;
      LibraryService.instance.saveProgress(
        _activeProgressKey,
        _player.state.position,
        _player.state.duration,
      );
    });
  }

  Future<void> _openCurrentMedia({Duration? exactPosition}) async {
    _restoredPosition = false;
    if (exactPosition != null) {
      _pendingRestorePosition = exactPosition;
    } else {
      final saved = await LibraryService.instance.getProgress(_activeProgressKey);
      if (_disposed || !mounted) return;
      _pendingRestorePosition = saved != null
          ? Duration(milliseconds: saved.positionMs)
          : null;
    }

    if (_currentEpisode != null) {
      await LibraryService.instance.addRecentStream(_displayTitle, _activeSource);
      if (_disposed || !mounted) return;
    }

    await _player.open(Media(_activeSource));
  }

  Future<void> _switchEpisode(int nextIndex) async {
    if (_disposed || !mounted || _switchingMedia) return;
    final eps = widget.episodes;
    if (eps == null || nextIndex < 0 || nextIndex >= eps.length) return;

    _switchingMedia = true;
    try {
      await LibraryService.instance.saveProgress(
        _activeProgressKey,
        _player.state.position,
        _player.state.duration,
      );
      if (_disposed || !mounted) return;

      final nextEp = eps[nextIndex];
      final resolved = nextEp.resolveStream(_quality);
      if (resolved == null) return;

      setState(() {
        _episodeIndex = nextIndex;
        _quality = resolved.quality;
        _activeSource = resolved.url;
      });

      await _openCurrentMedia();
    } finally {
      _switchingMedia = false;
    }
  }

  Future<String?> _cycleQuality() async {
    if (_disposed || !mounted || _switchingMedia) return null;
    final ep = _currentEpisode;
    if (ep == null) return null;
    final available = ep.availableQualities;
    if (available.length <= 1) return _quality;

    final idx = available.indexOf(_quality);
    final next = available[(idx + 1) % available.length];
    final resolved = ep.resolveStream(next);
    if (resolved == null) return null;

    _switchingMedia = true;
    try {
      final currentPos = _player.state.position;
      setState(() {
        _quality = resolved.quality;
        _activeSource = resolved.url;
      });
      await StreamQualityPrefs.savePreferred(resolved.quality);
      if (_disposed || !mounted) return null;
      await _openCurrentMedia(exactPosition: currentPos);
      return resolved.quality;
    } finally {
      _switchingMedia = false;
    }
  }

  Future<void> _syncRenderResolution() async {
    if (_disposed || !mounted || kIsWeb) return;
    if (!(Platform.isLinux || Platform.isWindows || Platform.isMacOS)) return;

    if (_ascii != AsciiMode.off ||
        _upscale == UpscalePreset.off ||
        _videoW <= 0 ||
        _videoH <= 0) {
      await _controller.setSize(width: null, height: null);
      return;
    }

    // Anime4K_Upscale_CNN_x2_* skips execution unless OUTPUT.w / MAIN.w > 1.2.
    // Scale the offscreen FBO proportionally so the CNN upscaler actually runs
    // on GPU while preserving exact video aspect ratio.
    final desiredFactor = _upscale == UpscalePreset.eco ? 1.5 : 2.0;
    final maxW = _upscale == UpscalePreset.eco ? 2880.0 : 3840.0;
    final maxH = _upscale == UpscalePreset.eco ? 1620.0 : 2160.0;
    final capScaleW = maxW / _videoW;
    final capScaleH = maxH / _videoH;
    final scale = [desiredFactor, capScaleW, capScaleH].reduce(
      (a, b) => a < b ? a : b,
    );

    if (scale <= 1.21) {
      await _controller.setSize(width: null, height: null);
      return;
    }

    final targetW = ((_videoW * scale).round() ~/ 2) * 2;
    final targetH = ((_videoH * scale).round() ~/ 2) * 2;
    if (targetW > 0 && targetH > 0) {
      await _controller.setSize(width: targetW, height: targetH);
    }
  }

  Future<void> _cycleAscii() async {
    if (_disposed || !mounted) return;
    final next = _ascii.next();
    setState(() => _ascii = next);
    await _syncRenderResolution();
    if (_disposed || !mounted) return;
    await ShaderManager.instance.applyToPlayer(
      _player,
      upscale: _upscale,
      ascii: next,
    );
  }

  Future<void> _cycleUpscale() async {
    if (_disposed || !mounted) return;
    final next = _upscale.next();
    setState(() {
      _upscale = next;
      // Switching upscale implies user wants normal video if ASCII was on
      if (_ascii != AsciiMode.off && next != UpscalePreset.off) {
        _ascii = AsciiMode.off;
      }
    });
    await _syncRenderResolution();
    if (_disposed || !mounted) return;
    await ShaderManager.instance.applyToPlayer(
      _player,
      upscale: _upscale,
      ascii: _ascii,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _progressTimer?.cancel();
    _durSub?.cancel();
    _completedSub?.cancel();
    _videoParamsSub?.cancel();
    LibraryService.instance.saveProgress(
      _activeProgressKey,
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
          title: _displayTitle,
          upscale: _upscale,
          ascii: _ascii,
          episodes: widget.episodes,
          episodeIndex: _episodeIndex,
          quality: _currentEpisode != null ? _quality : null,
          onSelectEpisode: _switchEpisode,
          onCycleQuality: _currentEpisode != null ? _cycleQuality : null,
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
  final List<CatalogEpisode>? episodes;
  final int episodeIndex;
  final String? quality;
  final Future<void> Function(int index) onSelectEpisode;
  final Future<String?> Function()? onCycleQuality;
  final Future<void> Function() onCycleAscii;
  final Future<void> Function() onCycleUpscale;
  final VoidCallback onExit;

  const _NothingPlayerOverlay({
    required this.videoState,
    required this.player,
    required this.title,
    required this.upscale,
    required this.ascii,
    required this.episodes,
    required this.episodeIndex,
    required this.quality,
    required this.onSelectEpisode,
    required this.onCycleQuality,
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

  CatalogEpisode? get _currentEpisode {
    final eps = widget.episodes;
    if (eps == null ||
        widget.episodeIndex < 0 ||
        widget.episodeIndex >= eps.length) {
      return null;
    }
    return eps[widget.episodeIndex];
  }

  bool get _hasPrevEpisode => widget.episodes != null && widget.episodeIndex > 0;

  bool get _hasNextEpisode =>
      widget.episodes != null &&
      widget.episodeIndex + 1 < widget.episodes!.length;

  Future<void> _skipOpOrDefault() async {
    final ep = _currentEpisode;
    final posSec = widget.player.state.position.inSeconds;
    if (ep != null &&
        ep.hasOpeningRange &&
        posSec >= ep.openingStart! &&
        posSec < ep.openingStop! - 1) {
      await widget.player.seek(Duration(seconds: ep.openingStop!));
      _showToast('SKIPPED OP');
      _restartHideTimer();
      return;
    }
    if (ep != null &&
        ep.hasEndingRange &&
        posSec >= ep.endingStart! &&
        posSec < ep.endingStop! - 1 &&
        _hasNextEpisode) {
      await widget.onSelectEpisode(widget.episodeIndex + 1);
      _showToast('NEXT EPISODE');
      _restartHideTimer();
      return;
    }
    await _seekBy(const Duration(seconds: 85));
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
          _skipOpOrDefault();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyQ && widget.onCycleQuality != null) {
          widget.onCycleQuality!().then((label) {
            if (mounted && label != null) _showToast('QUALITY // $label');
          });
          _restartHideTimer();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyN && _hasNextEpisode) {
          widget.onSelectEpisode(widget.episodeIndex + 1).then((_) {
            if (mounted) _showToast('NEXT EPISODE');
          });
          _restartHideTimer();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyP && _hasPrevEpisode) {
          widget.onSelectEpisode(widget.episodeIndex - 1).then((_) {
            if (mounted) _showToast('PREV EPISODE');
          });
          _restartHideTimer();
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
          if (widget.episodes != null && widget.episodes!.length > 1)
            IconButton(
              tooltip: 'Episodes',
              icon: const Icon(Icons.playlist_play, color: NothingColors.textPrimary),
              onPressed: () => _openEpisodesSheet(context),
            ),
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
                  if (_hasPrevEpisode)
                    IconButton(
                      tooltip: 'Prev Episode (P)',
                      onPressed: () {
                        widget.onSelectEpisode(widget.episodeIndex - 1);
                        _restartHideTimer();
                      },
                      icon: const Icon(Icons.skip_previous),
                    ),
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
                  if (_hasNextEpisode)
                    IconButton(
                      tooltip: 'Next Episode (N)',
                      onPressed: () {
                        widget.onSelectEpisode(widget.episodeIndex + 1);
                        _restartHideTimer();
                      },
                      icon: const Icon(Icons.skip_next),
                    ),
                  const SizedBox(width: 4),
                  _buildSmartSkipPill(),
                ],
              ),

              // Quick Quality, Shader & Speed Pills
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (widget.quality != null && widget.onCycleQuality != null)
                    NothingPill(
                      label: widget.quality!,
                      icon: Icons.hd_outlined,
                      active: widget.quality == '1080P' ||
                          widget.quality == '720P',
                      onTap: () async {
                        final label = await widget.onCycleQuality!();
                        _restartHideTimer();
                        if (mounted && label != null) {
                          _showToast('QUALITY // $label');
                        }
                      },
                    ),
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
                  _buildSpeedPill(),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSmartSkipPill() {
    final ep = _currentEpisode;
    if (ep == null || (!ep.hasOpeningRange && !ep.hasEndingRange)) {
      return NothingPill(
        label: '+85S OP',
        onTap: () => _seekBy(const Duration(seconds: 85)),
      );
    }

    return StreamBuilder<Duration>(
      stream: widget.player.stream.position,
      initialData: widget.player.state.position,
      builder: (context, snap) {
        final posSec = (snap.data ?? Duration.zero).inSeconds;
        final inOpening = ep.hasOpeningRange &&
            posSec >= ep.openingStart! &&
            posSec < ep.openingStop! - 1;
        final inEnding = ep.hasEndingRange &&
            posSec >= ep.endingStart! &&
            posSec < ep.endingStop! - 1 &&
            _hasNextEpisode;

        if (inOpening) {
          return NothingPill(
            label: 'SKIP OP',
            icon: Icons.fast_forward,
            active: true,
            accentRed: true,
            onTap: _skipOpOrDefault,
          );
        }
        if (inEnding) {
          return NothingPill(
            label: 'NEXT EP',
            icon: Icons.skip_next,
            active: true,
            accentRed: true,
            onTap: _skipOpOrDefault,
          );
        }
        return NothingPill(
          label: '+85S OP',
          onTap: () => _seekBy(const Duration(seconds: 85)),
        );
      },
    );
  }

  void _openEpisodesSheet(BuildContext context) {
    final eps = widget.episodes;
    if (eps == null || eps.isEmpty) return;
    _hideTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: NothingColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: NothingColors.border),
      ),
      builder: (ctx) => _EpisodePickerSheet(
        episodes: eps,
        currentIndex: widget.episodeIndex,
        onSelect: (index) async {
          Navigator.pop(ctx);
          await widget.onSelectEpisode(index);
          _restartHideTimer();
        },
      ),
    ).whenComplete(_restartHideTimer);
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

class _EpisodePickerSheet extends StatelessWidget {
  final List<CatalogEpisode> episodes;
  final int currentIndex;
  final ValueChanged<int> onSelect;

  const _EpisodePickerSheet({
    required this.episodes,
    required this.currentIndex,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.65,
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '[ EPISODES // ${episodes.length} ]',
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.5,
                  color: NothingColors.textMuted,
                ),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: episodes.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (ctx, i) {
                    final ep = episodes[i];
                    final selected = i == currentIndex;
                    return ListTile(
                      dense: true,
                      enabled: ep.hasStream,
                      leading: NothingStatusLed(
                        active: selected,
                        color: selected ? NothingColors.red : NothingColors.border,
                      ),
                      title: Text(
                        ep.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          color: ep.hasStream
                              ? NothingColors.textPrimary
                              : NothingColors.textMuted,
                        ),
                      ),
                      trailing: Text(
                        ep.availableQualities.isEmpty
                            ? 'OFFLINE'
                            : ep.availableQualities.first,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10,
                          color: NothingColors.textMuted,
                        ),
                      ),
                      onTap: ep.hasStream ? () => onSelect(i) : null,
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
