import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../services/anilist_service.dart';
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
    const titles = ['LIBRARY', 'ANILIST', 'SHADER LAB'];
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
  final _service = AniListService();
  final _searchCtrl = TextEditingController();
  List<AnimeMetadata> _items = const [];
  bool _loading = false;
  bool _hasLoaded = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.active) {
      _hasLoaded = true;
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant _DiscoverTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_hasLoaded) {
      _hasLoaded = true;
      _load();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load([String? query]) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _service.fetchAnime(search: query);
      if (!mounted) return;
      setState(() {
        _items = list;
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

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
          child: TextField(
            controller: _searchCtrl,
            onSubmitted: _load,
            decoration: InputDecoration(
              hintText: 'SEARCH ANILIST (E.G. RE:ZERO)...',
              hintStyle: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                color: NothingColors.textMuted,
              ),
              filled: true,
              fillColor: NothingColors.card,
              prefixIcon: const Icon(Icons.search, size: 18),
              suffixIcon: IconButton(
                icon: const Icon(Icons.arrow_forward, size: 18),
                onPressed: () => _load(_searchCtrl.text),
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
        Expanded(
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(color: NothingColors.red),
                )
              : _error != null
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
                              onTap: () => _load(_searchCtrl.text),
                            ),
                          ],
                        ),
                      ),
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 210,
                        childAspectRatio: 0.64,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                      ),
                      itemCount: _items.length,
                      itemBuilder: (ctx, i) => _AnimeCard(item: _items[i]),
                    ),
        ),
      ],
    );
  }
}

class _AnimeCard extends StatelessWidget {
  final AnimeMetadata item;

  const _AnimeCard({required this.item});

  @override
  Widget build(BuildContext context) {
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
                  if (item.coverUrl != null)
                    Image.network(
                      item.coverUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const Center(
                        child: Icon(Icons.broken_image_outlined),
                      ),
                    )
                  else
                    const Center(child: Icon(Icons.movie_outlined)),
                  if (item.averageScore != null)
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
                          border: Border.all(color: NothingColors.red),
                        ),
                        child: Text(
                          '${item.averageScore}%',
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10,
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
                    item.title,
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
                    '${item.episodes ?? "?"} EP // ${item.seasonYear ?? "TBA"}',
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
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.title.toUpperCase(),
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (item.nativeTitle != null) ...[
                const SizedBox(height: 4),
                Text(
                  item.nativeTitle!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: NothingColors.textMuted,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final g in item.genres)
                    NothingPill(label: g.toUpperCase()),
                ],
              ),
              if (item.description != null && item.description!.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  item.description!,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    height: 1.5,
                    color: NothingColors.textPrimary,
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
                'SPACE    Play / Pause\n'
                'S        +85s OP Skip\n'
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
