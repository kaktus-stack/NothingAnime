import 'dart:convert';

import 'package:http/http.dart' as http;

import 'anime_models.dart';

class DreamCastService {
  DreamCastService._();
  static final DreamCastService instance = DreamCastService._();

  static const _baseUrl = 'https://dreamerscast.com';
  static const _headers = {
    'User-Agent':
        'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    'Accept': 'application/json, text/html;q=0.9, */*;q=0.8',
    'Accept-Language': 'ru-RU,ru;q=0.9,en;q=0.8',
  };

  Future<CatalogPageResult> fetchCatalog({
    String search = '',
    int page = 1,
    int limit = 16,
  }) async {
    final trimmed = search.trim();
    if (trimmed.isEmpty) {
      return _queryPage(search: '', page: page, limit: limit);
    }

    final variants = AnimeSearchQueryHelper.buildVariants(trimmed);
    for (final candidate in variants) {
      final res = await _queryPage(search: candidate, page: page, limit: limit);
      if (res.items.isNotEmpty) return res;
    }

    return CatalogPageResult(
      items: const [],
      currentPage: page,
      totalPages: page,
      total: 0,
    );
  }

  Future<CatalogPageResult> _queryPage({
    required String search,
    required int page,
    required int limit,
  }) async {
    final res = await http
        .post(
          Uri.parse('$_baseUrl/'),
          headers: {
            ..._headers,
            'X-Requested-With': 'XMLHttpRequest',
            'Referer': '$_baseUrl/',
          },
          body: {
            'pageSize': '$limit',
            'pageNumber': '$page',
            'search': search,
          },
        )
        .timeout(const Duration(seconds: 15));

    if (res.statusCode != 200) {
      throw Exception('Dream Cast API HTTP ${res.statusCode}');
    }

    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    return parseCatalogJson(decoded, page: page, pageSize: limit);
  }

  Future<CatalogRelease> fetchReleaseDetails(CatalogRelease preview) async {
    final relPath = preview.detailUrl;
    if (relPath == null || relPath.isEmpty) {
      return preview;
    }

    final url = relPath.startsWith('http') ? relPath : '$_baseUrl$relPath';
    final res = await http
        .get(
          Uri.parse(url),
          headers: {..._headers, 'Referer': '$_baseUrl/'},
        )
        .timeout(const Duration(seconds: 15));

    if (res.statusCode != 200) {
      throw Exception('Dream Cast HTTP ${res.statusCode}');
    }

    final html = utf8.decode(res.bodyBytes, allowMalformed: true);
    return parseReleaseHtml(html, preview);
  }

  static CatalogPageResult parseCatalogJson(
    dynamic decoded, {
    int page = 1,
    int pageSize = 16,
  }) {
    if (decoded is! Map<String, dynamic>) {
      return CatalogPageResult(
        items: const [],
        currentPage: page,
        totalPages: 1,
        total: 0,
      );
    }

    final count = (decoded['count'] as num?)?.toInt() ?? 0;
    final rawList = (decoded['releases'] as List<dynamic>? ?? const []);
    final items = rawList
        .whereType<Map<String, dynamic>>()
        .map(_parseItem)
        .whereType<CatalogRelease>()
        .toList(growable: false);

    final effectiveSize = rawList.isNotEmpty ? rawList.length : pageSize;
    final totalPages = count > 0
        ? ((count + effectiveSize - 1) ~/ effectiveSize).clamp(1, 500)
        : page;

    return CatalogPageResult(
      items: items,
      currentPage: page,
      totalPages: totalPages,
      total: count > 0 ? count : items.length,
    );
  }

  static CatalogRelease? _parseItem(Map<String, dynamic> m) {
    final id = (m['id'] as num?)?.toInt();
    final russian = (m['russian'] as String?)?.trim() ?? '';
    if (id == null || russian.isEmpty) return null;

    final original = (m['original'] as String?)?.trim();
    final rawImg = (m['image'] as String?)?.trim() ?? '';
    final image = rawImg.startsWith('//') ? 'https:$rawImg' : rawImg;
    final detailUrl = (m['url'] as String?)?.trim();
    final series = (m['series'] as num?)?.toInt() ?? 0;
    final currentSeries = (m['currentSeries'] as num?)?.toInt() ?? 0;
    final genresRaw = (m['genres'] as String?) ?? '';
    final genres = genresRaw
        .split(',')
        .map((g) => g.trim())
        .where((g) => g.isNotEmpty)
        .toList(growable: false);

    final epText = currentSeries > 0
        ? '$series / $currentSeries EP'
        : (series > 0 ? '$series EP' : null);

    return CatalogRelease(
      source: AnimeSource.dreamcast,
      id: id,
      mainTitle: russian,
      englishTitle:
          original != null && original.isNotEmpty && original != russian
              ? original
              : null,
      typeLabel: (m['type'] as String?)?.trim().toUpperCase(),
      year: (m['dateissue'] as num?)?.toInt(),
      seasonLabel: (m['season'] as String?)?.trim(),
      posterUrl: image.isNotEmpty ? image : null,
      posterPreviewUrl: image.isNotEmpty ? '$image?width=380' : null,
      episodesTotal: currentSeries > 0 ? currentSeries : null,
      episodesText: epText,
      isOngoing: currentSeries > 0 && series < currentSeries,
      genres: genres,
      detailUrl: detailUrl,
    );
  }

  static CatalogRelease parseReleaseHtml(String html, CatalogRelease preview) {
    String? desc = preview.description;
    final descMatch = RegExp(
      r'<div[^>]+class="[^"]*postDesc[^"]*"[^>]*>(.*?)</div>',
      dotAll: true,
    ).firstMatch(html);
    if (descMatch != null) {
      final clean = _cleanHtml(descMatch.group(1) ?? '');
      if (clean.isNotEmpty) desc = clean;
    } else {
      final ogDesc = RegExp(
        r'<meta[^>]+property="og:description"[^>]+content="([^"]*)"',
      ).firstMatch(html);
      if (ogDesc != null) {
        final clean = _cleanHtml(_decodeEntities(ogDesc.group(1) ?? ''));
        if (clean.isNotEmpty) desc = clean;
      }
    }

    final episodes = <CatalogEpisode>[];
    final playerMatch = RegExp(
      r'new\s+Playerjs\s*\(\s*"([^"]+)"\s*\)',
    ).firstMatch(html);
    if (playerMatch != null) {
      final payload = decodePlayerJsPayload(playerMatch.group(1)!);
      if (payload != null) {
        final decoded = jsonDecode(payload);
        if (decoded is Map<String, dynamic>) {
          final fileField = decoded['file'];
          if (fileField is List<dynamic>) {
            for (var i = 0; i < fileField.length; i++) {
              final ep = _parseEpisodeEntry(fileField[i], preview.id, i + 1);
              if (ep != null) episodes.add(ep);
            }
          } else if (fileField is String && fileField.isNotEmpty) {
            final streams = extractQualityStreams(fileField);
            if (streams.isNotEmpty) {
              episodes.add(
                CatalogEpisode(
                  id: 'dc_${preview.id}_1',
                  ordinal: 1,
                  displayTitle: preview.mainTitle,
                  streams: streams,
                ),
              );
            }
          }
        }
      }
    }

    return preview.copyWith(description: desc, episodes: episodes);
  }

  /// Decodes Dream Cast Playerjs `#2` obfuscated base64 strings by removing
  /// injected `//<salt>==` tokens before base64 decoding.
  static String? decodePlayerJsPayload(String raw) {
    var payload = raw.trim();
    if (payload.startsWith('#2')) {
      payload = payload.substring(2).replaceAll(
            RegExp(r'//[A-Za-z0-9+/]{64,120}?=='),
            '',
          );
    } else if (payload.startsWith('{')) {
      return payload;
    } else {
      return null;
    }

    final mod = payload.length % 4;
    if (mod != 0) {
      payload = payload.padRight(payload.length + (4 - mod), '=');
    }

    try {
      return utf8.decode(base64Decode(payload));
    } catch (_) {
      return null;
    }
  }

  static CatalogEpisode? _parseEpisodeEntry(
    dynamic raw,
    int releaseId,
    int fallbackIndex,
  ) {
    if (raw is! Map<String, dynamic>) return null;
    final fileStr = (raw['file'] as String?) ?? '';
    final streams = extractQualityStreams(fileStr);
    if (streams.isEmpty) return null;

    final title = (raw['title'] as String?)?.trim() ?? 'Серия $fallbackIndex';
    final numMatch = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(title);
    final ordinal =
        double.tryParse(numMatch?.group(1) ?? '') ?? fallbackIndex.toDouble();

    return CatalogEpisode(
      id: 'dc_${releaseId}_$fallbackIndex',
      ordinal: ordinal,
      displayTitle: title,
      streams: streams,
    );
  }

  /// Picks HLS `.m3u8` URL and exposes discrete 1080P/720P/480P variants
  /// when the URL uses Dream Cast's `,1080,720,low,` urlset convention.
  static Map<String, String> extractQualityStreams(String fileExpr) {
    final candidates = fileExpr
        .split(' or ')
        .map((s) => s.trim())
        .where((s) => s.startsWith('http'))
        .toList();
    if (candidates.isEmpty) return const {};

    final hls = candidates.firstWhere(
      (u) => u.contains('.m3u8'),
      orElse: () => candidates.first,
    );

    if (hls.contains(',1080,720,low,')) {
      return {
        '1080P': hls.replaceFirst(',1080,720,low,', ',1080,'),
        '720P': hls.replaceFirst(',1080,720,low,', ',720,'),
        '480P': hls.replaceFirst(',1080,720,low,', ',low,'),
      };
    }

    return {'1080P': hls};
  }

  static String _decodeEntities(String s) {
    return s
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&#x27;', "'")
        .replaceAll('&#039;', "'")
        .replaceAll('&nbsp;', ' ')
        .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
          final code = int.tryParse(m.group(1)!, radix: 16);
          return code != null ? String.fromCharCode(code) : m.group(0)!;
        })
        .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
          final code = int.tryParse(m.group(1)!);
          return code != null ? String.fromCharCode(code) : m.group(0)!;
        });
  }

  static String _cleanHtml(String html) {
    return _decodeEntities(
      html
          .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n\n')
          .replaceAll(RegExp(r'<[^>]+>'), ''),
    ).replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }
}
