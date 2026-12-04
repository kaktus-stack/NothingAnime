import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../services/anilibria_service.dart';
import '../services/anime_models.dart';
import '../services/animevost_service.dart';
import '../services/library_service.dart';
import '../services/shader_manager.dart';
import '../theme/nothing_theme.dart';
import 'player_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NothingColors.bg,
      body: DotGridBackground(
        child: SafeArea(
          child: Column(
            children: [
              _buildHeader(),
              Expanded(
                child: IndexedStack(
                  index: _tabIndex,
                  children: [
                    const _LibraryTab(),
                    _DiscoverTab(active: _tabIndex == 1),
                    const _ShaderLabTab(),
                  ],
                ),
              ),
              _buildBottomNav(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    const titles = ['LIBRARY', 'CATALOG', 'SHADER LAB'];
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: NothingColors.border)),
      ),
      child: Row(
        children: [
          const NothingStatusLed(active: true),
          const SizedBox(width: 10),
          const Text(
            'NOTHING//ANIME',
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 15,
              fontWeight: FontWeight.w800,
              letterSpacing: 2.2,
              color: NothingColors.textPrimary,
            ),
          ),
          const Spacer(),
          Text(
            '[ 0${_tabIndex + 1} // ${titles[_tabIndex]} ]',
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 11,
              letterSpacing: 1.4,
              color: NothingColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomNav() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: const BoxDecoration(
        color: NothingColors.surface,
        border: Border(top: BorderSide(color: NothingColors.border)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          NothingPill(
            label: 'LIBRARY',
            icon: Icons.folder_open,
            active: _tabIndex == 0,
            accentRed: true,
            onTap: () => setState(() => _tabIndex = 0),
          ),
          NothingPill(
            label: 'CATALOG',
            icon: Icons.grid_view,
            active: _tabIndex == 1,
            accentRed: true,
            onTap: () => setState(() => _tabIndex = 1),
          ),
          NothingPill(
            label: 'SHADERS',
            icon: Icons.tune,
            active: _tabIndex == 2,
            accentRed: true,
            onTap: () => setState(() => _tabIndex = 2),
          ),
        ],
      ),
    );
  }
}

class _LibraryTab extends StatefulWidget {
  const _LibraryTab();

  @override
  State<_LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends State<_LibraryTab> {
  List<String> _folders = const [];
  List<MediaEntry> _localFiles = const [];
  List<MediaEntry> _recentStreams = const [];
  final Map<String, WatchProgress?> _progress = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final folders = await LibraryService.instance.getFolders();
    final files = await LibraryService.instance.scanLocalEntries();
    final streams = await LibraryService.instance.getRecentStreams();

    final progressMap = <String, WatchProgress?>{};
    for (final e in [...streams, ...files]) {
      progressMap[e.source] =
          await LibraryService.instance.getProgress(e.source);
    }

    if (!mounted) return;
    setState(() {
      _folders = folders;
      _localFiles = files;
      _recentStreams = streams;
      _progress
        ..clear()
        ..addAll(progressMap);
      _loading = false;
    });
  }

  Future<void> _openSingleFile() async {
    const typeGroup = XTypeGroup(
      label: 'Video files',
      extensions: ['mkv', 'mp4', 'webm', 'avi', 'mov', 'm4v', 'ts'],
    );
    final file = await openFile(acceptedTypeGroups: [typeGroup]);
    if (file == null || !mounted) return;

    await _launchPlayer(
      MediaEntry(title: file.name, source: file.path),
    );
  }

  Future<void> _addFolder() async {
    final path = await getDirectoryPath();
    if (path == null) return;
    await LibraryService.instance.addFolder(path);
    await _refresh();
  }

  Future<void> _openStreamDialog() async {
    final urlCtrl = TextEditingController();
    final titleCtrl = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NothingColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: NothingColors.border),
        ),
        title: const Text(
          '[ OPEN STREAM URL ]',
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 14,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtrl,
              decoration: const InputDecoration(
                labelText: 'Title (optional)',
                hintText: 'Re:Zero S3 EP01',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: urlCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Stream URL (.m3u8 / .mp4 / Jellyfin)',
                hintText: 'https://...',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: NothingColors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('PLAY'),
          ),
        ],
      ),
    );

    final url = urlCtrl.text.trim();
    final title = titleCtrl.text.trim();
    urlCtrl.dispose();
    titleCtrl.dispose();

    if (confirmed == true && url.isNotEmpty && mounted) {
      await LibraryService.instance.addRecentStream(title, url);
      await _refresh();
      if (!mounted) return;
      await _launchPlayer(
        MediaEntry(
          title: title.isEmpty ? url : title,
          source: url,
          isNetwork: true,
        ),
      );
    }
  }

  Future<void> _launchPlayer(MediaEntry entry) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(
          title: entry.title,
          source: entry.source,
        ),
      ),
    );
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final allEntries = [..._recentStreams, ..._localFiles];

    return RefreshIndicator(
      color: NothingColors.red,
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              NothingPill(
                label: 'OPEN FILE',
                icon: Icons.play_circle_outline,
                active: true,
                accentRed: true,
                onTap: _openSingleFile,
              ),
              NothingPill(
                label: 'ADD FOLDER',
                icon: Icons.create_new_folder_outlined,
                onTap: _addFolder,
              ),
              NothingPill(
                label: 'STREAM URL',
                icon: Icons.link,
                onTap: _openStreamDialog,
              ),
            ],
          ),
          if (_folders.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text(
              'INDEXED DIRECTORIES',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 11,
                letterSpacing: 1.5,
                color: NothingColors.textMuted,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in _folders)
                  InputChip(
                    backgroundColor: NothingColors.card,
                    side: const BorderSide(color: NothingColors.border),
                    label: Text(
                      f,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                      ),
                    ),
                    onDeleted: () async {
                      await LibraryService.instance.removeFolder(f);
                      await _refresh();
                    },
                  ),
              ],
            ),
          ],
          const SizedBox(height: 20),
          Row(
            children: [
              const Text(
                'MEDIA QUEUE',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  letterSpacing: 1.5,
                  color: NothingColors.textMuted,
                ),
              ),
              const Spacer(),
              Text(
                '${allEntries.length} ITEMS',
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  color: NothingColors.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(
                child: CircularProgressIndicator(color: NothingColors.red),
              ),
            )
          else if (allEntries.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: NothingColors.card,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: NothingColors.border),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '// EMPTY LIBRARY',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Tap OPEN FILE to test local .mkv/.mp4 playback with Anime4K and live ASCII switching, or ADD FOLDER to index your anime directory.',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      height: 1.5,
                      color: NothingColors.textMuted,
                    ),
                  ),
                ],
              ),
            )
          else
            for (final item in allEntries)
              _MediaCard(
                entry: item,
                progress: _progress[item.source],
                onTap: () => _launchPlayer(item),
              ),
        ],
      ),
    );
  }
}

