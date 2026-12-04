import 'dart:convert';

import 'package:http/http.dart' as http;

import 'anime_models.dart';

class AniDubService {
  AniDubService._();
  static final AniDubService instance = AniDubService._();

  static const _baseUrl = 'https://online.anidub.com';
  static const _headers = {
    'User-Agent':
        'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'Accept-Language': 'ru-RU,ru;q=0.9,en;q=0.8',
  };

  Future<CatalogPageResult> fetchCatalog({
    String search = '',
    int page = 1,
    int limit = 24,
  }) async {
    final trimmed = search.trim();
    if (trimmed.isEmpty) {
      final url = page <= 1 ? '$_baseUrl/' : '$_baseUrl/page/$page/';
      final res = await http
          .get(Uri.parse(url), headers: _headers)
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        throw Exception('AniDUB HTTP ${res.statusCode}');
      }
      final html = utf8.decode(res.bodyBytes, allowMalformed: true);
      return parseCatalogHtml(html, page: page);
    }

    final variants = AnimeSearchQueryHelper.buildVariants(trimmed);
    for (final q in variants) {
      final res = await http
          .post(
            Uri.parse('$_baseUrl/index.php?do=search'),
            headers: {
              ..._headers,
              'Referer': '$_baseUrl/',
            },
            body: {
              'do': 'search',
              'subaction': 'search',
              'story': q,
            },
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) continue;
      final html = utf8.decode(res.bodyBytes, allowMalformed: true);
      final parsed = parseCatalogHtml(html, page: 1);
      if (parsed.items.isNotEmpty) {
        return CatalogPageResult(
          items: parsed.items,
          currentPage: 1,
          totalPages: 1,
          total: parsed.items.length,
        );
      }
    }

