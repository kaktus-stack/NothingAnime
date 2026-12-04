import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../services/anidub_service.dart';
import '../services/anilibria_service.dart';
import '../services/anime_models.dart';
import '../services/animevost_service.dart';
import '../services/dreamcast_service.dart';
import '../services/library_service.dart';
import '../theme/nothing_theme.dart';
import 'player_screen.dart';

class ReleaseDetailsScreen extends StatefulWidget {
  final CatalogRelease previewRelease;

  const ReleaseDetailsScreen({
    super.key,
    required this.previewRelease,
  });

  @override
  State<ReleaseDetailsScreen> createState() => _ReleaseDetailsScreenState();
}

class _ReleaseDetailsScreenState extends State<ReleaseDetailsScreen> {
  CatalogRelease? _fullRelease;
  String _quality = '1080P';
  final Map<String, WatchProgress?> _epProgress = {};
  bool _loading = true;
  String? _error;

  CatalogRelease get _release => _fullRelease ?? widget.previewRelease;

  @override
  void initState() {
    super.initState();
    _loadDetails();
  }

  Future<void> _loadDetails() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final prefQ = await StreamQualityPrefs.getPreferred();
      final CatalogRelease detail;
      switch (widget.previewRelease.source) {
        case AnimeSource.anilibria:
        case AnimeSource.all:
          detail = await AniLibriaService.instance
              .fetchReleaseDetails(widget.previewRelease.id);
        case AnimeSource.dreamcast:
          detail = await DreamCastService.instance
              .fetchReleaseDetails(widget.previewRelease);
        case AnimeSource.anidub:
          detail = await AniDubService.instance
              .fetchReleaseDetails(widget.previewRelease);
        case AnimeSource.animevost:
          final eps = await AnimeVostService.instance
              .fetchPlaylist(widget.previewRelease.id);
          detail = widget.previewRelease.copyWith(episodes: eps);
      }
      final progressMap = await _fetchEpisodesProgress(detail.episodes);

      if (!mounted) return;
      setState(() {
        _quality = prefQ;
        _fullRelease = detail;
        _epProgress
          ..clear()
          ..addAll(progressMap);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<Map<String, WatchProgress?>> _fetchEpisodesProgress(
    List<CatalogEpisode> episodes,
  ) async {
    final map = <String, WatchProgress?>{};
    for (final ep in episodes) {
      map[ep.id] =
          await LibraryService.instance.getProgress('anilibria_ep_${ep.id}');
    }
    return map;
  }

  Future<void> _refreshProgress() async {
    final eps = _release.episodes;
    if (eps.isEmpty) return;
    final map = await _fetchEpisodesProgress(eps);
    if (!mounted) return;
    setState(() {
      _epProgress
        ..clear()
        ..addAll(map);
    });
  }

  int _recommendedEpisodeIndex(List<CatalogEpisode> episodes) {
    var lastStartedIdx = -1;
    for (var i = 0; i < episodes.length; i++) {
      final ep = episodes[i];
      if (!ep.hasStream) continue;
      final prog = _epProgress[ep.id];
      if (prog != null && prog.positionMs > 0) {
        if (prog.ratio < 0.92) return i;
        lastStartedIdx = i;
      }
    }
    if (lastStartedIdx >= 0 && lastStartedIdx + 1 < episodes.length) {
      return lastStartedIdx + 1;
    }
    return episodes.indexWhere((e) => e.hasStream);
  }

  Future<void> _playEpisode(int index) async {
    final episodes = _release.episodes;
    if (index < 0 || index >= episodes.length) return;
    final ep = episodes[index];
    final resolved = ep.resolveStream(_quality);
    if (resolved == null || !mounted) return;

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(
          title: '${_release.mainTitle} • Серия ${ep.ordinalLabel}',
          releaseTitle: _release.mainTitle,
          source: resolved.url,
          episodes: episodes,
          initialEpisodeIndex: index,
          initialQuality: _quality,
        ),
      ),
    );
    await _refreshProgress();
  }