class _MediaCard extends StatelessWidget {
  final MediaEntry entry;
  final WatchProgress? progress;
  final VoidCallback onTap;

  const _MediaCard({
    required this.entry,
    required this.progress,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ratio = progress?.ratio ?? 0.0;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: NothingColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: NothingColors.border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    entry.isNetwork ? Icons.wifi_tethering : Icons.movie_outlined,
                    size: 18,
                    color: entry.isNetwork
                        ? NothingColors.red
                        : NothingColors.textPrimary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (entry.folderName != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: NothingColors.border),
                      ),
                      child: Text(
                        entry.folderName!,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10,
                          color: NothingColors.textMuted,
                        ),
                      ),
                    ),
                ],
              ),
              if (ratio > 0.01) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 3,
                    backgroundColor: NothingColors.border,
                    valueColor: const AlwaysStoppedAnimation(NothingColors.red),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DiscoverTab extends StatefulWidget {
  final bool active;

  const _DiscoverTab({required this.active});

  @override
  State<_DiscoverTab> createState() => _DiscoverTabState();
}

class _DiscoverTabState extends State<_DiscoverTab> {
  static const _types = <String>[
    'TV',
    'MOVIE',
    'OVA',
    'ONA',
    'SPECIAL',
    'WEB',
  ];

