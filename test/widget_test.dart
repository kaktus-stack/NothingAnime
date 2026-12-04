import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nothing_anime/main.dart';
import 'package:nothing_anime/services/anilibria_service.dart';
import 'package:nothing_anime/services/anime_models.dart';
import 'package:nothing_anime/services/animevost_service.dart';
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

  testWidgets('NothingAnimeApp renders clean catalog-only home screen',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const NothingAnimeApp());
    await tester.pump();

    expect(find.text('NothingAnime'), findsOneWidget);
    expect(find.text('Все'), findsOneWidget);
    expect(find.text('AniLibria'), findsOneWidget);
    expect(find.text('AniVost'), findsOneWidget);
    expect(find.text('LIBRARY'), findsNothing);
    expect(find.text('SHADERS'), findsNothing);
  });
}
