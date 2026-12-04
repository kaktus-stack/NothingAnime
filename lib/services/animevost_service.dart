import 'dart:convert';

import 'package:http/http.dart' as http;

import 'anime_models.dart';

class AnimeVostService {
  AnimeVostService._();
  static final AnimeVostService instance = AnimeVostService._();

  static const _baseUrl = 'https://api.animevost.org/v1';
  static const _timeout = Duration(seconds: 15);

  Future<CatalogPageResult> fetchCatalog({
    String? search,
    int page = 1,
    int limit = 24,
  }) async {
    final trimmed = search?.trim() ?? '';
    if (trimmed.isNotEmpty) {
      return _searchWithVariants(trimmed);
    }

    final uri = Uri.parse('$_baseUrl/last').replace(
      queryParameters: {
        'page': '$page',
        'quantity': '$limit',
      },
    );

    final response = await http
        .get(uri, headers: const {'User-Agent': 'NothingAnime/1.0'})
        .timeout(_timeout);

    if (response.statusCode != 200) {
      throw Exception('AnimeVost HTTP ${response.statusCode}');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Unexpected AnimeVost response');
    }

    final items = _parseReleaseList(decoded['data']);
    final state = (decoded['state'] as Map<String, dynamic>?) ?? const {};
    final total = (state['count'] as num?)?.toInt() ?? items.length;
    final totalPages = limit > 0 ? ((total + limit - 1) ~/ limit).clamp(1, 9999) : 1;

    return CatalogPageResult(
      items: items,
      currentPage: page,
      totalPages: totalPages,
      total: total,
    );
  }

  Future<CatalogPageResult> _searchWithVariants(String query) async {
    final variants = AnimeSearchQueryHelper.buildVariants(query);
    final seenIds = <int>{};
    final collected = <CatalogRelease>[];

    for (final variant in variants) {
      final hits = await _postSearch(variant);
      for (final item in hits) {
        if (seenIds.add(item.id)) {
          collected.add(item);
        }
      }
      // Stop once an exact/alias query returns results.
      if (collected.isNotEmpty) break;
    }

    return CatalogPageResult(
      items: collected,
      currentPage: 1,
      totalPages: 1,
      total: collected.length,
    );
  }

  Future<List<CatalogRelease>> _postSearch(String nameQuery) async {
    final response = await http
        .post(
          Uri.parse('$_baseUrl/search'),
          headers: const {'User-Agent': 'NothingAnime/1.0'},
          body: {'name': nameQuery},
        )
        .timeout(_timeout);

    // AnimeVost API returns HTTP 404 when no matches exist for a search term.
    if (response.statusCode == 404) return const [];
    if (response.statusCode != 200) {
      throw Exception('AnimeVost search HTTP ${response.statusCode}');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) return const [];
    return _parseReleaseList(decoded['data']);
  }

  Future<List<CatalogEpisode>> fetchPlaylist(int releaseId) async {
    final response = await http
        .post(
          Uri.parse('$_baseUrl/playlist'),
          headers: const {'User-Agent': 'NothingAnime/1.0'},
          body: {'id': '$releaseId'},
        )
        .timeout(_timeout);

    if (response.statusCode == 404) return const [];
    if (response.statusCode != 200) {
      throw Exception('AnimeVost playlist HTTP ${response.statusCode}');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! List<dynamic>) return const [];

    final episodes = <CatalogEpisode>[];
    for (var i = 0; i < decoded.length; i++) {
      final raw = decoded[i];
      if (raw is! Map<String, dynamic>) continue;

      final name = (raw['name'] as String?)?.trim() ?? '${i + 1} серия';
      final hd = _cleanUrl(raw['hd'] as String?);
      final std = _cleanUrl(raw['std'] as String?);
      final streams = <String, String>{
        '720P': ?hd,
        '480P': ?std,
      };
      if (streams.isEmpty) continue;

      final ordinal = _extractOrdinal(name) ?? (i + 1).toDouble();
      final ordinalStr = ordinal == ordinal.roundToDouble()
          ? ordinal.toInt().toString().padLeft(2, '0')
          : ordinal.toString();

      episodes.add(
        CatalogEpisode(
          id: 'av_${releaseId}_${ordinal}_$i',
          ordinal: ordinal,
          displayTitle: 'EP $ordinalStr — $name',
          previewUrl: _cleanUrl(raw['preview'] as String?),
          streams: streams,
        ),
      );
    }

    episodes.sort((a, b) => a.ordinal.compareTo(b.ordinal));
    return episodes;
  }

  static List<CatalogRelease> _parseReleaseList(dynamic rawList) {
    if (rawList is! List<dynamic>) return const [];
    return rawList
        .whereType<Map<String, dynamic>>()
        .map(parseRelease)
        .toList(growable: false);
  }

  static CatalogRelease parseRelease(Map<String, dynamic> json) {
    final rawTitle = (json['title'] as String?)?.trim() ?? 'UNKNOWN RELEASE';
    final parsedTitle = _splitTitle(rawTitle);

    final rawDesc = (json['description'] as String?)
        ?.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .trim();

    final genreStr = (json['genre'] as String?) ?? '';
    final genres = genreStr
        .split(',')
        .map((g) => g.trim())
        .where((g) => g.isNotEmpty)
        .toList(growable: false);

    final previewUrl = _cleanUrl(json['urlImagePreview'] as String?);
    final year = int.tryParse((json['year'] ?? '').toString().trim());
    final epBracket = parsedTitle.bracket;
    final isOngoing =
        epBracket != null && (epBracket.contains('+') || epBracket.contains('серия'));

    return CatalogRelease(
      source: AnimeSource.animevost,
      id: (json['id'] as num).toInt(),
      mainTitle: parsedTitle.main,
      englishTitle: parsedTitle.english,
      typeLabel: (json['type'] as String?)?.trim(),
      year: year,
      posterUrl: previewUrl,
      posterPreviewUrl: previewUrl,
      episodesText: epBracket,
      isOngoing: isOngoing,
      description: rawDesc,
      genres: genres,
    );
  }

  static ({String main, String? english, String? bracket}) _splitTitle(
    String raw,
  ) {
    String working = raw.trim();
    final brackets = <String>[];
    final bracketRegex = RegExp(r'\[([^\]]+)\]');
    working = working.replaceAllMapped(bracketRegex, (m) {
      brackets.add(m.group(1)!.trim());
      return '';
    }).trim();

    final slashIdx = working.indexOf(' / ');
    if (slashIdx > 0) {
      final main = working.substring(0, slashIdx).trim();
      final eng = working.substring(slashIdx + 3).trim();
      return (
        main: main.isEmpty ? raw : main,
        english: eng.isEmpty ? null : eng,
        bracket: brackets.isEmpty ? null : brackets.first,
      );
    }

    return (
      main: working.isEmpty ? raw : working,
      english: null,
      bracket: brackets.isEmpty ? null : brackets.first,
    );
  }

  static double? _extractOrdinal(String name) {
    final m = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(name);
    return m != null ? double.tryParse(m.group(1)!) : null;
  }

  static String? _cleanUrl(String? raw) {
    final t = raw?.trim();
    if (t == null || t.isEmpty) return null;
    return t;
  }
}