    return const CatalogPageResult(
      items: [],
      currentPage: 1,
      totalPages: 1,
      total: 0,
    );
  }

  Future<CatalogRelease> fetchReleaseDetails(CatalogRelease preview) async {
    final url = preview.detailUrl;
    if (url == null || url.isEmpty) return preview;

    final pageRes = await http
        .get(Uri.parse(url), headers: {..._headers, 'Referer': '$_baseUrl/'})
        .timeout(const Duration(seconds: 15));
    if (pageRes.statusCode != 200) {
      throw Exception('AniDUB HTTP ${pageRes.statusCode}');
    }
    final pageHtml = utf8.decode(pageRes.bodyBytes, allowMalformed: true);
    final partial = parseReleasePageHtml(pageHtml, preview);

    final iframeMatch = RegExp(
      r'<iframe[^>]+src="([^"]*)"',
      caseSensitive: false,
    ).firstMatch(pageHtml);
    final iframeSrc = iframeMatch?.group(1)?.replaceAll('&amp;', '&');
    if (iframeSrc == null || iframeSrc.isEmpty) {
      return partial;
    }

    final playerUri = Uri.parse(iframeSrc);
    final playerRes = await http
        .get(
          playerUri,
          headers: {..._headers, 'Referer': url},
        )
        .timeout(const Duration(seconds: 15));
    if (playerRes.statusCode != 200) {
      return partial;
    }

    final playerHtml = utf8.decode(playerRes.bodyBytes, allowMalformed: true);
    final episodes = parsePlayerHtml(
      playerHtml,
      releaseId: preview.id,
      playerOrigin: playerUri.origin,
      fallbackTitle: partial.mainTitle,
    );

    return partial.copyWith(episodes: episodes);
  }

  static CatalogPageResult parseCatalogHtml(String html, {int page = 1}) {
    final items = <CatalogRelease>[];
    final seenIds = <int>{};

    final chunks = html.split('<div class="th-item');
    for (var i = 1; i < chunks.length; i++) {
      final chunk = chunks[i];
      final hrefMatch = RegExp(
        r'class="th-in"[^>]*href="([^"]+)"',
      ).firstMatch(chunk);
      final href = hrefMatch?.group(1);
      if (href == null) continue;

      final idMatch = RegExp(r'/(\d+)-[^/]+\.html').firstMatch(href);
      final id = int.tryParse(idMatch?.group(1) ?? '');
      if (id == null || !seenIds.add(id)) continue;

      final titleMatch = RegExp(
        r'<div[^>]+class="th-title[^"]*"[^>]*>(.*?)</div>',
        dotAll: true,
      ).firstMatch(chunk);
      final title = _cleanHtml(titleMatch?.group(1) ?? '');
      if (title.isEmpty) continue;

      final imgMatch = RegExp(r'<img[^>]+src="([^"]+)"').firstMatch(chunk);
      final rawImg = imgMatch?.group(1) ?? '';
      final posterUrl = rawImg.startsWith('http')
          ? rawImg
          : (rawImg.isNotEmpty ? '$_baseUrl$rawImg' : null);

      final yearMatch = RegExp(r'xfsearch/year/(\d{4})').firstMatch(chunk);
      final year = int.tryParse(yearMatch?.group(1) ?? '');

      final subMatch = RegExp(
        r'<div[^>]+class="th-subtitle[^"]*"[^>]*>(.*?)</div>',
        dotAll: true,
      ).firstMatch(chunk);
      final subtitleText = _cleanHtml(subMatch?.group(1) ?? '');
      final isOngoing = subtitleText.toLowerCase().contains('ongoing');

      items.add(
        CatalogRelease(
          source: AnimeSource.anidub,
          id: id,
          mainTitle: title,
          typeLabel: 'DUB',
          year: year,
          posterUrl: posterUrl,
          posterPreviewUrl: posterUrl,
          isOngoing: isOngoing,
          detailUrl: href.startsWith('http') ? href : '$_baseUrl$href',
        ),
      );
    }

    var maxPage = page;
    for (final m in RegExp(r'/page/(\d+)/').allMatches(html)) {
      final p = int.tryParse(m.group(1) ?? '');
      if (p != null && p > maxPage) maxPage = p;
    }

    return CatalogPageResult(
      items: items,
      currentPage: page,
      totalPages: maxPage,
      total: items.length * maxPage,
    );
  }

  static CatalogRelease parseReleasePageHtml(
    String html,
    CatalogRelease preview,
  ) {
    String? desc = preview.description;
    final descMatch = RegExp(
      r'<div[^>]+class="fdesc[^"]*"[^>]*>(.*?)</div>',
      dotAll: true,
    ).firstMatch(html);
    if (descMatch != null) {
      // Strip optional SEO <h2>...</h2> header.
      final raw = (descMatch.group(1) ?? '').replaceAll(
        RegExp(r'<h2[^>]*>.*?</h2>', dotAll: true, caseSensitive: false),
        '',
      );
      final clean = _cleanHtml(raw);
      if (clean.isNotEmpty) desc = clean;
    }

    final genres = <String>[];
    for (final m in RegExp(
      r'href="https?://[^"]*/xfsearch/genre/[^"]*"[^>]*>([^<]+)</a>',
    ).allMatches(html)) {
      final g = _cleanHtml(m.group(1) ?? '');
      if (g.isNotEmpty && !genres.contains(g)) genres.add(g);
    }

    final epCountMatch = RegExp(
      r'Кол-во серий:</span>\s*(\d+)',
    ).firstMatch(html);
    final epTotal = int.tryParse(epCountMatch?.group(1) ?? '');

    return preview.copyWith(
      description: desc,
      genres: genres.isNotEmpty ? genres : preview.genres,
      episodesTotal: epTotal ?? preview.episodesTotal,
    );
  }

  static List<CatalogEpisode> parsePlayerHtml(
    String html, {
    required int releaseId,
    required String playerOrigin,
    String? fallbackTitle,
  }) {
    final episodes = <CatalogEpisode>[];

    final ctxMatch = RegExp(
      r'window\.PLAYER_CONTEXT\s*=\s*(\{.*?\});',
      dotAll: true,
    ).firstMatch(html);

    if (ctxMatch != null) {
      try {
        final jsonObj = jsonDecode(ctxMatch.group(1)!);
        if (jsonObj is Map<String, dynamic>) {
          final rawEps = jsonObj['episodes'];
          if (rawEps is List<dynamic> && rawEps.isNotEmpty) {
            for (var i = 0; i < rawEps.length; i++) {
              final epMap = rawEps[i];
              if (epMap is! Map<String, dynamic>) continue;
              final link = (epMap['link'] as String?)?.trim() ?? '';
              if (link.isEmpty) continue;
              final label = (epMap['label'] as String?)?.trim() ??
                  'Серия ${i + 1}';
              final numMatch = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(label);
              final ordinal =
                  double.tryParse(numMatch?.group(1) ?? '') ?? (i + 1.0);
              final streamUrl =
                  '$playerOrigin/vid.php?v=${Uri.encodeComponent(link)}';

              episodes.add(
                CatalogEpisode(
                  id: 'ad_${releaseId}_${i + 1}',
                  ordinal: ordinal,
                  displayTitle: label,
                  streams: {'720P': streamUrl, 'HLS': streamUrl},
                ),
              );
            }
          } else {
            final cur = (jsonObj['currentLink'] as String?)?.trim() ?? '';
            if (cur.isNotEmpty) {
              final streamUrl =
                  '$playerOrigin/vid.php?v=${Uri.encodeComponent(cur)}';
              episodes.add(
                CatalogEpisode(
                  id: 'ad_${releaseId}_1',
                  ordinal: 1,
                  displayTitle: fallbackTitle ?? 'Серия 1',
                  streams: {'720P': streamUrl, 'HLS': streamUrl},
                ),
              );
            }
          }
        }
      } catch (_) {
        // Fall through to <video data-stream-src> fallback.
      }
    }

    if (episodes.isEmpty) {
      final vidMatch = RegExp(
        r'data-stream-src="(vid\.php\?[^"]+)"',
      ).firstMatch(html);
      if (vidMatch != null) {
        final streamUrl = '$playerOrigin/${vidMatch.group(1)!}';
        episodes.add(
          CatalogEpisode(
            id: 'ad_${releaseId}_1',
            ordinal: 1,
            displayTitle: fallbackTitle ?? 'Серия 1',
            streams: {'720P': streamUrl, 'HLS': streamUrl},
          ),
        );
      }
    }

    return episodes;
  }

  static String _cleanHtml(String html) {
    return html
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n\n')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&#039;', "'")
        .replaceAll('&nbsp;', ' ')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }
}
