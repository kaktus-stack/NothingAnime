import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum UpscalePreset {
  off('OFF', 'Native video output without upscaling'),
  eco('ECO', 'Anime4K CNN-S (1.5x GPU) — sharp lines, mobile battery friendly'),
  balanced(
    'BALANCED',
    'Anime4K CNN-M (2x GPU) — sharp lines & de-ringing on GPU',
  ),
  ultra('ULTRA', 'Anime4K CNN-L + Mode A+A (2x GPU) — maximum GPU clarity');

  final String shortLabel;
  final String description;
  const UpscalePreset(this.shortLabel, this.description);

  UpscalePreset next() {
    final values = UpscalePreset.values;
    return values[(index + 1) % values.length];
  }
}

enum AsciiMode {
  off('OFF', 'Standard video rendering'),
  nothingMono('ASCII MONO', 'Nothing OS monochrome + crimson highlights'),
  color('ASCII COLOR', 'Vibrant full-color 5x5 bitmap ASCII');

  final String shortLabel;
  final String description;
  const AsciiMode(this.shortLabel, this.description);

  AsciiMode next() {
    final values = AsciiMode.values;
    return values[(index + 1) % values.length];
  }
}

class ShaderManager {
  ShaderManager._();
  static final ShaderManager instance = ShaderManager._();

  static const _prefUpscaleKey = 'default_upscale_preset';
  static const _prefAsciiKey = 'default_ascii_mode';

  static const _assetShaders = <String>[
    'assets/shaders/ascii_nothing.glsl',
    'assets/shaders/ascii_color.glsl',
    'assets/shaders/anime4k/Anime4K_Clamp_Highlights.glsl',
    'assets/shaders/anime4k/Anime4K_Restore_CNN_S.glsl',
    'assets/shaders/anime4k/Anime4K_Restore_CNN_M.glsl',
    'assets/shaders/anime4k/Anime4K_Restore_CNN_L.glsl',
    'assets/shaders/anime4k/Anime4K_Upscale_CNN_x2_S.glsl',
    'assets/shaders/anime4k/Anime4K_Upscale_CNN_x2_M.glsl',
    'assets/shaders/anime4k/Anime4K_AutoDownscalePre_x2.glsl',
  ];

  final Map<String, String> _extractedPaths = {};
  bool _initialized = false;
  Future<void> _applyQueue = Future.value();

  UpscalePreset defaultUpscale =
      !kIsWeb && (Platform.isAndroid || Platform.isIOS)
          ? UpscalePreset.off
          : UpscalePreset.balanced;
  AsciiMode defaultAscii = AsciiMode.off;

  Future<void> init() async {
    if (_initialized) return;

    final prefs = await SharedPreferences.getInstance();
    final savedUpscale = prefs.getString(_prefUpscaleKey);
    final savedAscii = prefs.getString(_prefAsciiKey);

    if (savedUpscale != null) {
      defaultUpscale = UpscalePreset.values.firstWhere(
        (e) => e.name == savedUpscale,
        orElse: () => defaultUpscale,
      );
    }
    if (savedAscii != null) {
      defaultAscii = AsciiMode.values.firstWhere(
        (e) => e.name == savedAscii,
        orElse: () => AsciiMode.off,
      );
    }

    if (!kIsWeb) {
      final supportDir = await getApplicationSupportDirectory();
      final shaderDir = Directory('${supportDir.path}/shaders');
      if (!await shaderDir.exists()) {
        await shaderDir.create(recursive: true);
      }

      for (final assetPath in _assetShaders) {
        final fileName = assetPath.split('/').last;
        final outFile = File('${shaderDir.path}/$fileName');
        final data = await rootBundle.load(assetPath);
        await outFile.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true,
        );
        _extractedPaths[fileName] = outFile.path;
      }
    }

    _initialized = true;
  }

  Future<void> saveDefaults({
    UpscalePreset? upscale,
    AsciiMode? ascii,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (upscale != null) {
      defaultUpscale = upscale;
      await prefs.setString(_prefUpscaleKey, upscale.name);
    }
    if (ascii != null) {
      defaultAscii = ascii;
      await prefs.setString(_prefAsciiKey, ascii.name);
    }
  }

  List<String> resolveShaderChain({
    required UpscalePreset upscale,
    required AsciiMode ascii,
  }) {
    if (ascii == AsciiMode.nothingMono) {
      final p = _extractedPaths['ascii_nothing.glsl'];
      return p == null ? [] : [p];
    }
    if (ascii == AsciiMode.color) {
      final p = _extractedPaths['ascii_color.glsl'];
      return p == null ? [] : [p];
    }

    final names = switch (upscale) {
      UpscalePreset.off => const <String>[],
      UpscalePreset.eco => const <String>[
          'Anime4K_Clamp_Highlights.glsl',
          'Anime4K_Restore_CNN_S.glsl',
          'Anime4K_Upscale_CNN_x2_S.glsl',
        ],
      UpscalePreset.balanced => const <String>[
          'Anime4K_Clamp_Highlights.glsl',
          'Anime4K_Restore_CNN_M.glsl',
          'Anime4K_Upscale_CNN_x2_M.glsl',
        ],
      UpscalePreset.ultra => const <String>[
          'Anime4K_Clamp_Highlights.glsl',
          'Anime4K_Restore_CNN_L.glsl',
          'Anime4K_Upscale_CNN_x2_M.glsl',
          'Anime4K_AutoDownscalePre_x2.glsl',
          'Anime4K_Restore_CNN_M.glsl',
        ],
    };

    return names
        .map((n) => _extractedPaths[n])
        .whereType<String>()
        .toList(growable: false);
  }

  /// Applies the selected GLSL shader chain and GPU decode/sync options to a
  /// running media_kit Player.
  Future<void> applyToPlayer(
    Player player, {
    required UpscalePreset upscale,
    required AsciiMode ascii,
  }) {
    _applyQueue = _applyQueue.then((_) async {
      await init();

      final platform = player.platform;
      if (platform is! NativePlayer) return;

      final chain = resolveShaderChain(upscale: upscale, ascii: ascii);
      final separator = Platform.isWindows ? ';' : ':';

      if (Platform.isAndroid) {
        // AndroidVideoController strictly sequences vo=null -> vo=gpu once the
        // Surface --wid pointer is attached; setting vo=gpu earlier crashes mpv.
        await platform.setProperty(
          'hwdec',
          chain.isNotEmpty ? 'auto-copy' : 'auto-safe',
        );
      } else if (!kIsWeb) {
        // Hardware decode to host/EGL-safe frames so GLSL shaders and
        // isolated EGL contexts never fall back to slow CPU decode or tear.
        await platform.setProperty('hwdec', 'auto-copy');
        await platform.setProperty('opengl-glfinish', 'yes');
        await platform.setProperty(
          'scale',
          chain.isNotEmpty ? 'ewa_lanczossharp' : 'spline36',
        );
        await platform.setProperty('cscale', 'spline36');
        await platform.setProperty('dscale', 'mitchell');
        await platform.setProperty('ytdl', 'no');
      }

      await platform.setProperty('glsl-shaders', chain.join(separator));
    }).catchError((_) {});

    return _applyQueue;
  }
}
