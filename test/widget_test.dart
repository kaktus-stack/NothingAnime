import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nothing_anime/main.dart';
import 'package:nothing_anime/services/anilibria_service.dart';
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

  test('AniLibriaRelease parses v1 JSON, resolves poster URL and HLS fallback',
      () {
    final release = AniLibriaRelease.fromJson({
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
    }, 'https://aniliberty.top');

    expect(release.mainTitle, 'Хантер х Хантер');
    expect(
      release.posterPreviewUrl,
      'https://aniliberty.top/storage/releases/posters/10294/prev.webp',
    );
    expect(release.episodes.length, 2);
    expect(release.episodes.first.ordinalLabel, '01');
    expect(release.episodes.first.hasOpeningRange, isTrue);
    expect(
      release.episodes[1].resolveStream(AniLibriaQuality.q1080),
      (
        quality: AniLibriaQuality.q720,
        url: 'https://cache.libria.fun/2/720.m3u8',
      ),
    );
  });

  testWidgets('NothingAnimeApp renders Nothing OS header and tabs',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const NothingAnimeApp());
    await tester.pump();

    expect(find.text('NOTHING//ANIME'), findsOneWidget);
    expect(find.text('LIBRARY'), findsOneWidget);
    expect(find.text('CATALOG'), findsOneWidget);
    expect(find.text('SHADERS'), findsOneWidget);
  });
}
