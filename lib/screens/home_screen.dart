import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../services/anidub_service.dart';
import '../services/anilibria_service.dart';
import '../services/anime_models.dart';
import '../services/animevost_service.dart';
import '../services/dreamcast_service.dart';
import '../services/library_service.dart';
import '../services/shader_manager.dart';
import '../theme/nothing_theme.dart';
import 'player_screen.dart';
import 'release_details_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _types = <String>[
    'TV',
    'MOVIE',
    'OVA',
    'ONA',
    'SPECIAL',
    'WEB',
  ];

  final _libria = AniLibriaService.instance;
  final _dream = DreamCastService.instance;
  final _anidub = AniDubService.instance;
  final _vost = AnimeVostService.instance;
  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  AnimeSource _source = AnimeSource.all;
  List<CatalogRelease> _items = const [];
  List<AniLibriaGenre> _genres = const [];
  AniLibriaSort _sort = AniLibriaSort.fresh;
  AniLibriaGenre? _selectedGenre;
  String? _selectedType;
  bool _ongoingOnly = false;

  int _currentPage = 1;
  int _totalPages = 1;
  int _totalItems = 0;
  int _requestSeq = 0;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _loadGenresIfNeeded();
    _load(reset: true);
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loading || _loadingMore || _currentPage >= _totalPages) return;
    if (_scrollCtrl.position.pixels >=
        _scrollCtrl.position.maxScrollExtent - 400) {
      _load(reset: false);
    }
  }

  Future<void> _loadGenresIfNeeded() async {
    if (_genres.isNotEmpty) return;
    try {
      final list = await _libria.fetchGenres();
      if (mounted) setState(() => _genres = list);
    } catch (_) {
      // Genres are optional for catalog browsing.
    }
  }

  bool get _hasLibriaFilters =>
      _selectedGenre != null ||
      _selectedType != null ||
      _ongoingOnly ||
      _sort != AniLibriaSort.fresh;

  bool get _hasActiveFilters =>
      _searchCtrl.text.trim().isNotEmpty || _hasLibriaFilters;

  Future<CatalogPageResult> _fetchForCurrentSource(int targetPage) async {
    final query = _searchCtrl.text.trim();

    if (_source == AnimeSource.anilibria ||
        (_source == AnimeSource.all && _hasLibriaFilters)) {
      return _libria.fetchCatalog(
        search: query,
        page: targetPage,
        limit: 24,
        sorting: _sort,
        genreId: _selectedGenre?.id,
        type: _selectedType,
        ongoingOnly: _ongoingOnly,
      );
    }

    if (_source == AnimeSource.dreamcast) {
      return _dream.fetchCatalog(
        search: query,
        page: targetPage,
        limit: 16,
      );
    }

    if (_source == AnimeSource.anidub) {
      return _anidub.fetchCatalog(
        search: query,
        page: targetPage,
        limit: 24,
      );
    }

    if (_source == AnimeSource.animevost) {
      return _vost.fetchCatalog(
        search: query,
        page: targetPage,
        limit: 24,
      );
    }

    Object? firstErr;
    CatalogPageResult? libriaPage;
    CatalogPageResult? dreamPage;
    CatalogPageResult? anidubPage;
    CatalogPageResult? vostPage;

    const empty = CatalogPageResult(
      items: [],
      currentPage: 1,
      totalPages: 1,
      total: 0,
    );

    await Future.wait([
      _libria
          .fetchCatalog(search: query, page: targetPage, limit: 12)
          .then((res) => libriaPage = res)
          .catchError((Object e) {
        firstErr ??= e;
        return empty;
      }),
      _dream
          .fetchCatalog(search: query, page: targetPage, limit: 12)
          .then((res) => dreamPage = res)
          .catchError((Object e) {
        firstErr ??= e;
        return empty;
      }),
      _anidub
          .fetchCatalog(search: query, page: targetPage, limit: 12)
          .then((res) => anidubPage = res)
          .catchError((Object e) {
        firstErr ??= e;
        return empty;
      }),
      _vost
          .fetchCatalog(search: query, page: targetPage, limit: 12)
          .then((res) => vostPage = res)
          .catchError((Object e) {
        firstErr ??= e;
        return empty;
      }),
    ]);

    if (libriaPage == null &&
        dreamPage == null &&
        anidubPage == null &&
        vostPage == null) {
      throw firstErr ?? Exception('Источники аниме недоступны');
    }

    final lists = <List<CatalogRelease>>[
      libriaPage?.items ?? const <CatalogRelease>[],
      dreamPage?.items ?? const <CatalogRelease>[],
      anidubPage?.items ?? const <CatalogRelease>[],
      vostPage?.items ?? const <CatalogRelease>[],
    ];
    final merged = <CatalogRelease>[];
    final seen = <String>{};

    final maxLen =
        lists.map((l) => l.length).reduce((x, y) => x > y ? x : y);
    for (var i = 0; i < maxLen; i++) {
      for (final list in lists) {
        if (i < list.length && seen.add(list[i].uniqueKey)) {
          merged.add(list[i]);
        }
      }
    }

    final maxPages = [
      libriaPage?.totalPages ?? 1,
      dreamPage?.totalPages ?? 1,
      anidubPage?.totalPages ?? 1,
      vostPage?.totalPages ?? 1,
    ].reduce((x, y) => x > y ? x : y);
    final total = (libriaPage?.total ?? 0) +
        (dreamPage?.total ?? 0) +
        (anidubPage?.total ?? 0) +
        (vostPage?.total ?? 0);

    return CatalogPageResult(
      items: merged,
      currentPage: targetPage,
      totalPages: query.isNotEmpty ? 1 : maxPages,
      total: total > 0 ? total : merged.length,
    );
  }

  Future<void> _load({bool reset = true}) async {
    final seq = ++_requestSeq;
    if (reset) {
      setState(() {
        _loading = true;
        _loadingMore = false;
        _error = null;
        _currentPage = 1;
      });
    } else {
      setState(() {
        _loadingMore = true;
        _error = null;
      });
    }

    final targetPage = reset ? 1 : _currentPage + 1;
    try {
      final page = await _fetchForCurrentSource(targetPage);
      if (!mounted || seq != _requestSeq) return;
      final existingKeys =
          reset ? <String>{} : _items.map((e) => e.uniqueKey).toSet();
      final appended = reset
          ? page.items
          : [
              ..._items,
              for (final item in page.items)
                if (existingKeys.add(item.uniqueKey)) item,
            ];
      setState(() {
        _items = appended;
        _currentPage = page.currentPage;
        _totalPages = page.totalPages;
        _totalItems = page.total;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _error = e.toString();
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  void _resetFilters() {
    _searchCtrl.clear();
    setState(() {
      _sort = AniLibriaSort.fresh;
      _selectedGenre = null;
      _selectedType = null;
      _ongoingOnly = false;
    });
    _load(reset: true);
  }

  void _selectSource(AnimeSource next) {
    if (_source == next) return;
    setState(() {
      _source = next;
      if (next != AnimeSource.all && next != AnimeSource.anilibria) {
        _sort = AniLibriaSort.fresh;
        _selectedGenre = null;
        _selectedType = null;
        _ongoingOnly = false;
      }
    });
    _load(reset: true);
  }

  Future<void> _pickGenre() async {
    await _loadGenresIfNeeded();
    if (!mounted) return;

    final chosenId = await showModalBottomSheet<int?>(
      context: context,
      backgroundColor: NothingColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: NothingColors.border),
      ),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.65,
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'Жанры',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    NothingPill(
                      label: 'Все жанры',
                      active: _selectedGenre == null,
                      accentRed: true,
                      onTap: () => Navigator.pop(ctx, -1),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Flexible(
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final g in _genres)
                          NothingPill(
                            label: g.name,
                            active: _selectedGenre?.id == g.id,
                            accentRed: true,
                            onTap: () => Navigator.pop(ctx, g.id),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (!mounted || chosenId == null) return;
    final nextGenre = chosenId == -1
        ? null
        : _genres.cast<AniLibriaGenre?>().firstWhere(
              (g) => g?.id == chosenId,
              orElse: () => null,
            );
    if (nextGenre?.id != _selectedGenre?.id) {
      setState(() => _selectedGenre = nextGenre);
      _load(reset: true);
    }
  }

  void _cycleSort() {
    const values = AniLibriaSort.values;
    final next = values[(_sort.index + 1) % values.length];
    setState(() => _sort = next);
    _load(reset: true);
  }

  void _cycleType() {
    if (_selectedType == null) {
      setState(() => _selectedType = _types.first);
    } else {
      final idx = _types.indexOf(_selectedType!);
      setState(() {
        _selectedType = (idx == -1 || idx + 1 >= _types.length)
            ? null
            : _types[idx + 1];
      });
    }
    _load(reset: true);
  }

  void _openSettingsSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: NothingColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: NothingColors.border),
      ),
      builder: (_) => const _ShaderSettingsSheet(),
    );
  }

  void _openQuickPlaySheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: NothingColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: NothingColors.border),
      ),
      builder: (_) => const _QuickPlaySheet(),
    );
  }

  String _sourceLabel(AnimeSource src) => switch (src) {
        AnimeSource.all => 'Все',
        AnimeSource.anilibria => 'AniLibria',
        AnimeSource.dreamcast => 'Dream Cast',
        AnimeSource.anidub => 'AniDUB',
        AnimeSource.animevost => 'AniVost',
      };

  String _sortLabel(AniLibriaSort sort) => switch (sort) {
        AniLibriaSort.fresh => 'Свежие',
        AniLibriaSort.rating => 'Рейтинг',
        AniLibriaSort.yearDesc => 'Новые',
        AniLibriaSort.yearAsc => 'Старые',
      };

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width >= 740;

    return Scaffold(
      backgroundColor: NothingColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(wide),
            _buildFilterStrip(),
            const SizedBox(height: 6),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(bool wide) {
    final searchField = TextField(
      controller: _searchCtrl,
      textInputAction: TextInputAction.search,
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _load(reset: true),
      style: const TextStyle(fontSize: 14),
      decoration: InputDecoration(
        hintText: 'Поиск аниме (Re:Zero, Наруто, Фрирен...)',
        hintStyle: const TextStyle(
          fontSize: 13.5,
          color: NothingColors.textMuted,
        ),
        filled: true,
        fillColor: NothingColors.card,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        prefixIcon: const Icon(
          Icons.search_rounded,
          size: 20,
          color: NothingColors.textMuted,
        ),
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_searchCtrl.text.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () {
                  _searchCtrl.clear();
                  _load(reset: true);
                },
              ),
            IconButton(
              icon: const Icon(Icons.arrow_forward_rounded, size: 19),
              onPressed: () => _load(reset: true),
            ),
          ],
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: NothingColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: NothingColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: NothingColors.red),
        ),
      ),
    );

    final brand = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.asset(
            'assets/icon.png',
            width: 26,
            height: 26,
            fit: BoxFit.cover,
          ),
        ),
        const SizedBox(width: 10),
        const Text(
          'NothingAnime',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: NothingColors.textPrimary,
          ),
        ),
      ],
    );

    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _HeaderIconButton(
          icon: Icons.history_rounded,
          tooltip: 'История и файлы',
          onTap: _openQuickPlaySheet,
        ),
        const SizedBox(width: 8),
        _HeaderIconButton(
          icon: Icons.auto_awesome_outlined,
          tooltip: 'Anime4K и шейдеры',
          onTap: _openSettingsSheet,
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
      child: wide
          ? Row(
              children: [
                brand,
                const SizedBox(width: 24),
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 540),
                    child: searchField,
                  ),
                ),
                const SizedBox(width: 16),
                actions,
              ],
            )
          : Column(
              children: [
                Row(
                  children: [
                    brand,
                    const Spacer(),
                    actions,
                  ],
                ),
                const SizedBox(height: 12),
                searchField,
              ],
            ),
    );
  }

  Widget _buildFilterStrip() {
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        children: [
          for (final src in AnimeSource.values) ...[
            NothingPill(
              label: _sourceLabel(src),
              active: _source == src,
              accentRed: true,
              onTap: () => _selectSource(src),
            ),
            const SizedBox(width: 8),
          ],
          if (_source == AnimeSource.all || _source == AnimeSource.anilibria) ...[
            Container(
              width: 1,
              margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              color: NothingColors.border,
            ),
            const SizedBox(width: 6),
            NothingPill(
              label: _sortLabel(_sort),
              icon: Icons.sort_rounded,
              active: _sort != AniLibriaSort.fresh,
              onTap: _cycleSort,
            ),
            const SizedBox(width: 8),
            NothingPill(
              label: 'Онгоинги',
              active: _ongoingOnly,
              accentRed: true,
              onTap: () {
                setState(() => _ongoingOnly = !_ongoingOnly);
                _load(reset: true);
              },
            ),
            const SizedBox(width: 8),
            NothingPill(
              label: _selectedGenre?.name ?? 'Жанр',
              icon: Icons.category_outlined,
              active: _selectedGenre != null,
              accentRed: true,
              onTap: _pickGenre,
            ),
            const SizedBox(width: 8),
            NothingPill(
              label: _selectedType ?? 'Тип',
              active: _selectedType != null,
              onTap: _cycleType,
            ),
          ],
          if (_hasActiveFilters) ...[
            const SizedBox(width: 8),
            NothingPill(
              label: 'Сброс',
              icon: Icons.restart_alt_rounded,
              onTap: _resetFilters,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: ExpressiveMorphLoader(label: 'Загружаем каталог...'),
      );
    }

    if (_error != null && _items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                size: 38,
                color: NothingColors.textMuted,
              ),
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: NothingColors.textMuted,
                ),
              ),
              const SizedBox(height: 16),
              NothingPill(
                label: 'Повторить',
                active: true,
                accentRed: true,
                onTap: () => _load(reset: true),
              ),
            ],
          ),
        ),
      );
    }

    if (_items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Ничего не найдено',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: NothingColors.textMuted,
              ),
            ),
            if (_hasActiveFilters) ...[
              const SizedBox(height: 14),
              NothingPill(
                label: 'Сбросить фильтры',
                active: true,
                accentRed: true,
                onTap: _resetFilters,
              ),
            ],
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: NothingColors.red,
      onRefresh: () => _load(reset: true),
      child: CustomScrollView(
        controller: _scrollCtrl,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
            sliver: SliverToBoxAdapter(
              child: Text(
                'Показано ${_items.length} из $_totalItems релизов',
                style: const TextStyle(
                  fontSize: 12,
                  color: NothingColors.textMuted,
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 220,
                childAspectRatio: 0.62,
                crossAxisSpacing: 14,
                mainAxisSpacing: 16,
              ),
              delegate: SliverChildBuilderDelegate(
                (ctx, i) => _AnimePosterCard(item: _items[i]),
                childCount: _items.length,
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: Center(
                child: _loadingMore
                    ? const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 36,
                          vertical: 16,
                        ),
                        child: LinearProgressIndicator(
                          // ignore: deprecated_member_use
                          year2023: false,
                        ),
                      )
                    : (_currentPage < _totalPages
                        ? NothingPill(
                            label: 'Загрузить ещё',
                            icon: Icons.expand_more_rounded,
                            onTap: () => _load(reset: false),
                          )
                        : const SizedBox.shrink()),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _HeaderIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: NothingColors.card,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: NothingColors.border),
            ),
            child: Icon(icon, size: 20, color: NothingColors.textPrimary),
          ),
        ),
      ),
    );
  }
}