  final _libria = AniLibriaService.instance;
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
  bool _hasLoaded = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    if (widget.active) {
      _hasLoaded = true;
      _loadInitial();
    }
  }

  @override
  void didUpdateWidget(covariant _DiscoverTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_hasLoaded) {
      _hasLoaded = true;
      _loadInitial();
    }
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
        _scrollCtrl.position.maxScrollExtent - 360) {
      _loadNextPage();
    }
  }

  Future<void> _loadInitial() async {
    _loadGenresIfNeeded();
    await _load(reset: true);
  }

  Future<void> _loadGenresIfNeeded() async {
    if (_genres.isNotEmpty) return;
    try {
      final list = await _libria.fetchGenres();
      if (mounted) setState(() => _genres = list);
    } catch (_) {
      // Non-fatal; catalog still works without genres list.
    }
  }

  bool get _hasLibriaFilters =>
      _selectedGenre != null ||
      _selectedType != null ||
      _ongoingOnly ||
      _sort != AniLibriaSort.fresh;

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

    if (_source == AnimeSource.animevost) {
      return _vost.fetchCatalog(
        search: query,
        page: targetPage,
        limit: 24,
      );
    }

    // AnimeSource.all: query both AniLibria and AnimeVost concurrently.
    Object? libriaErr;
    Object? vostErr;
    CatalogPageResult? libriaPage;
    CatalogPageResult? vostPage;

    await Future.wait([
      _libria
          .fetchCatalog(search: query, page: targetPage, limit: 16)
          .then((res) => libriaPage = res)
          .catchError((Object e) {
        libriaErr = e;
        return const CatalogPageResult(
          items: [],
          currentPage: 1,
          totalPages: 1,
          total: 0,
        );
      }),
      _vost
          .fetchCatalog(
            search: query,
            page: targetPage,
            limit: 16,
          )
          .then((res) => vostPage = res)
          .catchError((Object e) {
        vostErr = e;
        return const CatalogPageResult(
          items: [],
          currentPage: 1,
          totalPages: 1,
          total: 0,
        );
      }),
    ]);

    if (libriaPage == null && vostPage == null) {
      throw libriaErr ?? vostErr ?? Exception('All anime sources unreachable');
    }

    final a = libriaPage?.items ?? const <CatalogRelease>[];
    final b = vostPage?.items ?? const <CatalogRelease>[];
    final merged = <CatalogRelease>[];
    final seen = <String>{};

    if (query.isNotEmpty) {
      for (final item in [...a, ...b]) {
        if (seen.add(item.uniqueKey)) merged.add(item);
      }
    } else {
      final maxLen = a.length > b.length ? a.length : b.length;
      for (var i = 0; i < maxLen; i++) {
        if (i < a.length && seen.add(a[i].uniqueKey)) merged.add(a[i]);
        if (i < b.length && seen.add(b[i].uniqueKey)) merged.add(b[i]);
      }
    }

    final maxPages = [
      libriaPage?.totalPages ?? 1,
      vostPage?.totalPages ?? 1,
    ].reduce((x, y) => x > y ? x : y);
    final total = (libriaPage?.total ?? 0) + (vostPage?.total ?? 0);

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

  Future<void> _loadNextPage() => _load(reset: false);

  bool get _hasActiveFilters =>
      _searchCtrl.text.trim().isNotEmpty || _hasLibriaFilters;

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
      if (next == AnimeSource.animevost) {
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

    // -1 = explicitly cleared ("ALL GENRES"), null = sheet dismissed without choice.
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
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      '[ GENRES // ANILIBRIA ]',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.4,
                        color: NothingColors.textMuted,
                      ),
                    ),
                    const Spacer(),
                    NothingPill(
                      label: 'ALL GENRES',
                      active: _selectedGenre == null,
                      accentRed: true,
                      onTap: () => Navigator.pop(ctx, -1),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final g in _genres)
                          NothingPill(
                            label: g.name.toUpperCase(),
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

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
          child: TextField(
            controller: _searchCtrl,
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _load(reset: true),
            decoration: InputDecoration(
              hintText: 'SEARCH ANIME (RE:ZERO / НАЗВАНИЕ)...',
              hintStyle: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                color: NothingColors.textMuted,
              ),
              filled: true,
              fillColor: NothingColors.card,
              prefixIcon: const Icon(Icons.search, size: 18),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_searchCtrl.text.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.close, size: 17),
                      onPressed: () {
                        _searchCtrl.clear();
                        _load(reset: true);
                      },
                    ),
                  IconButton(
                    icon: const Icon(Icons.arrow_forward, size: 18),
                    onPressed: () => _load(reset: true),
                  ),
                ],
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: const BorderSide(color: NothingColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: const BorderSide(color: NothingColors.border),
              ),
            ),
          ),
        ),
        SizedBox(
          height: 42,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            children: [
              for (final src in AnimeSource.values) ...[
                NothingPill(
                  label: src.shortBadge,
                  active: _source == src,
                  accentRed: true,
                  onTap: () => _selectSource(src),
                ),
                const SizedBox(width: 8),
              ],
              if (_source != AnimeSource.animevost) ...[
                NothingPill(
                  label: 'SORT: ${_sort.label}',
                  icon: Icons.sort,
                  active: _sort != AniLibriaSort.fresh,
                  onTap: _cycleSort,
                ),
                const SizedBox(width: 8),
                NothingPill(
                  label: 'ONGOING',
                  icon: Icons.live_tv,
                  active: _ongoingOnly,
                  accentRed: true,
                  onTap: () {
                    setState(() => _ongoingOnly = !_ongoingOnly);
                    _load(reset: true);
                  },
                ),
                const SizedBox(width: 8),
                NothingPill(
                  label: _selectedGenre?.name.toUpperCase() ?? 'GENRES',
                  icon: Icons.category_outlined,
                  active: _selectedGenre != null,
                  accentRed: true,
                  onTap: _pickGenre,
                ),
                const SizedBox(width: 8),
                NothingPill(
                  label: _selectedType != null
                      ? 'TYPE: $_selectedType'
                      : 'TYPE: ALL',
                  active: _selectedType != null,
                  onTap: _cycleType,
                ),
              ],
              if (_hasActiveFilters) ...[
                const SizedBox(width: 8),
                NothingPill(
                  label: 'RESET',
                  icon: Icons.restart_alt,
                  onTap: _resetFilters,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(color: NothingColors.red),
                )
              : _error != null && _items.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                                color: NothingColors.textMuted,
                              ),
                            ),
                            const SizedBox(height: 12),
                            NothingPill(
                              label: 'RETRY',
                              active: true,
                              accentRed: true,
                              onTap: () => _load(reset: true),
                            ),
                          ],
                        ),
                      ),
                    )
                  : _items.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                '[ NO RELEASES FOUND ]',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  color: NothingColors.textMuted,
                                ),
                              ),
                              if (_hasActiveFilters) ...[
                                const SizedBox(height: 12),
                                NothingPill(
                                  label: 'CLEAR FILTERS',
                                  active: true,
                                  accentRed: true,
                                  onTap: _resetFilters,
                                ),
                              ],
                            ],
                          ),
                        )
                      : RefreshIndicator(
                          color: NothingColors.red,
                          onRefresh: () => _load(reset: true),
                          child: CustomScrollView(
                            controller: _scrollCtrl,
                            slivers: [
                              SliverPadding(
                                padding:
                                    const EdgeInsets.fromLTRB(18, 4, 18, 6),
                                sliver: SliverToBoxAdapter(
                                  child: Text(
                                    'CATALOG // ${_items.length} OF $_totalItems RELEASES',
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 10,
                                      letterSpacing: 1.4,
                                      color: NothingColors.textMuted,
                                    ),
                                  ),
                                ),
                              ),
                              SliverPadding(
                                padding:
                                    const EdgeInsets.fromLTRB(18, 4, 18, 12),
                                sliver: SliverGrid(
                                  gridDelegate:
                                      const SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 210,
                                    childAspectRatio: 0.62,
                                    crossAxisSpacing: 12,
                                    mainAxisSpacing: 12,
                                  ),
                                  delegate: SliverChildBuilderDelegate(
                                    (ctx, i) => _AnimeCard(item: _items[i]),
                                    childCount: _items.length,
                                  ),
                                ),
                              ),
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 20),
                                  child: Center(
                                    child: _loadingMore
                                        ? const Padding(
                                            padding: EdgeInsets.all(12),
                                            child: CircularProgressIndicator(
                                              color: NothingColors.red,
                                            ),
                                          )
                                        : (_currentPage < _totalPages
                                            ? NothingPill(
                                                label: 'LOAD MORE',
                                                icon: Icons.expand_more,
                                                onTap: _loadNextPage,
                                              )
                                            : const SizedBox.shrink()),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
        ),
      ],
    );
  }
}

