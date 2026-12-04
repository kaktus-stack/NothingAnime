import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

enum AniLibriaQuality {
  q1080('1080P', 1080),
  q720('720P', 720),
  q480('480P', 480);

  final String label;
  final int height;
  const AniLibriaQuality(this.label, this.height);

  AniLibriaQuality next() {
    final values = AniLibriaQuality.values;
    return values[(index + 1) % values.length];
  }
}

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

class AniLibriaEpisode {
  final String id;
  final double ordinal;
  final int? sortOrder;
  final String? name;
  final String? nameEnglish;
  final int? durationSeconds;
  final int? openingStart;
  final int? openingStop;
  final int? endingStart;
  final int? endingStop;
  final String? previewUrl;
  final String? hls480;
  final String? hls720;
  final String? hls1080;

  const AniLibriaEpisode({
    required this.id,
    required this.ordinal,
    this.sortOrder,
    this.name,
    this.nameEnglish,
    this.durationSeconds,
    this.openingStart,
    this.openingStop,
    this.endingStart,
    this.endingStop,
    this.previewUrl,
    this.hls480,
    this.hls720,
    this.hls1080,
  });

  factory AniLibriaEpisode.fromJson(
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

    return AniLibriaEpisode(
      id: (json['id'] ?? json['ordinal'] ?? '').toString(),
      ordinal: (json['ordinal'] as num?)?.toDouble() ?? 0,
      sortOrder: (json['sort_order'] as num?)?.toInt(),
      name: _cleanOpt(json['name'] as String?),
      nameEnglish: _cleanOpt(json['name_english'] as String?),
      durationSeconds: (json['duration'] as num?)?.toInt(),
      openingStart: (opening?['start'] as num?)?.toInt(),
      openingStop: (opening?['stop'] as num?)?.toInt(),
      endingStart: (ending?['start'] as num?)?.toInt(),
      endingStop: (ending?['stop'] as num?)?.toInt(),
      previewUrl: AniLibriaService.resolveUrl(rawPreview, baseHost: baseHost),
      hls480: _cleanOpt(json['hls_480'] as String?),
      hls720: _cleanOpt(json['hls_720'] as String?),
      hls1080: _cleanOpt(json['hls_1080'] as String?),
    );
  }

  String get ordinalLabel {
    if (ordinal == ordinal.roundToDouble()) {
      return ordinal.toInt().toString().padLeft(2, '0');
    }
    return ordinal.toString();
  }

  String get displayTitle {
    final epTitle = name ?? nameEnglish;
    if (epTitle == null || epTitle.isEmpty) return 'EP $ordinalLabel';
    return 'EP $ordinalLabel — $epTitle';
  }

  bool get hasOpeningRange =>
      openingStart != null &&
      openingStop != null &&
      openingStop! > openingStart!;

  bool get hasEndingRange =>
      endingStart != null && endingStop != null && endingStop! > endingStart!;

  List<AniLibriaQuality> get availableQualities => [
        if (hls1080 != null) AniLibriaQuality.q1080,
        if (hls720 != null) AniLibriaQuality.q720,
        if (hls480 != null) AniLibriaQuality.q480,
      ];

  bool get hasStream => availableQualities.isNotEmpty;

  String? rawUrlFor(AniLibriaQuality quality) => switch (quality) {
        AniLibriaQuality.q1080 => hls1080,
        AniLibriaQuality.q720 => hls720,
        AniLibriaQuality.q480 => hls480,
      };

  /// Returns the URL for [preferred] or falls back to the best available quality.
  ({AniLibriaQuality quality, String url})? resolveStream(
    AniLibriaQuality preferred,
  ) {
    final ordered = <AniLibriaQuality>[
      preferred,
      AniLibriaQuality.q1080,
      AniLibriaQuality.q720,
      AniLibriaQuality.q480,
    ];
    for (final q in ordered) {
      final url = rawUrlFor(q);
      if (url != null && url.isNotEmpty) {
        return (quality: q, url: url);
      }
    }
    return null;
  }

  static String? _cleanOpt(String? v) {
    final t = v?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }
}

class AniLibriaRelease {
  final int id;
  final String alias;
  final String mainTitle;
  final String? englishTitle;
  final String? typeLabel;
  final int? year;
  final String? seasonLabel;
  final String? posterUrl;
  final String? posterPreviewUrl;
  final int? episodesTotal;
  final bool isOngoing;
  final String? ageRatingLabel;
  final String? description;
  final int? favoritesCount;
  final List<AniLibriaGenre> genres;
  final List<AniLibriaEpisode> episodes;