class _AnimePosterCard extends StatefulWidget {
  final CatalogRelease item;

  const _AnimePosterCard({required this.item});

  @override
  State<_AnimePosterCard> createState() => _AnimePosterCardState();
}

class _AnimePosterCardState extends State<_AnimePosterCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final poster = item.posterPreviewUrl ?? item.posterUrl;
    final epInfo = item.episodesText ??
        (item.episodesTotal != null ? '${item.episodesTotal} эп.' : null);
    final metaLine = [
      if (item.year != null) '${item.year}',
      ?epInfo,
      if (item.typeLabel != null) item.typeLabel!,
    ].join(' • ');

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        scale: _hovered ? 1.022 : 1.0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: _hovered ? NothingColors.cardHover : NothingColors.card,
            borderRadius: BorderRadius.circular(_hovered ? 22 : 16),
            border: Border.all(
              color: _hovered ? NothingColors.red : NothingColors.border,
              width: _hovered ? 1.4 : 1.0,
            ),
            boxShadow: _hovered
                ? [
                    BoxShadow(
                      color: NothingColors.red.withValues(alpha: 0.22),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : null,
          ),
          clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ReleaseDetailsScreen(previewRelease: item),
              ),
            );
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (poster != null)
                      Image.network(
                        poster,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const Center(
                          child: Icon(Icons.broken_image_outlined),
                        ),
                      )
                    else
                      const Center(child: Icon(Icons.movie_outlined)),
                    const Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 44,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0x00000000),
                              Color(0xAA0A0A0E),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (item.isOngoing)
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xCC09090C),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: NothingColors.red),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              NothingStatusLed(active: true),
                              SizedBox(width: 5),
                              Text(
                                'Онгоинг',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xBB09090C),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: NothingColors.border),
                        ),
                        child: Text(
                          item.source.shortBadge,
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: switch (item.source) {
                              AnimeSource.dreamcast => const Color(0xFFFF6B81),
                              AnimeSource.anidub => const Color(0xFFFBBF24),
                              AnimeSource.anilibria => NothingColors.textPrimary,
                              _ => NothingColors.textMuted,
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(11, 10, 11, 11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.mainTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                        color: NothingColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      metaLine.isEmpty ? item.source.label : metaLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: NothingColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class _ShaderSettingsSheet extends StatefulWidget {
  const _ShaderSettingsSheet();

  @override
  State<_ShaderSettingsSheet> createState() => _ShaderSettingsSheetState();
}

class _ShaderSettingsSheetState extends State<_ShaderSettingsSheet> {
  UpscalePreset _upscale = ShaderManager.instance.defaultUpscale;
  AsciiMode _ascii = ShaderManager.instance.defaultAscii;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.82,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Настройки GPU и шейдеров',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 14),
            const Text(
              'Anime4K Upscaler (GPU)',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: NothingColors.textMuted,
              ),
            ),
            const SizedBox(height: 8),
            for (final preset in UpscalePreset.values)
              _ChoiceTile(
                title: preset.shortLabel,
                subtitle: preset.description,
                selected: _upscale == preset,
                onTap: () async {
                  setState(() => _upscale = preset);
                  await ShaderManager.instance.saveDefaults(upscale: preset);
                },
              ),
            const SizedBox(height: 14),
            const Text(
              'Режим ASCII-рендера',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: NothingColors.textMuted,
              ),
            ),
            const SizedBox(height: 8),
            for (final mode in AsciiMode.values)
              _ChoiceTile(
                title: mode.shortLabel,
                subtitle: mode.description,
                selected: _ascii == mode,
                onTap: () async {
                  setState(() => _ascii = mode);
                  await ShaderManager.instance.saveDefaults(ascii: mode);
                },
              ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: NothingColors.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: NothingColors.border),
              ),
              child: const Text(
                'Клавиши в плеере: A — ASCII • U — Anime4K • Q — качество • N / P — след./пред. серия • S — пропуск OP • F — полный экран',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: NothingColors.textMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickPlaySheet extends StatefulWidget {
  const _QuickPlaySheet();

  @override
  State<_QuickPlaySheet> createState() => _QuickPlaySheetState();
}

class _QuickPlaySheetState extends State<_QuickPlaySheet> {
  List<MediaEntry> _recent = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final streams = await LibraryService.instance.getRecentStreams();
    final files = await LibraryService.instance.scanLocalEntries();
    if (!mounted) return;
    setState(() {
      _recent = [...streams, ...files];
      _loading = false;
    });
  }

  Future<void> _openLocalFile() async {
    const typeGroup = XTypeGroup(
      label: 'Video files',
      extensions: ['mkv', 'mp4', 'webm', 'avi', 'mov', 'm4v', 'ts'],
    );
    final file = await openFile(acceptedTypeGroups: [typeGroup]);
    if (file == null || !mounted) return;
    Navigator.pop(context);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(title: file.name, source: file.path),
      ),
    );
  }

  Future<void> _openUrlDialog() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NothingColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: NothingColors.border),
        ),
        title: const Text('Открыть ссылку на поток'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'https://... (.m3u8 / .mp4)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: NothingColors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Смотреть'),
          ),
        ],
      ),
    );
    final url = ctrl.text.trim();
    ctrl.dispose();
    if (ok == true && url.isNotEmpty && mounted) {
      await LibraryService.instance.addRecentStream(url, url);
      if (!mounted) return;
      Navigator.pop(context);
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlayerScreen(title: url, source: url),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'История и локальные файлы',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  NothingPill(
                    label: 'Открыть файл',
                    icon: Icons.video_file_outlined,
                    active: true,
                    accentRed: true,
                    onTap: _openLocalFile,
                  ),
                  NothingPill(
                    label: 'Вставить URL',
                    icon: Icons.link_rounded,
                    onTap: _openUrlDialog,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(
                    child: CircularProgressIndicator(color: NothingColors.red),
                  ),
                )
              else if (_recent.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'История просмотров пока пуста',
                    style: TextStyle(color: NothingColors.textMuted),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _recent.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (ctx, i) {
                      final entry = _recent[i];
                      return Material(
                        color: NothingColors.card,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: const BorderSide(color: NothingColors.border),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          dense: true,
                          title: Text(
                            entry.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          trailing: const Icon(Icons.play_arrow_rounded),
                          onTap: () {
                            Navigator.pop(context);
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => PlayerScreen(
                                  title: entry.title,
                                  source: entry.source,
                                ),
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _ChoiceTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: NothingColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? NothingColors.red : NothingColors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          dense: true,
          onTap: onTap,
          title: Text(
            title,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            subtitle,
            style: const TextStyle(
              fontSize: 11.5,
              color: NothingColors.textMuted,
            ),
          ),
          trailing: NothingStatusLed(
            active: selected,
            color: selected ? NothingColors.red : NothingColors.border,
          ),
        ),
      ),
    );
  }
}