class _AnimeCard extends StatelessWidget {
  final CatalogRelease item;

  const _AnimeCard({required this.item});

  @override
  Widget build(BuildContext context) {
    final poster = item.posterPreviewUrl ?? item.posterUrl;
    final epInfo = item.episodesText ??
        (item.episodesTotal != null ? '${item.episodesTotal} EP' : null);
    final metaLine = [
      ?epInfo,
      if (item.year != null) '${item.year}',
      if (item.typeLabel != null) item.typeLabel!,
    ].join(' // ');

    return Container(
      decoration: BoxDecoration(
        color: NothingColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: NothingColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _showDetails(context),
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
                  if (item.isOngoing)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xCC000000),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: NothingColors.red),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            NothingStatusLed(active: true),
                            SizedBox(width: 5),
                            Text(
                              'ONGOING',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (item.ageRatingLabel != null)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xCC000000),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: NothingColors.border),
                        ),
                        child: Text(
                          item.ageRatingLabel!,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    bottom: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xCC000000),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: item.source == AnimeSource.anilibria
                              ? NothingColors.red
                              : NothingColors.border,
                        ),
                      ),
                      child: Text(
                        item.source.shortBadge,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.mainTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    metaLine.isEmpty ? item.source.label : metaLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10,
                      color: NothingColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showDetails(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: NothingColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: NothingColors.border),
      ),
      builder: (_) => _AnimeReleaseSheet(previewRelease: item),
    );
  }
}

