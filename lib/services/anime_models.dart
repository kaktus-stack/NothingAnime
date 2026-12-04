import 'package:shared_preferences/shared_preferences.dart';

enum AnimeSource {
  all('ALL SOURCES'),
  anilibria('ANILIBRIA'),
  dreamcast('DREAM CAST'),
  anidub('ANIDUB'),
  animevost('ANIMEVOST');

  final String label;
  const AnimeSource(this.label);

  String get shortBadge => switch (this) {
        AnimeSource.all => 'ALL',
        AnimeSource.anilibria => 'LIBRIA',
        AnimeSource.dreamcast => 'DREAM',
        AnimeSource.anidub => 'ANIDUB',
        AnimeSource.animevost => 'VOST',
      };
}

class CatalogEpisode {
  final String id;
  final double ordinal;
  final String displayTitle;
  final int? durationSeconds;
  final int? openingStart;
  final int? openingStop;
  final int? endingStart;
  final int? endingStop;
  final String? previewUrl;

  /// Ordered from highest to lowest quality label (e.g. '1080P', '720P', '480P').
  final Map<String, String> streams;

  const CatalogEpisode({
    required this.id,
    required this.ordinal,
    required this.displayTitle,
    required this.streams,
    this.durationSeconds,
    this.openingStart,
    this.openingStop,
    this.endingStart,
    this.endingStop,
    this.previewUrl,
  });

  String get ordinalLabel {
    if (ordinal == ordinal.roundToDouble()) {
      return ordinal.toInt().toString().padLeft(2, '0');
    }
    return ordinal.toString();
  }

  bool get hasOpeningRange =>
      openingStart != null &&
      openingStop != null &&
      openingStop! > openingStart!;

  bool get hasEndingRange =>
      endingStart != null && endingStop != null && endingStop! > endingStart!;

  List<String> get availableQualities => streams.keys.toList(growable: false);

  bool get hasStream => streams.isNotEmpty;

  ({String quality, String url})? resolveStream(String preferredQuality) {
    if (streams.isEmpty) return null;
    final exact = streams[preferredQuality];
    if (exact != null && exact.isNotEmpty) {
      return (quality: preferredQuality, url: exact);
    }
    final first = streams.entries.first;
    return (quality: first.key, url: first.value);
  }
}

class CatalogRelease {
  final AnimeSource source;
  final int id;
  final String mainTitle;
  final String? englishTitle;
  final String? typeLabel;
  final int? year;
  final String? seasonLabel;
  final String? posterUrl;
  final String? posterPreviewUrl;
  final int? episodesTotal;
  final String? episodesText;
  final bool isOngoing;
  final String? ageRatingLabel;
  final String? description;
  final List<String> genres;
  final List<CatalogEpisode> episodes;
  final String? detailUrl;

  const CatalogRelease({
    required this.source,
    required this.id,
    required this.mainTitle,
    this.englishTitle,
    this.typeLabel,
    this.year,
    this.seasonLabel,
    this.posterUrl,
    this.posterPreviewUrl,
    this.episodesTotal,
    this.episodesText,
    this.isOngoing = false,
    this.ageRatingLabel,
    this.description,
    this.genres = const [],
    this.episodes = const [],
    this.detailUrl,
  });

  String get uniqueKey => '${source.name}:$id';

  CatalogRelease copyWith({
    List<CatalogEpisode>? episodes,
    String? description,
    List<String>? genres,
    String? englishTitle,
    int? episodesTotal,
  }) {
    return CatalogRelease(
      source: source,
      id: id,
      mainTitle: mainTitle,
      englishTitle: englishTitle ?? this.englishTitle,
      typeLabel: typeLabel,
      year: year,
      seasonLabel: seasonLabel,
      posterUrl: posterUrl,
      posterPreviewUrl: posterPreviewUrl,
      episodesTotal: episodesTotal ?? this.episodesTotal,
      episodesText: episodesText,
      isOngoing: isOngoing,
      ageRatingLabel: ageRatingLabel,
      description: description ?? this.description,
      genres: genres ?? this.genres,
      episodes: episodes ?? this.episodes,
      detailUrl: detailUrl,
    );
  }
}

class CatalogPageResult {
  final List<CatalogRelease> items;
  final int currentPage;
  final int totalPages;
  final int total;

  const CatalogPageResult({
    required this.items,
    required this.currentPage,
    required this.totalPages,
    required this.total,
  });

  bool get hasNextPage => currentPage < totalPages;
}

abstract final class StreamQualityPrefs {
  static const _prefKey = 'preferred_stream_quality';
  static const List<String> defaultOrder = ['1080P', '720P', '480P'];

  static Future<String> getPreferred() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefKey) ?? '1080P';
  }

  static Future<void> savePreferred(String quality) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, quality);
  }
}

abstract final class AnimeSearchQueryHelper {
  static const Map<String, List<String>> _aliases = {
    'rezero': ['Re: Zero', 'Жизнь в альтернативном'],
    're:zero': ['Re: Zero', 'Жизнь в альтернативном'],
    're zero': ['Re: Zero', 'Жизнь в альтернативном'],
    'резеро': ['Re: Zero', 'Жизнь в альтернативном'],
    'ре зеро': ['Re: Zero', 'Жизнь в альтернативном'],
    'жизнь с нуля': ['Жизнь в альтернативном', 'Re: Zero'],
    'aot': ['Атака титанов', 'Вторжение гигантов', 'Attack on Titan'],
    'атака титанов': ['Атака титанов', 'Вторжение гигантов'],
    'jjk': ['Магическая битва', 'Jujutsu Kaisen'],
    'магичка': ['Магическая битва', 'Jujutsu Kaisen'],
    'клинок': ['Клинок, рассекающий демонов', 'Demon Slayer'],
    'бензопила': ['Человек-бензопила', 'Chainsaw Man'],
    'ванпис': ['Ван Пис', 'One Piece'],
    'ван пис': ['Ван Пис', 'One Piece'],
    'мга': ['Моя геройская академия'],
    'блич': ['Блич', 'Bleach'],
  };

  /// Generates ordered search query candidates so punctuation mismatches
  /// (like `Re:Zero` vs `Re: Zero`) or common Russian shorthands still match.
  static List<String> buildVariants(String rawQuery) {
    final trimmed = rawQuery.trim();
    if (trimmed.isEmpty) return const [];

    final variants = <String>[trimmed];
    final lower = trimmed.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

    void addIfNew(String s) {
      final clean = s.trim();
      if (clean.isNotEmpty && !variants.contains(clean)) {
        variants.add(clean);
      }
    }

    final aliasHits = _aliases[lower] ?? _aliases[lower.replaceAll(':', '')];
    if (aliasHits != null) {
      for (final a in aliasHits) {
        addIfNew(a);
      }
    }

    // `Re:Zero` -> `Re: Zero` and `Re Zero`
    if (trimmed.contains(':') || trimmed.contains('-')) {
      addIfNew(trimmed.replaceAllMapped(
        RegExp(r'([:\-])(\S)'),
        (m) => '${m.group(1)} ${m.group(2)}',
      ));
      addIfNew(trimmed.replaceAll(RegExp(r'[:\-/]+'), ' ').replaceAll(
            RegExp(r'\s+'),
            ' ',
          ));
    }

    // Longest single word >= 4 chars as a final fallback.
    final words = trimmed
        .split(RegExp(r'[\s:\-/]+'))
        .where((w) => w.length >= 4)
        .toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    if (words.isNotEmpty) {
      addIfNew(words.first);
    }

    return variants;
  }
}
