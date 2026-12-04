import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nothing_anime/main.dart';
import 'package:nothing_anime/services/anidub_service.dart';
import 'package:nothing_anime/services/anilibria_service.dart';
import 'package:nothing_anime/services/anime_models.dart';
import 'package:nothing_anime/services/animevost_service.dart';
import 'package:nothing_anime/services/dreamcast_service.dart';
import 'package:nothing_anime/services/shader_manager.dart';

void main() {
  test('UpscalePreset and AsciiMode cycle through all states', () {
    expect(UpscalePreset.off.next(), UpscalePreset.eco);
    expect(UpscalePreset.eco.next(), UpscalePreset.balanced);
    expect(UpscalePreset.balanced.next(), UpscalePreset.ultra);
    expect(UpscalePreset.ultra.next(), UpscalePreset.off);

    expect(AsciiMode.off.next(), AsciiMode.nothingMono);
    expect(AsciiMode.nothingMono.next(), AsciiMode.color);
    expect(AsciiMode.color.next(), AsciiMode.off);
  });

  test('ShaderManager ULTRA chain omits green-tinted Denoise_CNN_x2_L', () {
    final chain = ShaderManager.instance.resolveShaderChain(
      upscale: UpscalePreset.ultra,
      ascii: AsciiMode.off,
    );
    expect(
      chain.any((p) => p.contains('Upscale_Denoise_CNN_x2_L')),
      isFalse,
    );
  });

  test('AnimeSearchQueryHelper builds punctuation and alias variants', () {
    final reZeroVariants = AnimeSearchQueryHelper.buildVariants('Re:Zero');
    expect(reZeroVariants, contains('Re: Zero'));
    expect(reZeroVariants, contains('Zero'));

    final ruVariants = AnimeSearchQueryHelper.buildVariants('резеро');
    expect(ruVariants, contains('Re: Zero'));
    expect(ruVariants, contains('Жизнь в альтернативном'));
  });

  test('AniLibriaService parses v1 JSON, resolves poster URL and HLS fallback',
      () {
    final release = AniLibriaService.parseReleaseJson({
      'id': 10294,
      'alias': 'hunter-x-hunter',
      'year': 2011,
      'type': {'value': 'TV', 'description': 'ТВ'},
      'season': {'value': 'autumn', 'description': 'Осень'},
      'name': {'main': 'Хантер х Хантер', 'english': 'Hunter x Hunter (2011)'},
      'poster': {
        'src': '/storage/releases/posters/10294/poster.jpg',
        'optimized': {'preview': '/storage/releases/posters/10294/prev.webp'},
      },
      'is_ongoing': false,
      'episodes_total': 148,
      'age_rating': {'label': '12+'},
      'genres': [
        {'id': 14, 'name': 'Экшен'},
      ],
      'episodes': [
        {
          'id': 'ep-2',
          'ordinal': 2,
          'sort_order': 2,
          'name': 'Вторая серия',
          'hls_720': 'https://cache.libria.fun/2/720.m3u8',
          'hls_480': 'https://cache.libria.fun/2/480.m3u8',
        },
        {
          'id': 'ep-1',
          'ordinal': 1,
          'sort_order': 1,
          'name': 'Первая серия',
          'opening': {'start': 1, 'stop': 79},
          'hls_1080': 'https://cache.libria.fun/1/1080.m3u8',
          'hls_720': 'https://cache.libria.fun/1/720.m3u8',
        },
      ],
    }, baseHost: 'https://aniliberty.top');

    expect(release.source, AnimeSource.anilibria);
    expect(release.mainTitle, 'Хантер х Хантер');
    expect(
      release.posterPreviewUrl,
      'https://aniliberty.top/storage/releases/posters/10294/prev.webp',
    );
    expect(release.episodes.length, 2);
    expect(release.episodes.first.ordinalLabel, '01');
    expect(release.episodes.first.hasOpeningRange, isTrue);
    expect(
      release.episodes[1].resolveStream('1080P'),
      (quality: '720P', url: 'https://cache.libria.fun/2/720.m3u8'),
    );
  });

  test('AnimeVostService parses release title, genres, and episode counts', () {
    final release = AnimeVostService.parseRelease({
      'id': 3800,
      'title':
          'Жизнь в альтернативном мире с нуля (четвёртый сезон) / Re: Zero kara Hajimeru Isekai Seikatsu 4th Season [1-19 из 19]',
      'description': 'Описание<br />Вторая строка',
      'genre': 'приключения, фэнтези',
      'year': '2026',
      'urlImagePreview': 'https://static.openni.ru/poster.jpg',
      'type': 'ТВ',
    });

    expect(release.source, AnimeSource.animevost);
    expect(
      release.mainTitle,
      'Жизнь в альтернативном мире с нуля (четвёртый сезон)',
    );
    expect(
      release.englishTitle,
      'Re: Zero kara Hajimeru Isekai Seikatsu 4th Season',
    );
    expect(release.episodesText, '1-19 из 19');
    expect(release.year, 2026);
    expect(release.genres, ['приключения', 'фэнтези']);
  });

  test('DreamCastService decodes salted Playerjs #2 payload and quality URLs',
      () {
    final catalog = DreamCastService.parseCatalogJson({
      'count': 590,
      'releases': [
        {
          'id': 554,
          'russian': 'Re:Zero. Жизнь с нуля в альтернативном мире 4',
          'original': 'Re:Zero 4',
          'image': '//cache.dreamerscast.com/releases/554/poster.webp',
          'type': 'TV',
          'dateissue': 2026,
          'season': 'Осень',
          'genres': 'Драма, Фэнтези',
          'series': 19,
          'currentSeries': 19,
          'url': '/home/release/554-re-zero',
        },
      ],
    });
    expect(catalog.total, 590);
    expect(catalog.items.length, 1);
    final preview = catalog.items.first;
    expect(preview.source, AnimeSource.dreamcast);
    expect(preview.posterUrl, 'https://cache.dreamerscast.com/releases/554/poster.webp');

    final innerJson = jsonEncode({
      'id': 'player',
      'file': [
        {
          'title': 'Серия 1',
          'file':
              'https://play.dreamerscast.com/dash/a/b_,1080,720,low,opus,.mp4.urlset/manifest.mpd or https://play.dreamerscast.com/hls/a/b_,1080,720,low,aac,.mp4.urlset/master.m3u8',
        },
      ],
    });
    final b64 = base64Encode(utf8.encode(innerJson));
    final salt = 'QXM1clBncDlGZnhYMWphTjVucW4yRjdlaTZUWVVvZXF6eGJzVjdUY2VJbDhFZUFMTDNhREZzRk5LdnJrcEEzSw==';
    final salted = '#2${b64.substring(0, 20)}//$salt${b64.substring(20)}';
    final html =
        '<div class="postDesc"><p>Описание серии.</p></div><script>new Playerjs("$salted")</script>';

    final detail = DreamCastService.parseReleaseHtml(html, preview);
    expect(detail.description, 'Описание серии.');
    expect(detail.episodes.length, 1);
    expect(detail.episodes.first.ordinalLabel, '01');
    expect(
      detail.episodes.first.streams['1080P'],
      'https://play.dreamerscast.com/hls/a/b_,1080,aac,.mp4.urlset/master.m3u8',
    );
    expect(
      detail.episodes.first.streams['720P'],
      'https://play.dreamerscast.com/hls/a/b_,720,aac,.mp4.urlset/master.m3u8',
    );
  });

  test('AniDubService parses catalog HTML and PLAYER_CONTEXT episodes', () {
    const listHtml = '''
<div class="th-item">
  <a class="th-in" href="https://online.anidub.com/12482-test-anime.html">
    <div class="th-img"><img src="/uploads/posts/poster.jpg"></div>
    <div class="th-title">Тестовое аниме AniDUB</div>
    <div class="th-subtitle"><a href="https://online.anidub.com/xfsearch/year/2026/">2026</a> • Аниме Ongoing</div>
  </a>
</div>
<div class="navigation"><a href="/page/12/">12</a></div>
''';
    final page = AniDubService.parseCatalogHtml(listHtml);
    expect(page.items.length, 1);
    expect(page.totalPages, 12);
    expect(page.items.first.source, AnimeSource.anidub);
    expect(page.items.first.id, 12482);
    expect(page.items.first.isOngoing, isTrue);

    const playerHtml = '''
<script>
window.PLAYER_CONTEXT = {"episodes":[{"link":"/s9/abc123","label":"1 серия"},{"link":"/s10/def456","label":"2 серия"}]};
</script>
''';
    final eps = AniDubService.parsePlayerHtml(
      playerHtml,
      releaseId: 12482,
      playerOrigin: 'https://player26.ladonyvesna2005.info',
    );
    expect(eps.length, 2);
    expect(eps.first.ordinalLabel, '01');
    expect(
      eps.first.resolveStream('1080P')?.url,
      'https://player26.ladonyvesna2005.info/vid.php?v=%2Fs9%2Fabc123',
    );
  });

  testWidgets('NothingAnimeApp renders catalog with all dubbing source chips',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const NothingAnimeApp());
    await tester.pump();

    expect(find.text('NothingAnime'), findsOneWidget);
    expect(find.text('Все'), findsOneWidget);
    expect(find.text('AniLibria'), findsOneWidget);
    expect(find.text('Dream Cast'), findsOneWidget);
    expect(find.text('AniDUB'), findsOneWidget);
    expect(find.text('AniVost'), findsOneWidget);
  });
}