class _AnimeReleaseSheet extends StatefulWidget {
  final CatalogRelease previewRelease;

  const _AnimeReleaseSheet({required this.previewRelease});

  @override
  State<_AnimeReleaseSheet> createState() => _AnimeReleaseSheetState();
}

class _AnimeReleaseSheetState extends State<_AnimeReleaseSheet> {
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
      if (widget.previewRelease.source == AnimeSource.anilibria) {
        detail = await AniLibriaService.instance
            .fetchReleaseDetails(widget.previewRelease.id);
      } else {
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
      map[ep.id] = await LibraryService.instance
          .getProgress('anilibria_ep_${ep.id}');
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
          title: '${_release.mainTitle} // EP ${ep.ordinalLabel}',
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

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      expand: false,
      builder: (ctx, scrollCtrl) => SafeArea(
        child: ListView(
          controller: scrollCtrl,
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (poster != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.network(
                      poster,
                      width: 88,
                      height: 126,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox(
                        width: 88,
                        height: 126,
                        child: Icon(Icons.broken_image_outlined),
                      ),
                    ),
                  ),
                if (poster != null) const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        release.mainTitle.toUpperCase(),
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (release.englishTitle != null &&
                          release.englishTitle!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          release.englishTitle!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: NothingColors.textMuted,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        [
                          if (release.typeLabel != null) release.typeLabel!,
                          if (release.year != null) '${release.year}',
                          if (release.seasonLabel != null) release.seasonLabel!,
                          if (release.ageRatingLabel != null)
                            release.ageRatingLabel!,
                        ].join(' // '),
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: NothingColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (recIdx >= 0)
                  NothingPill(
                    label: (_epProgress[episodes[recIdx].id]?.positionMs ?? 0) >
                            5000
                        ? 'RESUME EP ${episodes[recIdx].ordinalLabel}'
                        : 'WATCH EP ${episodes[recIdx].ordinalLabel}',
                    icon: Icons.play_arrow,
                    active: true,
                    accentRed: true,
                    onTap: () => _playEpisode(recIdx),
                  ),
                NothingPill(
                  label: 'QUALITY: $_quality',
                  icon: Icons.hd_outlined,
                  onTap: _cycleQuality,
                ),
              ],
            ),
            if (release.genres.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final g in release.genres)
                    NothingPill(label: g.toUpperCase()),
                ],
              ),
            ],
            if (release.description != null &&
                release.description!.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                release.description!,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  height: 1.5,
                  color: NothingColors.textPrimary,
                ),
              ),
            ],
            const SizedBox(height: 18),
            Text(
              '[ EPISODES // ${episodes.length}${release.episodesTotal != null ? " OF ${release.episodesTotal}" : ""} ]',
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.4,
                color: NothingColors.textMuted,
              ),
            ),
            const SizedBox(height: 10),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: CircularProgressIndicator(color: NothingColors.red),
                ),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  children: [
                    Text(
                      _error!,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        color: NothingColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 10),
                    NothingPill(
                      label: 'RETRY',
                      active: true,
                      accentRed: true,
                      onTap: _loadDetails,
                    ),
                  ],
                ),
              )
            else if (episodes.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'NO EPISODES AVAILABLE FOR STREAMING YET',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    color: NothingColors.textMuted,
                  ),
                ),
              )
            else
              for (var i = 0; i < episodes.length; i++)
                _EpisodeTile(
                  episode: episodes[i],
                  preferredQuality: _quality,
                  progress: _epProgress[episodes[i].id],
                  onTap: episodes[i].hasStream ? () => _playEpisode(i) : null,
                ),
          ],
        ),
      ),
    );
  }
}

