import 'dart:convert';

import 'package:http/http.dart' as http;

import 'anime_models.dart';

enum AniLibriaSort {
  fresh('FRESH_AT_DESC', 'FRESH'),
  rating('RATING_DESC', 'TOP RATING'),
  yearDesc('YEAR_DESC', 'NEWEST'),
  yearAsc('YEAR_ASC', 'OLDEST');

  final String apiValue;
  final String label;
  const AniLibriaSort(this.apiValue, this.label);
}

class AniLibriaGenre {
  final int id;
  final String name;

  const AniLibriaGenre({required this.id, required this.name});

  factory AniLibriaGenre.fromJson(Map<String, dynamic> json) => AniLibriaGenre(
        id: (json['id'] as num).toInt(),
        name: (json['name'] as String?)?.trim() ?? '',
      );
}

class AniLibriaService {
  AniLibriaService._();
  static final AniLibriaService instance = AniLibriaService._();

  static const List<String> _mirrors = [
    'https://aniliberty.top',
    'https://anilibria.top',
  ];

  static const _timeout = Duration(seconds: 15);

  int _mirrorIndex = 0;
  List<AniLibriaGenre>? _cachedGenres;
  List<int>? _cachedYears;

  String get activeHost => _mirrors[_mirrorIndex];

  static String? resolveUrl(String? raw, {String? baseHost}) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final host = baseHost ?? _mirrors.first;
    return trimmed.startsWith('/') ? '$host$trimmed' : '$host/$trimmed';
  }

  Future<dynamic> _getJson(
    String path, {
    Map<String, String>? query,
  }) async {
    Object? lastError;

    for (var attempt = 0; attempt < _mirrors.length; attempt++) {
      final idx = (_mirrorIndex + attempt) % _mirrors.length;
      final host = _mirrors[idx];
      final uri = Uri.parse('$host/api/v1$path').replace(
        queryParameters: (query != null && query.isNotEmpty) ? query : null,
      );

      try {
        final response = await http
            .get(
              uri,
              headers: const {
                'Accept': 'application/json',
                'User-Agent': 'NothingAnime/1.0',
              },
            )
            .timeout(_timeout);

        if (response.statusCode == 200) {
          _mirrorIndex = idx;
          return jsonDecode(response.body);
        }
        lastError = Exception(
          'AniLibria API HTTP ${response.statusCode} ($host)',
        );
      } catch (e) {
        lastError = e;
      }
    }

    throw lastError ?? Exception('AniLibria API unreachable');
  }

  Future<CatalogPageResult> fetchCatalog({
    String? search,
    int page = 1,
    int limit = 24,
    AniLibriaSort sorting = AniLibriaSort.fresh,
    int? genreId,
    String? type,
    int? year,
    bool ongoingOnly = false,
  }) async {
    final trimmed = search?.trim() ?? '';
    if (trimmed.isEmpty || page > 1) {
      return _fetchCatalogSingle(
        search: trimmed,
        page: page,
        limit: limit,
        sorting: sorting,
        genreId: genreId,
        type: type,
        year: year,
        ongoingOnly: ongoingOnly,
      );
    }

    final variants = AnimeSearchQueryHelper.buildVariants(trimmed);
    CatalogPageResult? lastResult;
    for (final variant in variants) {
      final result = await _fetchCatalogSingle(
        search: variant,
        page: page,
        limit: limit,
        sorting: sorting,
        genreId: genreId,
        type: type,
        year: year,
        ongoingOnly: ongoingOnly,
      );
      lastResult = result;
      if (result.items.isNotEmpty) return result;
    }

    return lastResult ??
        const CatalogPageResult(
          items: [],
          currentPage: 1,
          totalPages: 1,
          total: 0,
        );
  }

  Future<CatalogPageResult> _fetchCatalogSingle({
    required String search,
    required int page,
    required int limit,
    required AniLibriaSort sorting,
    int? genreId,
    String? type,
    int? year,
    required bool ongoingOnly,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      'page': '$page',
      'f[sorting]': sorting.apiValue,
    };

    if (search.isNotEmpty) {
      query['f[search]'] = search;
    }
    if (genreId != null) {
      query['f[genres]'] = '$genreId';
    }
    if (type != null && type.isNotEmpty) {
      query['f[types]'] = type;
    }
    if (year != null) {
      query['f[years][from_year]'] = '$year';
      query['f[years][to_year]'] = '$year';
    }
    if (ongoingOnly) {
      query['f[publish_statuses]'] = 'IS_ONGOING';
    }

    final decoded = await _getJson('/anime/catalog/releases', query: query);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Unexpected AniLibria catalog response');
    }

    final host = activeHost;
    final rawList = (decoded['data'] as List<dynamic>?) ?? const [];
    final items = rawList
        .whereType<Map<String, dynamic>>()
        .map((e) => parseReleaseJson(e, baseHost: host))
        .toList(growable: false);

    final meta = (decoded['meta'] as Map<String, dynamic>?) ?? const {};
    final pagination =
        (meta['pagination'] as Map<String, dynamic>?) ?? const {};

    return CatalogPageResult(
      items: items,
      currentPage: (pagination['current_page'] as num?)?.toInt() ?? page,
      totalPages: (pagination['total_pages'] as num?)?.toInt() ?? page,
      total: (pagination['total'] as num?)?.toInt() ?? items.length,
    );
  }

  Future<CatalogRelease> fetchReleaseDetails(int releaseId) async {
    final decoded = await _getJson('/anime/releases/$releaseId');
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Unexpected AniLibria release response');
    }
    return parseReleaseJson(decoded, baseHost: activeHost);
  }

  Future<List<AniLibriaGenre>> fetchGenres() async {
    if (_cachedGenres != null) return _cachedGenres!;
    final decoded = await _getJson('/anime/catalog/references/genres');
    if (decoded is! List<dynamic>) return const [];
    final list = decoded
        .whereType<Map<String, dynamic>>()
        .map(AniLibriaGenre.fromJson)
        .where((g) => g.name.isNotEmpty)
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    _cachedGenres = List.unmodifiable(list);
    return _cachedGenres!;
  }

  Future<List<int>> fetchYears() async {
    if (_cachedYears != null) return _cachedYears!;
    final decoded = await _getJson('/anime/catalog/references/years');
    if (decoded is! List<dynamic>) return const [];
    final list = decoded
        .whereType<num>()
        .map((e) => e.toInt())
        .toList()
      ..sort((a, b) => b.compareTo(a));
    _cachedYears = List.unmodifiable(list);
    return _cachedYears!;
  }

  static CatalogRelease parseReleaseJson(
    Map<String, dynamic> json, {
    String baseHost = 'https://aniliberty.top',
  }) {
    final nameObj = (json['name'] as Map<String, dynamic>?) ?? const {};
    final typeObj = json['type'] as Map<String, dynamic>?;
    final seasonObj = json['season'] as Map<String, dynamic>?;
    final ageObj = json['age_rating'] as Map<String, dynamic>?;
    final posterObj = json['poster'] as Map<String, dynamic>?;
    final optPoster = posterObj?['optimized'] as Map<String, dynamic>?;

    final fullPoster = (optPoster?['src'] as String?) ??
        (posterObj?['src'] as String?) ??
        (posterObj?['preview'] as String?);
    final previewPoster = (optPoster?['preview'] as String?) ??
        (posterObj?['preview'] as String?) ??
        fullPoster;

    final rawGenres = (json['genres'] as List<dynamic>?) ?? const [];
    final genres = rawGenres
        .whereType<Map<String, dynamic>>()
        .map((g) => (g['name'] as String?)?.trim() ?? '')
        .where((name) => name.isNotEmpty)
        .toList(growable: false);

    final rawEpisodes = (json['episodes'] as List<dynamic>?) ?? const [];
    final sortable = <({num order, CatalogEpisode ep})>[];
    for (final raw in rawEpisodes) {
      if (raw is! Map<String, dynamic>) continue;
      final ep = _parseEpisodeJson(raw, baseHost);
      final order = (raw['sort_order'] as num?) ?? ep.ordinal;
      sortable.add((order: order, ep: ep));
    }
    sortable.sort((a, b) => a.order.compareTo(b.order));
    final episodes = sortable.map((e) => e.ep).toList(growable: false);

    final rawDesc = json['description'] as String?;

    return CatalogRelease(
      source: AnimeSource.anilibria,
      id: (json['id'] as num).toInt(),
      mainTitle: _cleanOpt(nameObj['main'] as String?) ??
          _cleanOpt(nameObj['english'] as String?) ??
          'UNKNOWN RELEASE',
      englishTitle: _cleanOpt(nameObj['english'] as String?),
      typeLabel: (typeObj?['description'] as String?) ??
          (typeObj?['value'] as String?),
      year: (json['year'] as num?)?.toInt(),
      seasonLabel: (seasonObj?['description'] as String?) ??
          (seasonObj?['value'] as String?),
      posterUrl: resolveUrl(fullPoster, baseHost: baseHost),
      posterPreviewUrl: resolveUrl(previewPoster, baseHost: baseHost),
      episodesTotal: (json['episodes_total'] as num?)?.toInt(),
      isOngoing: json['is_ongoing'] as bool? ?? false,
      ageRatingLabel: ageObj?['label'] as String?,
      description: rawDesc?.replaceAll(RegExp(r'<[^>]*>'), '').trim(),
      genres: genres,
      episodes: episodes,
    );
  }

  static CatalogEpisode _parseEpisodeJson(
    Map<String, dynamic> json,
    String baseHost,
  ) {
    final opening = json['opening'] as Map<String, dynamic>?;
    final ending = json['ending'] as Map<String, dynamic>?;
    final preview = json['preview'] as Map<String, dynamic>?;
    final optPreview = preview?['optimized'] as Map<String, dynamic>?;

    final rawPreview = (optPreview?['preview'] as String?) ??
        (preview?['preview'] as String?) ??
        (optPreview?['src'] as String?) ??
        (preview?['src'] as String?);

    final hls1080 = _cleanOpt(json['hls_1080'] as String?);
    final hls720 = _cleanOpt(json['hls_720'] as String?);
    final hls480 = _cleanOpt(json['hls_480'] as String?);
    final streams = <String, String>{
      '1080P': ?hls1080,
      '720P': ?hls720,
      '480P': ?hls480,
    };

    final ordinal = (json['ordinal'] as num?)?.toDouble() ?? 0;
    final ordinalStr = ordinal == ordinal.roundToDouble()
        ? ordinal.toInt().toString().padLeft(2, '0')
        : ordinal.toString();
    final epName =
        _cleanOpt(json['name'] as String?) ??
        _cleanOpt(json['name_english'] as String?);

    return CatalogEpisode(
      id: (json['id'] ?? json['ordinal'] ?? '').toString(),
      ordinal: ordinal,
      displayTitle:
          epName == null ? 'EP $ordinalStr' : 'EP $ordinalStr — $epName',
      durationSeconds: (json['duration'] as num?)?.toInt(),
      openingStart: (opening?['start'] as num?)?.toInt(),
      openingStop: (opening?['stop'] as num?)?.toInt(),
      endingStart: (ending?['start'] as num?)?.toInt(),
      endingStop: (ending?['stop'] as num?)?.toInt(),
      previewUrl: resolveUrl(rawPreview, baseHost: baseHost),
      streams: streams,
    );
  }

  static String? _cleanOpt(String? v) {
    final t = v?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }
}
