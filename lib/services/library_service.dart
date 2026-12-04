import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

class MediaEntry {
  final String title;
  final String source;
  final String? folderName;
  final bool isNetwork;

  const MediaEntry({
    required this.title,
    required this.source,
    this.folderName,
    this.isNetwork = false,
  });

  Map<String, dynamic> toJson() => {
        'title': title,
        'source': source,
        'folderName': folderName,
        'isNetwork': isNetwork,
      };

  factory MediaEntry.fromJson(Map<String, dynamic> json) => MediaEntry(
        title: json['title'] as String? ?? 'Untitled',
        source: json['source'] as String? ?? '',
        folderName: json['folderName'] as String?,
        isNetwork: json['isNetwork'] as bool? ?? false,
      );
}

class WatchProgress {
  final int positionMs;
  final int durationMs;

  const WatchProgress({required this.positionMs, required this.durationMs});

  double get ratio =>
      durationMs > 0 ? (positionMs / durationMs).clamp(0.0, 1.0) : 0.0;
}

class LibraryService {
  LibraryService._();
  static final LibraryService instance = LibraryService._();

  static const _foldersKey = 'library_folders';
  static const _streamsKey = 'recent_streams';
  static const _progressPrefix = 'progress_';

  static const _videoExtensions = <String>{
    '.mkv',
    '.mp4',
    '.webm',
    '.avi',
    '.mov',
    '.m4v',
    '.ts',
  };

  Future<List<String>> getFolders() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_foldersKey) ?? const [];
  }

  Future<void> addFolder(String path) async {
    final prefs = await SharedPreferences.getInstance();
    final current = List<String>.from(prefs.getStringList(_foldersKey) ?? []);
    if (!current.contains(path)) {
      current.add(path);
      await prefs.setStringList(_foldersKey, current);
    }
  }

  Future<void> removeFolder(String path) async {
    final prefs = await SharedPreferences.getInstance();
    final current = List<String>.from(prefs.getStringList(_foldersKey) ?? []);
    current.remove(path);
    await prefs.setStringList(_foldersKey, current);
  }

  Future<List<MediaEntry>> scanLocalEntries() async {
    final folders = await getFolders();
    final results = <MediaEntry>[];

    for (final folderPath in folders) {
      final dir = Directory(folderPath);
      if (!await dir.exists()) continue;

      final rootName = _baseName(folderPath);
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final lower = entity.path.toLowerCase();
        final dot = lower.lastIndexOf('.');
        if (dot == -1) continue;
        final ext = lower.substring(dot);
        if (!_videoExtensions.contains(ext)) continue;

        results.add(
          MediaEntry(
            title: _baseName(entity.path),
            source: entity.path,
            folderName: rootName,
          ),
        );
      }
    }

    results.sort((a, b) => _naturalCompare(a.title, b.title));
    return results;
  }

  Future<List<MediaEntry>> getRecentStreams() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_streamsKey) ?? const [];
    return raw
        .map((e) => MediaEntry.fromJson(jsonDecode(e) as Map<String, dynamic>))
        .where((e) => e.source.isNotEmpty)
        .toList(growable: false);
  }

  Future<void> addRecentStream(String title, String url) async {
    final prefs = await SharedPreferences.getInstance();
    final current = List<String>.from(prefs.getStringList(_streamsKey) ?? []);
    final entry = MediaEntry(
      title: title.trim().isEmpty ? url : title.trim(),
      source: url.trim(),
      folderName: 'STREAM',
      isNetwork: true,
    );

    current.removeWhere((item) {
      final decoded = jsonDecode(item) as Map<String, dynamic>;
      return decoded['source'] == entry.source;
    });
    current.insert(0, jsonEncode(entry.toJson()));
    if (current.length > 20) {
      current.removeRange(20, current.length);
    }
    await prefs.setStringList(_streamsKey, current);
  }

  Future<void> saveProgress(
    String source,
    Duration position,
    Duration duration,
  ) async {
    if (duration.inSeconds < 10) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '$_progressPrefix${source.hashCode}',
      jsonEncode({
        'pos': position.inMilliseconds,
        'dur': duration.inMilliseconds,
      }),
    );
  }

  Future<WatchProgress?> getProgress(String source) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_progressPrefix${source.hashCode}');
    if (raw == null) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return WatchProgress(
        positionMs: (map['pos'] as num).toInt(),
        durationMs: (map['dur'] as num).toInt(),
      );
    } catch (_) {
      return null;
    }
  }

  static String _baseName(String path) {
    final normalized = path.replaceAll('\\', '/');
    final parts = normalized.split('/').where((p) => p.isNotEmpty).toList();
    return parts.isEmpty ? path : parts.last;
  }

  static int _naturalCompare(String a, String b) {
    final reg = RegExp(r'(\d+|\D+)');
    final ma = reg.allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
    final mb = reg.allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();
    final len = ma.length < mb.length ? ma.length : mb.length;

    for (var i = 0; i < len; i++) {
      final na = int.tryParse(ma[i]);
      final nb = int.tryParse(mb[i]);
      final cmp = (na != null && nb != null)
          ? na.compareTo(nb)
          : ma[i].compareTo(mb[i]);
      if (cmp != 0) return cmp;
    }
    return ma.length.compareTo(mb.length);
  }
}