  Future<void> _cycleQuality() async {
    const order = StreamQualityPrefs.defaultOrder;
    final idx = order.indexOf(_quality);
    final next = order[(idx + 1) % order.length];
    setState(() => _quality = next);
    await StreamQualityPrefs.savePreferred(next);
  }

  @override
  Widget build(BuildContext context) {
    final release = _release;
    final episodes = release.episodes;
    final recIdx = _recommendedEpisodeIndex(episodes);
    final poster = release.posterUrl ?? release.posterPreviewUrl;
    final metaParts = [
      if (release.typeLabel != null) release.typeLabel!,
      if (release.year != null) '${release.year}',
      if (release.seasonLabel != null) release.seasonLabel!,
      if (release.ageRatingLabel != null) release.ageRatingLabel!,
      release.source.shortBadge,
    ];

    return Scaffold(
      backgroundColor: NothingColors.bg,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 330,
            backgroundColor: NothingColors.surface,
            leading: IconButton(
              icon: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0x99000000),
                  shape: BoxShape.circle,
                  border: Border.all(color: NothingColors.border),
                ),
                child: const Icon(Icons.arrow_back_ios_new, size: 16),
              ),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  if (poster != null)
                    ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
                      child: Transform.scale(
                        scale: 1.15,
                        child: Image.network(
                          poster,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              Container(color: NothingColors.surface),
                        ),
                      ),
                    ),
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x6607070A),
                          Color(0xB807070A),
                          NothingColors.bg,
                        ],
                        stops: [0.0, 0.55, 1.0],
                      ),
                    ),
                  ),
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 52, 20, 20),
                      child: LayoutBuilder(
                        builder: (ctx, constraints) {
                          final wide = constraints.maxWidth > 540;
                          final posterWidget = ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              width: wide ? 150 : 108,
                              height: wide ? 215 : 156,
                              decoration: BoxDecoration(
                                color: NothingColors.card,
                                border: Border.all(color: NothingColors.border),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: poster != null
                                  ? Image.network(
                                      poster,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => const Icon(
                                          Icons.broken_image_outlined),
                                    )
                                  : const Icon(Icons.movie_outlined),
                            ),
                          );

                          final infoWidget = Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (release.isOngoing)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const NothingStatusLed(active: true),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Онгоинг',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: NothingColors.red,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              Text(
                                release.mainTitle,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: wide ? 24 : 18,
                                  fontWeight: FontWeight.w800,
                                  height: 1.15,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              if (release.englishTitle != null &&
                                  release.englishTitle!.isNotEmpty) ...[
                                const SizedBox(height: 5),
                                Text(
                                  release.englishTitle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: NothingColors.textMuted,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 10),
                              Text(
                                metaParts.join('  •  '),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: NothingColors.textMuted,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          );

                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              posterWidget,
                              const SizedBox(width: 18),
                              Expanded(child: infoWidget),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (recIdx >= 0)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: NothingColors.red,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 14,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => _playEpisode(recIdx),
                        icon: const Icon(Icons.play_arrow_rounded, size: 22),
                        label: Text(
                          (_epProgress[episodes[recIdx].id]?.positionMs ?? 0) >
                                  5000
                              ? 'Продолжить (${episodes[recIdx].ordinalLabel} серия)'
                              : 'Смотреть (${episodes[recIdx].ordinalLabel} серия)',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: NothingColors.textPrimary,
                        side: const BorderSide(color: NothingColors.border),
                        backgroundColor: NothingColors.card,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _cycleQuality,
                      icon: const Icon(Icons.hd_outlined, size: 18),
                      label: Text(
                        'Качество: $_quality',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                if (release.genres.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final g in release.genres)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: NothingColors.card,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: NothingColors.border),
                          ),
                          child: Text(
                            g,
                            style: const TextStyle(
                              fontSize: 12,
                              color: NothingColors.textMuted,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                if (release.description != null &&
                    release.description!.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Text(
                    release.description!,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.55,
                      color: NothingColors.textPrimary,
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                Row(
                  children: [
                    const Text(
                      'Серии',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: NothingColors.card,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: NothingColors.border),
                      ),
                      child: Text(
                        release.episodesTotal != null
                            ? '${episodes.length} из ${release.episodesTotal}'
                            : '${episodes.length}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: NothingColors.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 36),
                    child: Center(
                      child: ExpressiveMorphLoader(label: 'Загружаем серии...'),
                    ),
                  )
                else if (_error != null)
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: NothingColors.card,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: NothingColors.border),
                    ),
                    child: Column(
                      children: [
                        Text(
                          _error!,
                          style: const TextStyle(
                            fontSize: 13,
                            color: NothingColors.textMuted,
                          ),
                        ),
                        const SizedBox(height: 12),
                        NothingPill(
                          label: 'Повторить',
                          active: true,
                          accentRed: true,
                          onTap: _loadDetails,
                        ),
                      ],
                    ),
                  )
                else if (episodes.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      'Нет доступных серий для воспроизведения',
                      style: TextStyle(
                        fontSize: 13,
                        color: NothingColors.textMuted,
                      ),
                    ),
                  )
                else
                  _buildEpisodesGrid(episodes),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEpisodesGrid(List<CatalogEpisode> episodes) {
    return LayoutBuilder(
      builder: (ctx, constraints) {
        final cols = constraints.maxWidth >= 900
            ? 3
            : (constraints.maxWidth >= 560 ? 2 : 1);
        if (cols == 1) {
          return Column(
            children: [
              for (var i = 0; i < episodes.length; i++)
                _EpisodeCard(
                  episode: episodes[i],
                  preferredQuality: _quality,
                  progress: _epProgress[episodes[i].id],
                  onTap:
                      episodes[i].hasStream ? () => _playEpisode(i) : null,
                ),
            ],
          );
        }

        const spacing = 10.0;
        final itemWidth =
            (constraints.maxWidth - spacing * (cols - 1)) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (var i = 0; i < episodes.length; i++)
              SizedBox(
                width: itemWidth,
                child: _EpisodeCard(
                  episode: episodes[i],
                  preferredQuality: _quality,
                  progress: _epProgress[episodes[i].id],
                  onTap:
                      episodes[i].hasStream ? () => _playEpisode(i) : null,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _EpisodeCard extends StatelessWidget {
  final CatalogEpisode episode;
  final String preferredQuality;
  final WatchProgress? progress;
  final VoidCallback? onTap;

  const _EpisodeCard({
    required this.episode,
    required this.preferredQuality,
    required this.progress,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final resolved = episode.resolveStream(preferredQuality);
    final durationMin = episode.durationSeconds != null
        ? '${(episode.durationSeconds! / 60).round()} мин'
        : null;
    final watched = progress != null && progress!.ratio > 0.9;

    return Material(
      color: NothingColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: NothingColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: watched
                          ? NothingColors.border
                          : NothingColors.redSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      episode.ordinalLabel,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: watched
                            ? NothingColors.textMuted
                            : NothingColors.red,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          episode.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: watched
                                ? NothingColors.textMuted
                                : NothingColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          [
                            if (resolved != null)
                              resolved.quality
                            else
                              'Недоступно',
                            ?durationMin,
                            if (episode.hasOpeningRange) 'Пропуск OP',
                          ].join(' • '),
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: NothingColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    episode.hasStream
                        ? Icons.play_circle_fill_rounded
                        : Icons.block_outlined,
                    size: 24,
                    color: episode.hasStream
                        ? (watched
                            ? NothingColors.textMuted
                            : NothingColors.textPrimary)
                        : NothingColors.textMuted,
                  ),
                ],
              ),
            ),
            if (progress != null && progress!.ratio > 0.01)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: LinearProgressIndicator(
                  // ignore: deprecated_member_use
                  year2023: false,
                  value: progress!.ratio,
                  minHeight: 4,
                  backgroundColor: NothingColors.border,
                  color: NothingColors.red,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
