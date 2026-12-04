import 'dart:convert';

import 'package:http/http.dart' as http;

class AnimeMetadata {
  final int id;
  final String title;
  final String? nativeTitle;
  final String? coverUrl;
  final String? bannerUrl;
  final int? episodes;
  final int? averageScore;
  final String? status;
  final List<String> genres;
  final String? description;
  final int? seasonYear;

  const AnimeMetadata({
    required this.id,
    required this.title,
    this.nativeTitle,
    this.coverUrl,
    this.bannerUrl,
    this.episodes,
    this.averageScore,
    this.status,
    this.genres = const [],
    this.description,
    this.seasonYear,
  });

  factory AnimeMetadata.fromJson(Map<String, dynamic> json) {
    final titleObj = (json['title'] as Map<String, dynamic>?) ?? const {};
    final coverObj = (json['coverImage'] as Map<String, dynamic>?) ?? const {};
    final rawDesc = json['description'] as String?;

    return AnimeMetadata(
      id: (json['id'] as num).toInt(),
      title: (titleObj['english'] as String?) ??
          (titleObj['romaji'] as String?) ??
          (titleObj['native'] as String?) ??
          'UNKNOWN TITLE',
      nativeTitle: titleObj['native'] as String?,
      coverUrl: (coverObj['large'] as String?) ?? (coverObj['medium'] as String?),
      bannerUrl: json['bannerImage'] as String?,
      episodes: (json['episodes'] as num?)?.toInt(),
      averageScore: (json['averageScore'] as num?)?.toInt(),
      status: json['status'] as String?,
      genres: ((json['genres'] as List<dynamic>?) ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      description: rawDesc?.replaceAll(RegExp(r'<[^>]*>'), '').trim(),
      seasonYear: (json['seasonYear'] as num?)?.toInt(),
    );
  }
}

class AniListService {
  static const _endpoint = 'https://graphql.anilist.co';

  static const _trendingQuery = r'''
query ($page: Int, $perPage: Int, $search: String) {
  Page(page: $page, perPage: $perPage) {
    media(
      type: ANIME,
      search: $search,
      sort: TRENDING_DESC,
      isAdult: false
    ) {
      id
      title { romaji english native }
      coverImage { large medium }
      bannerImage
      episodes
      averageScore
      status
      genres
      description(asHtml: false)
      seasonYear
    }
  }
}
''';

  Future<List<AnimeMetadata>> fetchAnime({
    String? search,
    int page = 1,
    int perPage = 24,
  }) async {
    final variables = <String, dynamic>{
      'page': page,
      'perPage': perPage,
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
    };

    final response = await http
        .post(
          Uri.parse(_endpoint),
          headers: const {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode({
            'query': _trendingQuery,
            'variables': variables,
          }),
        )
        .timeout(const Duration(seconds: 12));

    if (response.statusCode != 200) {
      throw Exception('AniList API error (${response.statusCode})');
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final data = decoded['data'] as Map<String, dynamic>?;
    final pageObj = data?['Page'] as Map<String, dynamic>?;
    final media = (pageObj?['media'] as List<dynamic>?) ?? const [];

    return media
        .whereType<Map<String, dynamic>>()
        .map(AnimeMetadata.fromJson)
        .toList(growable: false);
  }
}
