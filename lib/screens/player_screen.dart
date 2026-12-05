import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../services/anime_models.dart';
import '../services/library_service.dart';
import '../services/shader_manager.dart';
import '../theme/nothing_theme.dart';

bool get _isMobilePlatform =>
    !kIsWeb && (Platform.isAndroid || Platform.isIOS);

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
      // Keep null on Android so AndroidVideoController picks its safe default
      // ('auto-safe') instead of forcing 'mediacodec-copy' without shaders.
      hwdec: _isMobilePlatform ? null : 'auto-copy',
    ),
  );

  UpscalePreset _upscale = ShaderManager.instance.defaultUpscale;
  AsciiMode _ascii = ShaderManager.instance.defaultAscii;
  late int _episodeIndex = widget.initialEpisodeIndex;
  late String _quality = widget.initialQuality;
  late String _activeSource = widget.source;
  BoxFit _fit = BoxFit.contain;
  bool _landscapeMode = _isMobilePlatform;
  String? _playbackError;

  bool _restoredPosition = false;
  Duration? _pendingRestorePosition;
  Timer? _progressTimer;
  StreamSubscription<Duration>? _durSub;
  StreamSubscription<bool>? _completedSub;
  StreamSubscription<VideoParams>? _videoParamsSub;
  StreamSubscription<String>? _errorSub;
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

  String get _displayTitle => widget.releaseTitle ?? widget.title;

  String get _displaySubtitle {
    final ep = _currentEpisode;
    if (ep == null) return '';
    return 'Серия ${ep.ordinalLabel} • ${ep.displayTitle}';
  }

  @override
  void initState() {
    super.initState();
    if (_isMobilePlatform) {
      _applyMobileSystemUi(landscape: true);
    }
    _initPlayback();
  }

  Future<void> _applyMobileSystemUi({required bool landscape}) async {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    await SystemChrome.setPreferredOrientations(
      landscape
          ? const [
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ]
          : const [
              DeviceOrientation.portraitUp,
              DeviceOrientation.portraitDown,
            ],
    );
  }

  Future<void> _restoreSystemUi() async {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
  }

  Future<void> _toggleMobileOrientation() async {
    if (!_isMobilePlatform) return;
    final next = !_landscapeMode;
    setState(() => _landscapeMode = next);
    await _applyMobileSystemUi(landscape: next);
  }

  Future<void> _initPlayback() async {
    // Wait until native/Android VideoController finishes creating its output
    // surface & mpv properties before applying shaders or opening media.
    await _controller.platform.future;
    if (_disposed || !mounted) return;

    await ShaderManager.instance.applyToPlayer(
      _player,
      upscale: _upscale,
      ascii: _ascii,
    );
    if (_disposed || !mounted) return;

    _durSub = _player.stream.duration.listen((dur) {
      if (_disposed || !mounted) return;
      if (_playbackError != null && dur > Duration.zero) {
        setState(() => _playbackError = null);
      }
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

    _errorSub = _player.stream.error.listen((msg) {
      if (_disposed || !mounted) return;
      final trimmed = msg.trim();
      if (trimmed.isNotEmpty) {
        setState(() => _playbackError = trimmed);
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
    if (_playbackError != null && mounted) {
      setState(() => _playbackError = null);
    }
    _restoredPosition = false;
    if (exactPosition != null) {
      _pendingRestorePosition = exactPosition;
    } else {
      final saved = await LibraryService.instance.getProgress(_activeProgressKey);
      if (_disposed || !mounted) return;
      _pendingRestorePosition =
          saved != null ? Duration(milliseconds: saved.positionMs) : null;
    }

    if (_currentEpisode != null) {
      final epLabel = _currentEpisode!.ordinalLabel;
      await LibraryService.instance.addRecentStream(
        '$_displayTitle • Серия $epLabel',
        _activeSource,
      );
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

  Future<String?> _selectQuality(String target) async {
    if (_disposed || !mounted || _switchingMedia) return null;
    final ep = _currentEpisode;
    if (ep == null) return null;
    final resolved = ep.resolveStream(target);
    if (resolved == null) return null;
    if (resolved.url == _activeSource && resolved.quality == _quality) {
      return _quality;
    }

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

  Future<String?> _cycleQuality() async {
    final ep = _currentEpisode;
    if (ep == null) return null;
    final available = ep.availableQualities;
    if (available.length <= 1) return _quality;
    final idx = available.indexOf(_quality);
    final next = available[(idx + 1) % available.length];
    return _selectQuality(next);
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

    final desiredFactor = _upscale == UpscalePreset.eco ? 1.5 : 2.0;
    final maxW = _upscale == UpscalePreset.eco ? 2880.0 : 3840.0;
    final maxH = _upscale == UpscalePreset.eco ? 1620.0 : 2160.0;
    final scale = [desiredFactor, maxW / _videoW, maxH / _videoH].reduce(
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

  Future<void> _setShaders({UpscalePreset? upscale, AsciiMode? ascii}) async {
    if (_disposed || !mounted) return;
    final nextUpscale = upscale ?? _upscale;
    var nextAscii = ascii ?? _ascii;
    if (upscale != null &&
        upscale != UpscalePreset.off &&
        ascii == null &&
        _ascii != AsciiMode.off) {
      nextAscii = AsciiMode.off;
    }

    setState(() {
      _upscale = nextUpscale;
      _ascii = nextAscii;
    });
    await _syncRenderResolution();
    if (_disposed || !mounted) return;
    await ShaderManager.instance.applyToPlayer(
      _player,
      upscale: _upscale,
      ascii: _ascii,
    );
  }

  void _toggleFit() {
    setState(() {
      _fit = _fit == BoxFit.contain ? BoxFit.cover : BoxFit.contain;
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _progressTimer?.cancel();
    _durSub?.cancel();
    _completedSub?.cancel();
    _videoParamsSub?.cancel();
    _errorSub?.cancel();
    if (_isMobilePlatform) {
      _restoreSystemUi();
    }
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
      backgroundColor: Colors.black,
      body: Video(
        controller: _controller,
        fill: Colors.black,
        fit: _fit,
        controls: (videoState) => _ExpressivePlayerHud(
          videoState: videoState,
          player: _player,
          title: _displayTitle,
          subtitle: _displaySubtitle,
          upscale: _upscale,
          ascii: _ascii,
          fit: _fit,
          landscapeMode: _landscapeMode,
          playbackError: _playbackError,
          episodes: widget.episodes,
          episodeIndex: _episodeIndex,
          quality: _currentEpisode != null ? _quality : null,
          onSelectEpisode: _switchEpisode,
          onSelectQuality: _currentEpisode != null ? _selectQuality : null,
          onCycleQuality: _currentEpisode != null ? _cycleQuality : null,
          onSetShaders: _setShaders,
          onToggleFit: _toggleFit,
          onToggleOrientation:
              _isMobilePlatform ? _toggleMobileOrientation : null,
          onRetry: () => _openCurrentMedia(exactPosition: _player.state.position),
          onExit: () => Navigator.of(context).maybePop(),
        ),
      ),
    );
  }
}

enum _VerticalGestureKind { brightness, volume }

class _ExpressivePlayerHud extends StatefulWidget {
  final VideoState videoState;
  final Player player;
  final String title;
  final String subtitle;
  final UpscalePreset upscale;
  final AsciiMode ascii;
  final BoxFit fit;
  final bool landscapeMode;
  final String? playbackError;
  final List<CatalogEpisode>? episodes;
  final int episodeIndex;
  final String? quality;
  final Future<void> Function(int index) onSelectEpisode;
  final Future<String?> Function(String q)? onSelectQuality;
  final Future<String?> Function()? onCycleQuality;
  final Future<void> Function({UpscalePreset? upscale, AsciiMode? ascii})
      onSetShaders;
  final VoidCallback onToggleFit;
  final Future<void> Function()? onToggleOrientation;
  final Future<void> Function() onRetry;
  final VoidCallback onExit;

  const _ExpressivePlayerHud({
    required this.videoState,
    required this.player,
    required this.title,
    required this.subtitle,
    required this.upscale,
    required this.ascii,
    required this.fit,
    required this.landscapeMode,
    required this.playbackError,
    required this.episodes,
    required this.episodeIndex,
    required this.quality,
    required this.onSelectEpisode,
    required this.onSelectQuality,
    required this.onCycleQuality,
    required this.onSetShaders,
    required this.onToggleFit,
    required this.onToggleOrientation,
    required this.onRetry,
    required this.onExit,
  });

  @override
  State<_ExpressivePlayerHud> createState() => _ExpressivePlayerHudState();
}

class _ExpressivePlayerHudState extends State<_ExpressivePlayerHud> {
  final FocusNode _focusNode = FocusNode();
  bool _visible = true;
  bool _locked = false;
  bool _showVolumeSlider = false;
  Timer? _hideTimer;
  String? _toastText;
  Timer? _toastTimer;
  int? _seekBurstSide;
  Timer? _seekBurstTimer;

  // Interactive gesture feedback states
  double? _dragSeconds;
  double? _swipeSeekStartSec;
  double? _swipeSeekTargetSec;
  double _brightness = 1.0; // Software dimmer 0.35..1.0 for night viewing
  _VerticalGestureKind? _activeVerticalKind;
  double _activeVerticalValue = 1.0;

  @override
  void initState() {
    super.initState();
    _restartHideTimer();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _toastTimer?.cancel();
    _seekBurstTimer?.cancel();
    _focusNode.dispose();
    super.dispose();
  }

  void _restartHideTimer() {
    _hideTimer?.cancel();
    if (!_visible) setState(() => _visible = true);
    _hideTimer = Timer(const Duration(seconds: 3, milliseconds: 500), () {
      if (mounted && widget.player.state.playing && _dragSeconds == null) {
        setState(() {
          _visible = false;
          _showVolumeSlider = false;
        });
      }
    });
  }

  void _showToast(String msg) {
    _toastTimer?.cancel();
    setState(() => _toastText = msg);
    _toastTimer = Timer(const Duration(milliseconds: 1450), () {
      if (mounted) setState(() => _toastText = null);
    });
  }

  void _triggerSeekBurst(int side) {
    _seekBurstTimer?.cancel();
    setState(() => _seekBurstSide = side);
    _seekBurstTimer = Timer(const Duration(milliseconds: 520), () {
      if (mounted) setState(() => _seekBurstSide = null);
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
      _showToast('Опенинг пропущен');
      _restartHideTimer();
      return;
    }
    if (ep != null &&
        ep.hasEndingRange &&
        posSec >= ep.endingStart! &&
        posSec < ep.endingStop! - 1 &&
        _hasNextEpisode) {
      await widget.onSelectEpisode(widget.episodeIndex + 1);
      _showToast('Следующая серия');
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
    _triggerSeekBurst(delta.isNegative ? -1 : 1);
    _showToast(
      delta.isNegative ? '${delta.inSeconds} сек' : '+${delta.inSeconds} сек',
    );
    _restartHideTimer();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final isFullscreen = widget.videoState.isFullscreen();

    if (_locked) {
      if (key == LogicalKeyboardKey.escape && isFullscreen) {
        widget.videoState.exitFullscreen();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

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
      final next = widget.ascii.next();
      widget.onSetShaders(ascii: next).then((_) {
        if (mounted) _showToast('Режим: ${next.shortLabel}');
      });
      _restartHideTimer();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyU) {
      final next = widget.upscale.next();
      widget.onSetShaders(upscale: next).then((_) {
        if (mounted) _showToast('Anime4K: ${next.shortLabel}');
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
        if (mounted && label != null) _showToast('Качество: $label');
      });
      _restartHideTimer();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyN && _hasNextEpisode) {
      widget.onSelectEpisode(widget.episodeIndex + 1).then((_) {
        if (mounted) _showToast('Следующая серия');
      });
      _restartHideTimer();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyP && _hasPrevEpisode) {
      widget.onSelectEpisode(widget.episodeIndex - 1).then((_) {
        if (mounted) _showToast('Предыдущая серия');
      });
      _restartHideTimer();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyF && !_isMobilePlatform) {
      widget.videoState.toggleFullscreen();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyM) {
      final currentVol = widget.player.state.volume;
      widget.player.setVolume(currentVol > 0 ? 0 : 100);
      _showToast(currentVol > 0 ? 'Звук выкл' : 'Звук 100%');
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && isFullscreen) {
      widget.videoState.exitFullscreen();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final isFullscreen = widget.videoState.isFullscreen();
    final size = MediaQuery.of(context).size;
    final compact = size.width < 680 || _isMobilePlatform;
    final narrow = size.width < 430;

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _onKey,
      child: MouseRegion(
        onHover: (_) {
          if (!_isMobilePlatform) _restartHideTimer();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Software brightness dimmer for mobile night viewing
            if (_brightness < 0.99)
              IgnorePointer(
                child: Container(
                  color: Colors.black.withValues(
                    alpha: (1.0 - _brightness).clamp(0.0, 0.68),
                  ),
                ),
              ),

            // Gesture surface: tap, double tap left/right, swipe seek, vertical volume/brightness
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () {
                if (_visible) {
                  _hideTimer?.cancel();
                  setState(() {
                    _visible = false;
                    _showVolumeSlider = false;
                  });
                } else {
                  _restartHideTimer();
                }
              },
              onDoubleTapDown: (details) {
                if (_locked) return;
                final dx = details.localPosition.dx;
                if (dx < size.width * 0.34) {
                  _seekBy(const Duration(seconds: -10));
                } else if (dx > size.width * 0.66) {
                  _seekBy(const Duration(seconds: 10));
                } else {
                  widget.player.playOrPause();
                  _restartHideTimer();
                }
              },
              onHorizontalDragStart: (d) {
                if (_locked || widget.player.state.duration.inSeconds <= 0) {
                  return;
                }
                final cur = widget.player.state.position.inMilliseconds / 1000.0;
                setState(() {
                  _swipeSeekStartSec = cur;
                  _swipeSeekTargetSec = cur;
                });
              },
              onHorizontalDragUpdate: (d) {
                if (_locked || _swipeSeekStartSec == null) return;
                final durSec =
                    widget.player.state.duration.inMilliseconds / 1000.0;
                if (durSec <= 0) return;
                final deltaSec = (d.delta.dx / size.width) * 140.0;
                setState(() {
                  _swipeSeekTargetSec =
                      ((_swipeSeekTargetSec ?? _swipeSeekStartSec!) + deltaSec)
                          .clamp(0.0, durSec);
                });
              },
              onHorizontalDragEnd: (_) async {
                final target = _swipeSeekTargetSec;
                setState(() {
                  _swipeSeekStartSec = null;
                  _swipeSeekTargetSec = null;
                });
                if (target != null) {
                  await widget.player.seek(
                    Duration(milliseconds: (target * 1000).round()),
                  );
                }
              },
              onVerticalDragStart: (d) {
                if (_locked) return;
                final isRight = d.localPosition.dx > size.width * 0.5;
                setState(() {
                  _activeVerticalKind = isRight
                      ? _VerticalGestureKind.volume
                      : _VerticalGestureKind.brightness;
                  _activeVerticalValue = isRight
                      ? (widget.player.state.volume / 100.0).clamp(0.0, 1.0)
                      : _brightness;
                });
              },
              onVerticalDragUpdate: (d) {
                if (_locked || _activeVerticalKind == null) return;
                final delta = -d.delta.dy / (size.height * 0.55);
                if (_activeVerticalKind == _VerticalGestureKind.volume) {
                  final next = (_activeVerticalValue + delta).clamp(0.0, 1.0);
                  setState(() => _activeVerticalValue = next);
                  widget.player.setVolume(next * 100.0);
                } else {
                  final next = (_activeVerticalValue + delta).clamp(0.32, 1.0);
                  setState(() {
                    _activeVerticalValue = next;
                    _brightness = next;
                  });
                }
              },
              onVerticalDragEnd: (_) {
                setState(() => _activeVerticalKind = null);
              },
              child: const SizedBox.expand(),
            ),

            // Buffering Spinner
            if (widget.playbackError == null)
              StreamBuilder<bool>(
                stream: widget.player.stream.buffering,
                initialData: widget.player.state.buffering,
                builder: (context, snap) {
                  final buffering = snap.data ?? false;
                  return IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: buffering ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 220),
                      child: Center(
                        child: buffering
                            ? Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: compact ? 18 : 22,
                                  vertical: compact ? 14 : 18,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xCC09090D),
                                  borderRadius: BorderRadius.circular(26),
                                  border: Border.all(
                                    color: NothingColors.border,
                                  ),
                                ),
                                child: ExpressiveMorphLoader(
                                  size: compact ? 42 : 48,
                                  label: 'Буферизация...',
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                  );
                },
              ),

            // Stream error card so player never silently freezes
            if (widget.playbackError != null)
              Center(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 380),
                  margin: const EdgeInsets.all(20),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: const Color(0xEB101017),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: NothingColors.red),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        color: NothingColors.red,
                        size: 36,
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Не удалось воспроизвести поток',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.playbackError!,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12,
                          color: NothingColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          NothingPill(
                            label: 'Повторить',
                            icon: Icons.refresh_rounded,
                            active: true,
                            accentRed: true,
                            onTap: widget.onRetry,
                          ),
                          if (widget.quality != null &&
                              widget.onSelectQuality != null)
                            NothingPill(
                              label: 'Качество',
                              icon: Icons.hd_outlined,
                              onTap: () => _openQualitySheet(context),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

            // Left / Right double-tap seek flash
            if (_seekBurstSide != null)
              IgnorePointer(
                child: Align(
                  alignment: _seekBurstSide! < 0
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 24 : 44,
                    ),
                    child: _SeekBurstPill(seconds: _seekBurstSide! < 0 ? -10 : 10),
                  ),
                ),
              ),

            // Horizontal swipe scrub preview badge
            if (_swipeSeekTargetSec != null && _swipeSeekStartSec != null)
              IgnorePointer(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xE80E0E14),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: NothingColors.red),
                    ),
                    child: Builder(
                      builder: (context) {
                        final delta =
                            (_swipeSeekTargetSec! - _swipeSeekStartSec!).round();
                        final deltaLabel =
                            delta >= 0 ? '+$delta с' : '$delta с';
                        final posLabel = _fmt(Duration(
                          milliseconds: (_swipeSeekTargetSec! * 1000).round(),
                        ));
                        return Text(
                          '$posLabel  ($deltaLabel)',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: NothingColors.textPrimary,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),

            // Vertical gesture volume / brightness HUD
            if (_activeVerticalKind != null)
              IgnorePointer(
                child: Align(
                  alignment: _activeVerticalKind == _VerticalGestureKind.volume
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: _VerticalMeterPill(
                      icon: _activeVerticalKind == _VerticalGestureKind.volume
                          ? (_activeVerticalValue <= 0.02
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded)
                          : Icons.brightness_6_rounded,
                      label: _activeVerticalKind == _VerticalGestureKind.volume
                          ? '${(_activeVerticalValue * 100).round()}%'
                          : '${(((_activeVerticalValue - 0.32) / 0.68) * 100).round().clamp(1, 100)}%',
                      fraction: _activeVerticalKind ==
                              _VerticalGestureKind.volume
                          ? _activeVerticalValue
                          : ((_activeVerticalValue - 0.32) / 0.68)
                              .clamp(0.0, 1.0),
                    ),
                  ),
                ),
              ),

            // Main Unlocked HUD
            if (!_locked) ...[
              IgnorePointer(
                ignoring: !_visible,
                child: AnimatedOpacity(
                  opacity: _visible ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0xD8050508),
                          Color(0x14050508),
                          Color(0x20050508),
                          Color(0xEC050508),
                        ],
                        stops: [0.0, 0.28, 0.62, 1.0],
                      ),
                    ),
                    child: SafeArea(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          AnimatedSlide(
                            offset: _visible
                                ? Offset.zero
                                : const Offset(0, -0.18),
                            duration: const Duration(milliseconds: 240),
                            curve: Curves.easeOutCubic,
                            child: _buildTopBar(
                              context,
                              isFullscreen,
                              compact,
                              narrow,
                            ),
                          ),
                          _buildCenterTransport(context, compact, narrow),
                          AnimatedSlide(
                            offset: _visible
                                ? Offset.zero
                                : const Offset(0, 0.18),
                            duration: const Duration(milliseconds: 240),
                            curve: Curves.easeOutCubic,
                            child: _buildBottomDock(context, compact),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ] else ...[
              SafeArea(
                child: Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: AnimatedOpacity(
                      opacity: _visible ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 200),
                      child: IgnorePointer(
                        ignoring: !_visible,
                        child: NothingPill(
                          label: 'Разблокировать',
                          icon: Icons.lock_open_rounded,
                          active: true,
                          accentRed: true,
                          onTap: () {
                            setState(() => _locked = false);
                            _restartHideTimer();
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],

            // Status Toast
            if (_toastText != null)
              IgnorePointer(
                child: Align(
                  alignment: const Alignment(0, -0.58),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: Container(
                      key: ValueKey(_toastText),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xEC101016),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: NothingColors.red,
                          width: 1.2,
                        ),
                      ),
                      child: Text(
                        _toastText!,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: NothingColors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    bool isFullscreen,
    bool compact,
    bool narrow,
  ) {
    final btnSize = compact ? 36.0 : 42.0;
    final iconSize = compact ? 18.0 : 20.0;
    final gap = compact ? 6.0 : 8.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        compact ? 10 : 16,
        compact ? 6 : 12,
        compact ? 10 : 16,
        0,
      ),
      child: Row(
        children: [
          _GlassCircleButton(
            size: btnSize,
            iconSize: iconSize,
            icon: Icons.arrow_back_rounded,
            tooltip: 'Назад',
            onTap: () {
              if (isFullscreen && !_isMobilePlatform) {
                widget.videoState.exitFullscreen();
              } else {
                widget.onExit();
              }
            },
          ),
          SizedBox(width: compact ? 10 : 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 14 : 15.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                    color: NothingColors.textPrimary,
                  ),
                ),
                if (widget.subtitle.isNotEmpty)
                  Text(
                    widget.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 11 : 12,
                      fontWeight: FontWeight.w500,
                      color: NothingColors.textMuted,
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(width: gap),
          if (!narrow) ...[
            _GlassCircleButton(
              size: btnSize,
              iconSize: iconSize,
              icon: widget.fit == BoxFit.cover
                  ? Icons.fit_screen_rounded
                  : Icons.crop_free_rounded,
              tooltip:
                  widget.fit == BoxFit.cover ? 'Вписать' : 'На весь экран',
              onTap: () {
                widget.onToggleFit();
                _showToast(
                  widget.fit == BoxFit.cover
                      ? 'Кадр: Вписать'
                      : 'Кадр: Заполнить',
                );
                _restartHideTimer();
              },
            ),
            SizedBox(width: gap),
          ],
          if (widget.onToggleOrientation != null && !narrow) ...[
            _GlassCircleButton(
              size: btnSize,
              iconSize: iconSize,
              icon: Icons.screen_rotation_rounded,
              tooltip: 'Повернуть экран',
              onTap: () async {
                await widget.onToggleOrientation!();
                _restartHideTimer();
              },
            ),
            SizedBox(width: gap),
          ],
          if (!compact &&
              widget.episodes != null &&
              widget.episodes!.length > 1) ...[
            _GlassCircleButton(
              size: btnSize,
              iconSize: iconSize,
              icon: Icons.playlist_play_rounded,
              tooltip: 'Серии (${widget.episodes!.length})',
              onTap: () => _openEpisodesSheet(context),
            ),
            SizedBox(width: gap),
          ],
          _GlassCircleButton(
            size: btnSize,
            iconSize: iconSize,
            icon: Icons.subtitles_outlined,
            tooltip: 'Озвучка и субтитры',
            onTap: () => _openTrackSheet(context),
          ),
          SizedBox(width: gap),
          _GlassCircleButton(
            size: btnSize,
            iconSize: iconSize,
            icon: Icons.lock_outline_rounded,
            tooltip: 'Блокировка',
            onTap: () {
              setState(() => _locked = true);
              _restartHideTimer();
            },
          ),
          if (!_isMobilePlatform) ...[
            SizedBox(width: gap),
            _GlassCircleButton(
              size: btnSize,
              iconSize: iconSize,
              icon: isFullscreen
                  ? Icons.fullscreen_exit_rounded
                  : Icons.fullscreen_rounded,
              tooltip: 'Полный экран (F)',
              onTap: () => widget.videoState.toggleFullscreen(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCenterTransport(
    BuildContext context,
    bool compact,
    bool narrow,
  ) {
    final playSize = compact ? (narrow ? 56.0 : 62.0) : 72.0;
    final seekSize = compact ? (narrow ? 42.0 : 46.0) : 52.0;
    final epSize = compact ? 40.0 : 46.0;
    final gap = compact ? (narrow ? 10.0 : 14.0) : 22.0;

    return StreamBuilder<bool>(
      stream: widget.player.stream.playing,
      initialData: widget.player.state.playing,
      builder: (context, snap) {
        final playing = snap.data ?? false;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_hasPrevEpisode && !narrow) ...[
              _GlassCircleButton(
                size: epSize,
                iconSize: compact ? 22 : 24,
                icon: Icons.skip_previous_rounded,
                tooltip: 'Предыдущая серия (P)',
                onTap: () {
                  widget.onSelectEpisode(widget.episodeIndex - 1);
                  _restartHideTimer();
                },
              ),
              SizedBox(width: compact ? 8 : 12),
            ],
            _GlassCircleButton(
              size: seekSize,
              iconSize: compact ? 22 : 26,
              icon: Icons.replay_10_rounded,
              tooltip: '-10 сек',
              onTap: () => _seekBy(const Duration(seconds: -10)),
            ),
            SizedBox(width: gap),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () {
                  widget.player.playOrPause();
                  _restartHideTimer();
                },
                borderRadius: BorderRadius.circular(
                  playing ? (playSize * 0.31) : (playSize * 0.5),
                ),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutBack,
                  width: playSize,
                  height: playSize,
                  decoration: BoxDecoration(
                    color: playing
                        ? NothingColors.textPrimary
                        : NothingColors.red,
                    borderRadius: BorderRadius.circular(
                      playing ? (playSize * 0.31) : (playSize * 0.5),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: (playing ? Colors.white : NothingColors.red)
                            .withValues(alpha: 0.34),
                        blurRadius: 22,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: Icon(
                    playing
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: playSize * 0.54,
                    color: playing ? Colors.black : Colors.white,
                  ),
                ),
              ),
            ),
            SizedBox(width: gap),
            _GlassCircleButton(
              size: seekSize,
              iconSize: compact ? 22 : 26,
              icon: Icons.forward_10_rounded,
              tooltip: '+10 сек',
              onTap: () => _seekBy(const Duration(seconds: 10)),
            ),
            if (_hasNextEpisode && !narrow) ...[
              SizedBox(width: compact ? 8 : 12),
              _GlassCircleButton(
                size: epSize,
                iconSize: compact ? 22 : 24,
                icon: Icons.skip_next_rounded,
                tooltip: 'Следующая серия (N)',
                onTap: () {
                  widget.onSelectEpisode(widget.episodeIndex + 1);
                  _restartHideTimer();
                },
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildBottomDock(BuildContext context, bool compact) {
    final ep = _currentEpisode;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        compact ? 12 : 18,
        0,
        compact ? 12 : 18,
        compact ? 8 : 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          StreamBuilder<Duration>(
            stream: widget.player.stream.position,
            initialData: widget.player.state.position,
            builder: (context, posSnap) {
              return StreamBuilder<Duration>(
                stream: widget.player.stream.duration,
                initialData: widget.player.state.duration,
                builder: (context, durSnap) {
                  return StreamBuilder<Duration>(
                    stream: widget.player.stream.buffer,
                    initialData: widget.player.state.buffer,
                    builder: (context, bufSnap) {
                      return StreamBuilder<bool>(
                        stream: widget.player.stream.playing,
                        initialData: widget.player.state.playing,
                        builder: (context, playSnap) {
                          final pos = posSnap.data ?? Duration.zero;
                          final dur = durSnap.data ?? Duration.zero;
                          final buf = bufSnap.data ?? Duration.zero;
                          final playing = playSnap.data ?? false;
                          final maxSec = dur.inMilliseconds > 0
                              ? dur.inMilliseconds / 1000.0
                              : 1.0;
                          final curSec = (_dragSeconds ??
                                  _swipeSeekTargetSec ??
                                  (pos.inMilliseconds / 1000.0))
                              .clamp(0.0, maxSec);
                          final bufSec =
                              (buf.inMilliseconds / 1000.0).clamp(0.0, maxSec);

                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ExpressiveWavySeekBar(
                                value: curSec,
                                max: maxSec,
                                buffered: bufSec,
                                isPlaying: playing,
                                markerStart: ep?.hasOpeningRange == true
                                    ? ep!.openingStart!.toDouble()
                                    : null,
                                markerEnd: ep?.hasOpeningRange == true
                                    ? ep!.openingStop!.toDouble()
                                    : null,
                                tooltipFormatter: (sec) => _fmt(
                                  Duration(milliseconds: (sec * 1000).round()),
                                ),
                                onChangeStart: (v) {
                                  _restartHideTimer();
                                  setState(() => _dragSeconds = v);
                                },
                                onChanged: (v) {
                                  _restartHideTimer();
                                  setState(() => _dragSeconds = v);
                                },
                                onChangeEnd: (v) async {
                                  await widget.player.seek(
                                    Duration(milliseconds: (v * 1000).round()),
                                  );
                                  if (mounted) {
                                    setState(() => _dragSeconds = null);
                                  }
                                },
                              ),
                              Row(
                                children: [
                                  Text(
                                    _fmt(Duration(
                                      milliseconds: (curSec * 1000).round(),
                                    )),
                                    style: TextStyle(
                                      fontSize: compact ? 11.5 : 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: NothingColors.textPrimary,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  const Text(
                                    ' / ',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: NothingColors.textMuted,
                                    ),
                                  ),
                                  Text(
                                    _fmt(dur),
                                    style: TextStyle(
                                      fontSize: compact ? 11.5 : 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: NothingColors.textMuted,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  const Spacer(),
                                  _buildSmartSkipPill(pos.inSeconds),
                                ],
                              ),
                            ],
                          );
                        },
                      );
                    },
                  );
                },
              );
            },
          ),
          SizedBox(height: compact ? 6 : 10),
          Row(
            children: [
              if (!_isMobilePlatform) ...[
                StreamBuilder<double>(
                  stream: widget.player.stream.volume,
                  initialData: widget.player.state.volume,
                  builder: (context, volSnap) {
                    final vol = (volSnap.data ?? 100.0).clamp(0.0, 100.0);
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _GlassCircleButton(
                          size: 38,
                          iconSize: 19,
                          icon: vol <= 0.1
                              ? Icons.volume_off_rounded
                              : (vol < 50
                                  ? Icons.volume_down_rounded
                                  : Icons.volume_up_rounded),
                          tooltip: 'Громкость',
                          onTap: () {
                            setState(
                              () => _showVolumeSlider = !_showVolumeSlider,
                            );
                            _restartHideTimer();
                          },
                        ),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          width: _showVolumeSlider ? 120 : 0,
                          child: _showVolumeSlider
                              ? Slider(
                                  value: vol,
                                  min: 0,
                                  max: 100,
                                  onChanged: (v) {
                                    _restartHideTimer();
                                    widget.player.setVolume(v);
                                  },
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    );
                  },
                ),
                const Spacer(),
              ],
              Expanded(
                flex: _isMobilePlatform ? 1 : 0,
                child: Align(
                  alignment: _isMobilePlatform
                      ? Alignment.center
                      : Alignment.centerRight,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (compact &&
                            widget.episodes != null &&
                            widget.episodes!.length > 1) ...[
                          NothingPill(
                            label: 'Серии',
                            icon: Icons.playlist_play_rounded,
                            onTap: () => _openEpisodesSheet(context),
                          ),
                          const SizedBox(width: 8),
                        ],
                        if (widget.quality != null &&
                            widget.onSelectQuality != null) ...[
                          NothingPill(
                            label: widget.quality!,
                            icon: Icons.hd_outlined,
                            active: widget.quality == '1080P' ||
                                widget.quality == '720P',
                            onTap: () => _openQualitySheet(context),
                          ),
                          const SizedBox(width: 8),
                        ],
                        NothingPill(
                          label: widget.ascii != AsciiMode.off
                              ? widget.ascii.shortLabel
                              : 'GPU: ${widget.upscale.shortLabel}',
                          icon: widget.ascii != AsciiMode.off
                              ? Icons.terminal_rounded
                              : Icons.auto_awesome_rounded,
                          active: widget.ascii != AsciiMode.off ||
                              widget.upscale != UpscalePreset.off,
                          accentRed: widget.ascii != AsciiMode.off ||
                              widget.upscale == UpscalePreset.ultra,
                          onTap: () => _openShaderSheet(context),
                        ),
                        const SizedBox(width: 8),
                        _buildSpeedPill(),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSmartSkipPill(int posSec) {
    final ep = _currentEpisode;
    if (ep != null &&
        ep.hasOpeningRange &&
        posSec >= ep.openingStart! &&
        posSec < ep.openingStop! - 1) {
      return NothingPill(
        label: 'Пропустить OP',
        icon: Icons.fast_forward_rounded,
        active: true,
        accentRed: true,
        onTap: _skipOpOrDefault,
      );
    }
    if (ep != null &&
        ep.hasEndingRange &&
        posSec >= ep.endingStart! &&
        posSec < ep.endingStop! - 1 &&
        _hasNextEpisode) {
      return NothingPill(
        label: 'Следующая серия',
        icon: Icons.skip_next_rounded,
        active: true,
        accentRed: true,
        onTap: _skipOpOrDefault,
      );
    }
    return NothingPill(
      label: '+85с',
      icon: Icons.fast_forward_rounded,
      onTap: () => _seekBy(const Duration(seconds: 85)),
    );
  }

  Widget _buildSpeedPill() {
    return StreamBuilder<double>(
      stream: widget.player.stream.rate,
      initialData: widget.player.state.rate,
      builder: (context, snap) {
        final rate = snap.data ?? 1.0;
        const rates = [0.75, 1.0, 1.25, 1.5, 2.0];
        return NothingPill(
          label:
              '${rate.toStringAsFixed(rate == rate.roundToDouble() ? 0 : 2)}x',
          icon: Icons.speed_rounded,
          active: (rate - 1.0).abs() > 0.05,
          onTap: () {
            final idx = rates.indexWhere((r) => (r - rate).abs() < 0.05);
            final next = rates[(idx + 1) % rates.length];
            widget.player.setRate(next);
            _showToast('Скорость: ${next}x');
            _restartHideTimer();
          },
        );
      },
    );
  }

  void _openQualitySheet(BuildContext context) {
    final ep = _currentEpisode;
    final qualities = ep?.availableQualities ?? const <String>[];
    if (qualities.isEmpty || widget.onSelectQuality == null) return;
    _hideTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.85,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
            children: [
              const Text(
                'Качество потока',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 14),
              for (final q in qualities)
                _ExpressiveSheetTile(
                  title: q,
                  subtitle: q == '1080P'
                      ? 'Full HD (рекомендуется)'
                      : (q == '720P' ? 'HD' : 'SD — экономия трафика'),
                  selected: q == widget.quality,
                  onTap: () async {
                    Navigator.pop(ctx);
                    final chosen = await widget.onSelectQuality!(q);
                    if (mounted && chosen != null) {
                      _showToast('Качество: $chosen');
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    ).whenComplete(_restartHideTimer);
  }

  void _openShaderSheet(BuildContext context) {
    _hideTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.85,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
            children: [
              const Text(
                'Улучшение картинки (GPU)',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              const Text(
                'Anime4K Upscaler',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: NothingColors.textMuted,
                ),
              ),
              const SizedBox(height: 8),
              for (final preset in UpscalePreset.values)
                _ExpressiveSheetTile(
                  title: preset.shortLabel,
                  subtitle: preset.description,
                  selected: widget.ascii == AsciiMode.off &&
                      widget.upscale == preset,
                  onTap: () async {
                    Navigator.pop(ctx);
                    await widget.onSetShaders(
                      upscale: preset,
                      ascii: AsciiMode.off,
                    );
                    if (mounted) _showToast('Anime4K: ${preset.shortLabel}');
                  },
                ),
              const SizedBox(height: 14),
              const Text(
                'ASCII-эффект',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: NothingColors.textMuted,
                ),
              ),
              const SizedBox(height: 8),
              for (final mode in AsciiMode.values)
                _ExpressiveSheetTile(
                  title: mode.shortLabel,
                  subtitle: mode.description,
                  selected: widget.ascii == mode,
                  onTap: () async {
                    Navigator.pop(ctx);
                    await widget.onSetShaders(ascii: mode);
                    if (mounted) _showToast('Режим: ${mode.shortLabel}');
                  },
                ),
            ],
          ),
        ),
      ),
    ).whenComplete(_restartHideTimer);
  }

  void _openEpisodesSheet(BuildContext context) {
    final eps = widget.episodes;
    if (eps == null || eps.isEmpty) return;
    _hideTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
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

  void _openTrackSheet(BuildContext context) {
    _hideTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _TrackPickerSheet(player: widget.player),
    ).whenComplete(_restartHideTimer);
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

class _GlassCircleButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double size;
  final double iconSize;

  const _GlassCircleButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.size = 42,
    this.iconSize = 20,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(size / 2),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(size / 2),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: const Color(0x7814141C),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                child: Icon(
                  icon,
                  size: iconSize,
                  color: NothingColors.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VerticalMeterPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final double fraction;

  const _VerticalMeterPill({
    required this.icon,
    required this.label,
    required this.fraction,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 54,
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: const Color(0xDD101017),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: NothingColors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: NothingColors.textPrimary),
          const SizedBox(height: 8),
          SizedBox(
            height: 92,
            width: 6,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: RotatedBox(
                quarterTurns: 3,
                child: LinearProgressIndicator(
                  // ignore: deprecated_member_use
                  year2023: false,
                  value: fraction,
                  backgroundColor: NothingColors.border,
                  color: NothingColors.red,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: NothingColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SeekBurstPill extends StatelessWidget {
  final int seconds;

  const _SeekBurstPill({required this.seconds});

  @override
  Widget build(BuildContext context) {
    final neg = seconds < 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xBB101018),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: NothingColors.red.withValues(alpha: 0.8)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            neg ? Icons.fast_rewind_rounded : Icons.fast_forward_rounded,
            color: NothingColors.textPrimary,
            size: 22,
          ),
          const SizedBox(width: 8),
          Text(
            neg ? '$seconds с' : '+$seconds с',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: NothingColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpressiveSheetTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _ExpressiveSheetTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: selected ? NothingColors.containerTonal : NothingColors.card,
        borderRadius: BorderRadius.circular(selected ? 20 : 14),
        border: Border.all(
          color: selected ? NothingColors.red : NothingColors.border,
        ),
      ),
      child: ListTile(
        dense: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(selected ? 20 : 14),
        ),
        title: Text(
          title,
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(fontSize: 11.5, color: NothingColors.textMuted),
        ),
        trailing: NothingStatusLed(
          active: selected,
          color: selected ? NothingColors.red : NothingColors.border,
        ),
        onTap: onTap,
      ),
    );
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

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
          child: ListView(
            shrinkWrap: true,
            children: [
              const Text(
                'Аудиодорожки',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              for (final a in tracks.audio)
                _ExpressiveSheetTile(
                  title: a.title ?? a.id,
                  subtitle:
                      a.language != null ? 'Язык: ${a.language}' : 'Дорожка',
                  selected: a.id == currentAudio.id,
                  onTap: () {
                    player.setAudioTrack(a);
                    Navigator.pop(context);
                  },
                ),
              const SizedBox(height: 10),
              const Text(
                'Субтитры',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              for (final s in tracks.subtitle)
                _ExpressiveSheetTile(
                  title: s.title ?? s.id,
                  subtitle:
                      s.language != null ? 'Язык: ${s.language}' : 'Субтитры',
                  selected: s.id == currentSub.id,
                  onTap: () {
                    player.setSubtitleTrack(s);
                    Navigator.pop(context);
                  },
                ),
            ],
          ),
        ),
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
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Серии (${episodes.length})',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: episodes.length,
                  itemBuilder: (ctx, i) {
                    final ep = episodes[i];
                    final selected = i == currentIndex;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: selected
                            ? NothingColors.containerTonal
                            : NothingColors.card,
                        borderRadius: BorderRadius.circular(selected ? 18 : 14),
                        border: Border.all(
                          color: selected
                              ? NothingColors.red
                              : NothingColors.border,
                        ),
                      ),
                      child: ListTile(
                        dense: true,
                        enabled: ep.hasStream,
                        leading: Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: selected
                                ? NothingColors.red
                                : NothingColors.surface,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            ep.ordinalLabel,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: selected
                                  ? Colors.white
                                  : NothingColors.textPrimary,
                            ),
                          ),
                        ),
                        title: Text(
                          ep.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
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
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: NothingColors.textMuted,
                          ),
                        ),
                        onTap: ep.hasStream ? () => onSelect(i) : null,
                      ),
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