class _EpisodeTile extends StatelessWidget {
  final CatalogEpisode episode;
  final String preferredQuality;
  final WatchProgress? progress;
  final VoidCallback? onTap;

  const _EpisodeTile({
    required this.episode,
    required this.preferredQuality,
    required this.progress,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final resolved = episode.resolveStream(preferredQuality);
    final durationMin = episode.durationSeconds != null
        ? '${(episode.durationSeconds! / 60).round()}M'
        : null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: NothingColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: NothingColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            children: [
              ListTile(
                dense: true,
                leading: NothingStatusLed(
                  active: episode.hasStream,
                  color: (progress != null && progress!.ratio > 0.9)
                      ? NothingColors.textMuted
                      : (episode.hasStream
                          ? NothingColors.red
                          : NothingColors.border),
                ),
                title: Text(
                  episode.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  [
                    if (resolved != null) resolved.quality else 'OFFLINE',
                    ?durationMin,
                    if (episode.hasOpeningRange) 'OP SKIP',
                  ].join(' // '),
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10,
                    color: NothingColors.textMuted,
                  ),
                ),
                trailing: Icon(
                  episode.hasStream
                      ? Icons.play_arrow_rounded
                      : Icons.block_outlined,
                  color: episode.hasStream
                      ? NothingColors.textPrimary
                      : NothingColors.textMuted,
                ),
              ),
              if (progress != null && progress!.ratio > 0.01)
                LinearProgressIndicator(
                  value: progress!.ratio,
                  minHeight: 2,
                  backgroundColor: NothingColors.border,
                  valueColor: const AlwaysStoppedAnimation(NothingColors.red),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShaderLabTab extends StatefulWidget {
  const _ShaderLabTab();

  @override
  State<_ShaderLabTab> createState() => _ShaderLabTabState();
}

class _ShaderLabTabState extends State<_ShaderLabTab> {
  UpscalePreset _upscale = ShaderManager.instance.defaultUpscale;
  AsciiMode _ascii = ShaderManager.instance.defaultAscii;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        const Text(
          'DEFAULT UPSCALER (ANIME4K V4 GLSL)',
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 11,
            letterSpacing: 1.5,
            color: NothingColors.textMuted,
          ),
        ),
        const SizedBox(height: 10),
        for (final preset in UpscalePreset.values)
          _PresetTile(
            title: preset.shortLabel,
            subtitle: preset.description,
            selected: _upscale == preset,
            onTap: () async {
              setState(() => _upscale = preset);
              await ShaderManager.instance.saveDefaults(upscale: preset);
            },
          ),
        const SizedBox(height: 20),
        const Text(
          'DEFAULT RENDER MODE (ASCII SHADER)',
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 11,
            letterSpacing: 1.5,
            color: NothingColors.textMuted,
          ),
        ),
        const SizedBox(height: 10),
        for (final mode in AsciiMode.values)
          _PresetTile(
            title: mode.shortLabel,
            subtitle: mode.description,
            selected: _ascii == mode,
            onTap: () async {
              setState(() => _ascii = mode);
              await ShaderManager.instance.saveDefaults(ascii: mode);
            },
          ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: NothingColors.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: NothingColors.border),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '// DESKTOP HOTKEYS IN PLAYER',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 8),
              Text(
                'A        Cycle ASCII (OFF / MONO / COLOR)\n'
                'U        Cycle Anime4K (OFF / ECO / BALANCED / ULTRA)\n'
                'Q        Cycle HLS Quality (1080P / 720P / 480P)\n'
                'N / P    Next / Previous Episode\n'
                'SPACE    Play / Pause\n'
                'S        Skip OP / +85s\n'
                'LEFT/RT  Seek -10s / +10s\n'
                'F        Toggle Fullscreen\n'
                'M        Mute / Unmute',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  height: 1.6,
                  color: NothingColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PresetTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _PresetTile({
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
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? NothingColors.red : NothingColors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: onTap,
          title: Text(
            title,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            subtitle,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 11,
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