  const AniLibriaRelease({
    required this.id,
    required this.alias,
    required this.mainTitle,
    this.englishTitle,
    this.typeLabel,
    this.year,
    this.seasonLabel,
    this.posterUrl,
    this.posterPreviewUrl,
    this.episodesTotal,
    this.isOngoing = false,
    this.ageRatingLabel,
    this.description,
    this.favoritesCount,
    this.genres = const [],
    this.episodes = const [],
  });

  factory AniLibriaRelease.fromJson(
    Map<String, dynamic> json,
    String baseHost,
  ) {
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
        .map(AniLibriaGenre.fromJson)
        .where((g) => g.name.isNotEmpty)
        .toList(growable: false);

    final rawEpisodes = (json['episodes'] as List<dynamic>?) ?? const [];
    final episodes = rawEpisodes
        .whereType<Map<String, dynamic>>()
        .map((e) => AniLibriaEpisode.fromJson(e, baseHost))
        .toList();
    episodes.sort((a, b) {
      final sa = a.sortOrder ?? a.ordinal;
      final sb = b.sortOrder ?? b.ordinal;
      return sa.compareTo(sb);
    });

    final rawDesc = json['description'] as String?;

    return AniLibriaRelease(
      id: (json['id'] as num).toInt(),
      alias: (json['alias'] as String?) ?? '',
      mainTitle: (nameObj['main'] as String?)?.trim() ??
          (nameObj['english'] as String?)?.trim() ??
          'UNKNOWN RELEASE',
      englishTitle: (nameObj['english'] as String?)?.trim(),
      typeLabel: (typeObj?['description'] as String?) ??
          (typeObj?['value'] as String?),
      year: (json['year'] as num?)?.toInt(),
      seasonLabel: (seasonObj?['description'] as String?) ??
          (seasonObj?['value'] as String?),
      posterUrl: AniLibriaService.resolveUrl(fullPoster, baseHost: baseHost),
      posterPreviewUrl:
          AniLibriaService.resolveUrl(previewPoster, baseHost: baseHost),
      episodesTotal: (json['episodes_total'] as num?)?.toInt(),
      isOngoing: json['is_ongoing'] as bool? ?? false,
      ageRatingLabel: ageObj?['label'] as String?,
      description: rawDesc?.replaceAll(RegExp(r'<[^>]*>'), '').trim(),
      favoritesCount: (json['added_in_users_favorites'] as num?)?.toInt(),
      genres: genres,
      episodes: episodes,
    );
  }
}

class AniLibriaCatalogPage {
  final List<AniLibriaRelease> items;
  final int currentPage;
  final int totalPages;
  final int total;

  const AniLibriaCatalogPage({
    required this.items,
    required this.currentPage,
    required this.totalPages,
    required this.total,
  });

  bool get hasNextPage => currentPage < totalPages;
}

class AniLibriaService {
  AniLibriaService._();
  static final AniLibriaService instance = AniLibriaService._();

  static const List<String> _mirrors = [
    'https://aniliberty.top',
    'https://anilibria.top',
  ];

  static const _prefQualityKey = 'preferred_anilibria_quality';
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

  Future<AniLibriaQuality> getPreferredQuality() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_prefQualityKey);
    if (saved == null) return AniLibriaQuality.q1080;
    return AniLibriaQuality.values.firstWhere(
      (q) => q.name == saved,
      orElse: () => AniLibriaQuality.q1080,
    );
  }

  Future<void> savePreferredQuality(AniLibriaQuality quality) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefQualityKey, quality.name);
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

  Future<AniLibriaCatalogPage> fetchCatalog({
    String? search,
    int page = 1,
    int limit = 24,
    AniLibriaSort sorting = AniLibriaSort.fresh,
    int? genreId,
    String? type,
    int? year,
    bool ongoingOnly = false,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      'page': '$page',
      'f[sorting]': sorting.apiValue,
    };

    final trimmed = search?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      query['f[search]'] = trimmed;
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
        .map((e) => AniLibriaRelease.fromJson(e, host))
        .toList(growable: false);

    final meta = (decoded['meta'] as Map<String, dynamic>?) ?? const {};
    final pagination =
        (meta['pagination'] as Map<String, dynamic>?) ?? const {};

    return AniLibriaCatalogPage(
      items: items,
      currentPage: (pagination['current_page'] as num?)?.toInt() ?? page,
      totalPages: (pagination['total_pages'] as num?)?.toInt() ?? page,
      total: (pagination['total'] as num?)?.toInt() ?? items.length,
    );
  }

  Future<AniLibriaRelease> fetchReleaseDetails(int releaseId) async {
    final decoded = await _getJson('/anime/releases/$releaseId');
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Unexpected AniLibria release response');
    }
    return AniLibriaRelease.fromJson(decoded, activeHost);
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
}
