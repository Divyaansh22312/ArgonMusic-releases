import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../core/database/app_database.dart';
import '../../core/services/system_integration_service.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_colors.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/glass_container.dart';
import '../../domain/auth/youtube_auth_service.dart';
import '../../domain/auth/youtube_library_sync_service.dart';
import '../../domain/downloads/download_manager.dart';
import '../../domain/models/music_models.dart';
import '../../domain/smart_playlists/smart_playlist_models.dart';
import '../controllers/player_controller.dart';
import '../widgets/common/offline_badge.dart';
import '../widgets/common/argon_flow_header.dart';
import '../widgets/common/swipeable_track_row.dart';
import '../widgets/library/playlist_folder_tree_view.dart';
import '../widgets/player/track_context_menu.dart';
import '../widgets/playlists/animated_playlist_cover.dart';
import '../widgets/playlists/playlist_cover_customizer_sheet.dart';
import '../widgets/playlists/playlist_manager_sheet.dart';
import '../widgets/settings/youtube_playlist_import_dialog.dart';

class LibraryScreen extends StatefulWidget {
  final PlayerController controller;
  final ValueChanged<dynamic>? onOpenDetail;

  const LibraryScreen({
    super.key,
    required this.controller,
    this.onOpenDetail,
  });

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  static String _persistedActiveTab = 'Playlists';

  ArgonThemeData get theme => ArgonTheme.of(context);
  late String _activeTab;
  final List<String> _tabs = const ['Playlists', 'Smart Playlists', 'Albums', 'Artists', 'Liked Songs', 'Downloads', 'Local Folders', 'History'];
  bool _onlyLosslessLocalFilter = false;
  bool? _hasStoragePermission;
  String _searchQuery = '';
  bool _isGridView = true;
  bool _isTreeView = false;
  String _sortMode = 'Recent'; // Recent, A-Z
  final ScrollController _libraryScrollCtrl = ScrollController();
  final ValueNotifier<double> _libraryScrollOffset = ValueNotifier<double>(0.0);

  void _onLibraryScroll() {
    if (_libraryScrollCtrl.hasClients) {
      _libraryScrollOffset.value = _libraryScrollCtrl.offset;
    }
  }

  List<String> get _configuredFolders {
    return AppSettings().libraryFolders.where((f) {
      if (f == r'D:\Music\FLAC' && !Directory(f).existsSync()) return false;
      return true;
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    _libraryScrollCtrl.addListener(_onLibraryScroll);
    _activeTab = _persistedActiveTab;
    widget.controller.localProvider.syncWithSettings(replaceExisting: true);
    if (!Platform.environment.containsKey('FLUTTER_TEST') &&
        widget.controller.localProvider.libraryPaths.isNotEmpty &&
        widget.controller.localProvider.scannedTracks.isEmpty) {
      unawaited(widget.controller.localProvider.scanLibrary());
    }
    if (!kIsWeb && Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST')) {
      unawaited(_refreshPermissionState());
    }
    YouTubeLibrarySyncService.instance.bindDatabase(widget.controller.database);
    YouTubeLibrarySyncService.instance.addListener(_onLibrarySyncChanged);
    if (!Platform.environment.containsKey('FLUTTER_TEST') && YouTubeAuthService().isAuthenticated) {
      unawaited(YouTubeLibrarySyncService.instance.syncNow(widget.controller.database));
    }
  }

  void _onLibrarySyncChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _libraryScrollCtrl.removeListener(_onLibraryScroll);
    _libraryScrollCtrl.dispose();
    _libraryScrollOffset.dispose();
    YouTubeLibrarySyncService.instance.removeListener(_onLibrarySyncChanged);
    super.dispose();
  }

  Widget _buildAccountLibrarySyncBanner() {
    final auth = YouTubeAuthService();
    if (!auth.isAuthenticated) return const SizedBox.shrink();
    final sync = YouTubeLibrarySyncService.instance;
    final last = sync.lastResult;
    final label = sync.isSyncing
        ? 'Syncing your playlists, albums & liked songs...'
        : (last != null ? last.toUserMessage() : 'Sync your account library');

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        key: const Key('library_account_sync_banner'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: theme.surfaceCard,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.borderSubtle),
        ),
        child: Row(
          children: [
            if (sync.isSyncing)
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2, color: theme.accent),
              )
            else
              Icon(
                (last?.hasError ?? false) ? Icons.sync_problem_rounded : Icons.cloud_done_outlined,
                size: 16,
                color: (last?.hasError ?? false) ? const Color(0xFFEF4444) : theme.accent,
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: theme.textSecondary, fontWeight: FontWeight.w500),
              ),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: theme.accent,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.sync_rounded, size: 15),
              label: Text(sync.isSyncing ? 'Syncing' : 'Sync', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              onPressed: sync.isSyncing
                  ? null
                  : () => unawaited(sync.syncNow(widget.controller.database, force: true)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _refreshPermissionState() async {
    final perms = await SystemIntegrationService.instance.checkPermissions();
    if (mounted) {
      setState(() => _hasStoragePermission = perms['storage'] == true);
    }
  }

  void _showCreatePlaylistDialog() {
    final titleController = TextEditingController();
    final descController = TextEditingController();
    const swatches = <Color>[
      Color(0xFF6366F1),
      Color(0xFFEC4899),
      Color(0xFF10B981),
      Color(0xFFF59E0B),
      Color(0xFF38BDF8),
      Color(0xFF8B5CF6),
    ];
    Color selectedColor = theme.accent;

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) => AlertDialog(
            backgroundColor: theme.surfaceCard,
            shape: RoundedRectangleBorder(
              borderRadius: ArgonRadii.radiusLg,
              side: BorderSide(color: theme.borderLight),
            ),
            title: Text("Create New Playlist", style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.bold)),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: titleController,
                    autofocus: true,
                    style: TextStyle(color: theme.textPrimary),
                    decoration: InputDecoration(
                      hintText: "Playlist Name",
                      hintStyle: TextStyle(color: theme.textMuted),
                      enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: theme.borderSubtle)),
                      focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: theme.accent)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descController,
                    style: TextStyle(color: theme.textPrimary, fontSize: 13),
                    decoration: InputDecoration(
                      hintText: "Description (optional)",
                      hintStyle: TextStyle(color: theme.textMuted),
                      enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: theme.borderSubtle)),
                      focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: theme.accent)),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    "ACCENT TINT",
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.0,
                      color: theme.textMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    children: [theme.accent, ...swatches].map((col) {
                      final isSel = selectedColor.toARGB32() == col.toARGB32();
                      return GestureDetector(
                        onTap: () => setDlgState(() => selectedColor = col),
                        child: Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: col,
                            shape: BoxShape.circle,
                            border: isSel
                                ? Border.all(color: Colors.white, width: 2.2)
                                : Border.all(color: Colors.white.withValues(alpha: 0.2), width: 1),
                          ),
                          child: isSel
                              ? const Icon(Icons.check_rounded, size: 15, color: Colors.white)
                              : null,
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text("Cancel", style: TextStyle(color: theme.textSecondary)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.accent,
                  foregroundColor: theme.playButtonForeground,
                ),
                onPressed: () async {
                  final name = titleController.text.trim();
                  final desc = descController.text.trim();
                  final nav = Navigator.of(dialogContext);
                  if (name.isNotEmpty) {
                    final id = "pl_${DateTime.now().millisecondsSinceEpoch}";
                    await widget.controller.database.createPlaylist(
                      id: id,
                      name: name,
                      description: desc.isNotEmpty
                          ? desc
                          : "Created by ${AppSettings().effectiveCreatorName}",
                      colorValue: selectedColor.toARGB32(),
                      iconCode: Icons.music_note_rounded.codePoint,
                    );
                    if (mounted) setState(() {});
                  }
                  nav.pop();
                },
                child: const Text("Create", style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        );
      },
    ).whenComplete(() {
      titleController.dispose();
      descController.dispose();
    });
  }

  Future<void> _showImportYouTubePlaylistDialog() async {
    await YouTubePlaylistImportDialog.show(context, widget.controller);
    if (mounted) {
      setState(() {});
    }
  }

  void _showRenamePlaylistDialog(LocalPlaylist pl) {
    final titleController = TextEditingController(text: pl.name);
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: theme.surfaceCard,
          shape: RoundedRectangleBorder(
            borderRadius: ArgonRadii.radiusLg,
            side: BorderSide(color: theme.borderLight),
          ),
          title: Text("Rename Playlist", style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.bold)),
          content: TextField(
            controller: titleController,
            autofocus: true,
            style: TextStyle(color: theme.textPrimary),
            decoration: InputDecoration(
              hintText: "New Playlist Name",
              hintStyle: TextStyle(color: theme.textMuted),
              enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: theme.borderSubtle)),
              focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: theme.accent)),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text("Cancel", style: TextStyle(color: theme.textSecondary)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.accent,
                foregroundColor: theme.playButtonForeground,
              ),
              onPressed: () async {
                final newName = titleController.text.trim();
                final nav = Navigator.of(dialogContext);
                if (newName.isNotEmpty) {
                  await widget.controller.database.renamePlaylist(pl.id, newName);
                  if (mounted) setState(() {});
                }
                nav.pop();
              },
              child: const Text("Save", style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    ).whenComplete(titleController.dispose);
  }

  void _confirmDeletePlaylist(LocalPlaylist pl) {
    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: theme.surfaceCard,
          shape: RoundedRectangleBorder(
            borderRadius: ArgonRadii.radiusLg,
            side: BorderSide(color: theme.borderLight),
          ),
          title: Text("Delete \"${pl.name}\"?", style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.bold)),
          content: Text(
            "This will delete the local playlist from SQLite storage. Audio files will not be deleted.",
            style: TextStyle(color: theme.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text("Cancel", style: TextStyle(color: theme.textSecondary)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: ArgonColors.error,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final nav = Navigator.of(dialogContext);
                await widget.controller.database.deletePlaylist(pl.id);
                if (mounted) setState(() {});
                nav.pop();
              },
              child: const Text("Delete", style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }

  Future<void> _pickMusicFolder() async {
    if (!kIsWeb && Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST')) {
      final safResult = await SystemIntegrationService.instance.pickAndPersistLocalFolder();
      if (safResult != null && (safResult['path'] ?? '').isNotEmpty) {
        // Also request READ_MEDIA_AUDIO opportunistically for MediaStore metadata enrichment
        unawaited(SystemIntegrationService.instance.requestPermissions());
        await _addAndScanFolder(safResult['path']!);
        return;
      }
    }

    final path = await FilePicker.getDirectoryPath();
    if (path != null && path.trim().isNotEmpty) {
      await _addAndScanFolder(path);
    }
  }

  Future<void> _addAndScanFolder(String path) async {
    AppSettings().addLibraryFolder(path);
    widget.controller.localProvider.addDirectory(path);
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Scanning $path for audio files...")),
      );
    }
    final count = await widget.controller.localProvider.scanLibrary();
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(content: Text("Added folder & found $count local audio file${count == 1 ? '' : 's'}.")),
        );
    }
  }

  Future<void> _rescanLocalFolders({bool requestPermissionOnAndroid = true}) async {
    if (requestPermissionOnAndroid && !kIsWeb && Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST')) {
      final perms = await SystemIntegrationService.instance.requestPermissions();
      if (mounted) {
        setState(() => _hasStoragePermission = perms['storage'] == true);
      }
    }
    final count = await widget.controller.localProvider.syncFoldersAndScan(replaceExisting: true);
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Scan complete: $count local audio file${count == 1 ? '' : 's'} visible.")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 600;
    final horizontalPad = isMobile ? 16.0 : 28.0;
    final useArgonFlow = _activeTab == 'Liked Songs' ||
        _activeTab == 'Local Folders' ||
        _activeTab == 'History' ||
        _activeTab == 'Smart Playlists';

    return ArgonFlowBackdrop(
      scrollOffset: _libraryScrollOffset,
      accentColor: _activeTab == 'Liked Songs'
          ? const Color(0xFFE11D48)
          : (_activeTab == 'Local Folders'
              ? const Color(0xFF0EA5E9)
              : theme.accent),
      baseColor: theme.background,
      enabled: useArgonFlow,
      child: SingleChildScrollView(
      controller: _libraryScrollCtrl,
      physics: AppSettings().scrollPhysics,
      padding: EdgeInsets.fromLTRB(horizontalPad, 20, horizontalPad, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header with Create button
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (AppSettings().appleFluidUiMode)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 3),
                        child: Text(
                          'LIBRARY',
                          key: Key('apple_library_eyebrow'),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.8,
                            color: Color(0xFFFA2D48),
                          ),
                        ),
                      ),
                    Text(
                      AppSettings().appleFluidUiMode ? "Library" : "Your Library",
                      style: AppSettings().appleFluidUiMode
                          ? ArgonTypography.heroTitleOf(context).copyWith(
                              fontSize: isMobile ? 32 : 40,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -1.4,
                            )
                          : AppSettings().minimalistMode
                              ? ArgonTypography.heroTitleOf(context).copyWith(
                                  fontSize: isMobile ? 22 : 26,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.3,
                                )
                              : ArgonTypography.heroTitleOf(context).copyWith(fontSize: isMobile ? 24 : 28),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      "Playlists, offline downloads & local lossless collection",
                      style: TextStyle(fontSize: 12.5, color: theme.textSecondary),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(Icons.add_rounded, color: theme.textPrimary, size: 24),
                    tooltip: "Create Playlist in SQLite",
                    onPressed: _showCreatePlaylistDialog,
                  ),
                  IconButton(
                    icon: Icon(Icons.playlist_add_rounded, color: theme.accent, size: 24),
                    tooltip: "Import Online Playlist",
                    onPressed: _showImportYouTubePlaylistDialog,
                  ),
                  IconButton(
                    key: const Key('library_playlist_backup_manager_button'),
                    icon: Icon(Icons.backup_rounded, color: theme.accent, size: 22),
                    tooltip: "Backup, Restore & Manage 1k+ Playlists (JSON / M3U8 / CSV)",
                    onPressed: () => PlaylistBackupManagerSheet.show(
                      context,
                      widget.controller,
                      onLibraryUpdated: () {
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.folder_open_rounded, color: theme.textSecondary, size: 20),
                    tooltip: "Scan Local Music Folder",
                    onPressed: _pickMusicFolder,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Quick-Access Library Navigation Rows (Downloads / Local Music / Liked Songs)
          _buildLibraryQuickRows(),
          const SizedBox(height: 16),

          // Category Tabs
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: AppSettings().scrollPhysics,
            child: Row(
              children: _tabs.map((tab) {
                final isSelected = _activeTab == tab;
                final isAppleUi = AppSettings().appleFluidUiMode;
                final isMinHairline = AppSettings().isMinimalistHairline;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InkWell(
                    onTap: () => setState(() {
                      _activeTab = tab;
                      _persistedActiveTab = tab;
                    }),
                    borderRadius: ArgonRadii.radiusPill,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        gradient: isAppleUi && isSelected
                            ? const LinearGradient(colors: [Color(0xFFFA2D48), Color(0xFFD61E3A)])
                            : null,
                        color: isAppleUi
                            ? (isSelected ? null : theme.surfaceCard.withValues(alpha: 0.72))
                            : (isMinHairline
                                ? (isSelected ? theme.textPrimary.withValues(alpha: 0.09) : Colors.transparent)
                                : (isSelected ? theme.accent : theme.surfaceCard)),
                        borderRadius: ArgonRadii.radiusPill,
                        border: Border.all(
                          color: isAppleUi
                              ? (isSelected ? const Color(0xFFFA2D48) : Colors.white.withValues(alpha: 0.14))
                              : (isMinHairline
                                  ? theme.textPrimary.withValues(alpha: isSelected ? 0.28 : 0.10)
                                  : (isSelected ? theme.accent : theme.borderSubtle)),
                          width: isMinHairline ? 0.8 : 1,
                        ),
                        boxShadow: isAppleUi && isSelected
                            ? [
                                BoxShadow(
                                  color: const Color(0xFFFA2D48).withValues(alpha: 0.28),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ]
                            : null,
                      ),
                      child: Text(
                        tab,
                        style: TextStyle(
                          fontFamily: ArgonTypography.fontFamily,
                          fontSize: 12,
                          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isAppleUi && isSelected
                              ? Colors.white
                              : (isMinHairline
                                  ? (isSelected ? theme.textPrimary : theme.textSecondary)
                                  : (isSelected ? theme.playButtonForeground : theme.textSecondary)),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 18),

          // Filter & view bar for Playlists
          if (_activeTab == 'Playlists') ...[
            _buildPlaylistFilterBar(),
            const SizedBox(height: 16),
          ],

          // Tab views
          if (_activeTab == 'Playlists')
            _buildPlaylistsGrid()
          else if (_activeTab == 'Smart Playlists')
            _buildSmartPlaylistsTab()
          else if (_activeTab == 'Albums')
            _buildAlbumsTab()
          else if (_activeTab == 'Artists')
            _buildArtistsTab()
          else if (_activeTab == 'Liked Songs')
            _buildLikedSongs()
          else if (_activeTab == 'Downloads')
            _buildDownloads()
          else if (_activeTab == 'Local Folders')
            _buildLocalFolders()
          else
            _buildHistory(),
        ],
      ),
    ),
    );
  }

  Widget _buildLibraryQuickRows() {
    final dlCount = DownloadManager().completedTasks.length;
    final localCount = widget.controller.localProvider.scannedTracks.length;
    return FutureBuilder<List<dynamic>>(
      future: widget.controller.database.getAllLikedTracks(),
      builder: (context, snap) {
        final likedCount = snap.hasData ? snap.data!.length : 0;
        final isRoyal = theme.themeId == 'royal_aurum';
        final isAppleUi = AppSettings().appleFluidUiMode;
        final isMinHairline = AppSettings().isMinimalistHairline;
        final surface = isRoyal
            ? const Color(0xFF2B0B15).withValues(alpha: 0.82)
            : (isAppleUi
                ? Color.lerp(theme.surfaceCard, const Color(0xFFFA2D48), 0.10)!.withValues(alpha: 0.82)
                : (isMinHairline
                    ? theme.surfaceCard.withValues(alpha: theme.isLight ? 0.88 : 0.60)
                    : theme.surfaceCard.withValues(alpha: 0.65)));

        Widget buildRow({
          required IconData icon,
          required String title,
          required String badge,
          required VoidCallback onTap,
        }) {
          return InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(
                    icon,
                    size: 21,
                    color: isRoyal
                        ? theme.accent
                        : (isAppleUi ? const Color(0xFFFA2D48) : theme.textPrimary),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontFamily: ArgonTypography.fontFamily,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: theme.textPrimary,
                      ),
                    ),
                  ),
                  if (badge.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Text(
                        badge,
                        style: TextStyle(fontSize: 12, color: theme.textMuted),
                      ),
                    ),
                  Icon(Icons.chevron_right_rounded, size: 20, color: theme.textMuted),
                ],
              ),
            ),
          );
        }

        return Container(
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isRoyal ? theme.accent.withValues(alpha: 0.28) : theme.borderSubtle,
            ),
          ),
          child: Column(
            children: [
              buildRow(
                icon: Icons.download_rounded,
                title: 'Downloads',
                badge: dlCount > 0 ? '$dlCount' : '',
                onTap: () => setState(() {
                  _activeTab = 'Downloads';
                  _persistedActiveTab = 'Downloads';
                }),
              ),
              Divider(height: 1, color: theme.dividerColor),
              buildRow(
                icon: Icons.folder_rounded,
                title: 'Local Music',
                badge: localCount > 0 ? '$localCount' : '',
                onTap: () => setState(() {
                  _activeTab = 'Local Folders';
                  _persistedActiveTab = 'Local Folders';
                }),
              ),
              Divider(height: 1, color: theme.dividerColor),
              buildRow(
                icon: Icons.favorite_rounded,
                title: 'Liked Songs',
                badge: likedCount > 0 ? '$likedCount' : '',
                onTap: () => setState(() {
                  _activeTab = 'Liked Songs';
                  _persistedActiveTab = 'Liked Songs';
                }),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPlaylistFilterBar() {
    return Row(
      children: [
        Expanded(
          child: Container(
            height: 38,
            decoration: BoxDecoration(
              color: theme.surfaceCard,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: TextField(
              onChanged: (val) => setState(() => _searchQuery = val.trim().toLowerCase()),
              style: TextStyle(color: theme.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                hintText: 'Filter playlists...',
                hintStyle: TextStyle(color: theme.textMuted, fontSize: 12.5),
                prefixIcon: Icon(Icons.search_rounded, size: 18, color: theme.textMuted),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 9),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        InkWell(
          onTap: () => setState(() => _sortMode = _sortMode == 'Recent' ? 'A-Z' : 'Recent'),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: theme.surfaceCard,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.sort_rounded, size: 16, color: theme.accent),
                const SizedBox(width: 4),
                Text(
                  _sortMode,
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: theme.textPrimary),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        Tooltip(
          message: 'Folder Tree View',
          child: InkWell(
            key: const Key('library_folder_tree_toggle'),
            onTap: () {
              setState(() => _isTreeView = !_isTreeView);
              AppSettings().setLibraryPlaylistsLayout(_isTreeView ? 'tree' : 'grid');
            },
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: 38,
              width: 38,
              decoration: BoxDecoration(
                color: _isTreeView ? theme.accent.withValues(alpha: 0.22) : theme.surfaceCard,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: _isTreeView ? theme.accent : theme.borderSubtle,
                ),
              ),
              child: Icon(
                Icons.account_tree_rounded,
                size: 18,
                color: _isTreeView ? theme.accent : theme.textSecondary,
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        InkWell(
          onTap: () => setState(() {
            _isTreeView = false;
            _isGridView = !_isGridView;
          }),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            height: 38,
            width: 38,
            decoration: BoxDecoration(
              color: theme.surfaceCard,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Icon(
              _isGridView ? Icons.view_list_rounded : Icons.grid_view_rounded,
              size: 18,
              color: theme.textSecondary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPlaylistsGrid() {
    final importActionRow = Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              key: const Key('playlists_tab_import_button'),
              onTap: _showImportYouTubePlaylistDialog,
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      theme.accent.withValues(alpha: 0.20),
                      theme.accent.withValues(alpha: 0.08),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: theme.accent.withValues(alpha: 0.42)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.playlist_add_rounded, color: theme.accent, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Import Playlist',
                            style: TextStyle(
                              color: theme.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                          ),
                          Text(
                            'Paste a playlist link or M3U file',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: theme.textSecondary, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.arrow_forward_rounded, size: 17, color: theme.accent),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          InkWell(
            onTap: _showCreatePlaylistDialog,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: theme.surfaceCard,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: theme.borderSubtle),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add_rounded, color: theme.textPrimary, size: 20),
                  const SizedBox(height: 2),
                  Text(
                    'New',
                    style: TextStyle(
                      color: theme.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildAccountLibrarySyncBanner(),
        importActionRow,
        StreamBuilder<List<LocalPlaylist>>(
          stream: widget.controller.database.watchAllPlaylists(),
          builder: (context, snapshot) {
            var playlists = List<LocalPlaylist>.from(snapshot.data ?? []);
            if (_searchQuery.isNotEmpty) {
              playlists = playlists.where((p) => p.name.toLowerCase().contains(_searchQuery)).toList();
            }
            if (_sortMode == 'A-Z') {
              playlists.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
            }

            if (_isTreeView) {
              final domainPlaylists = playlists
                  .map((p) => Playlist(
                        id: p.id,
                        title: p.name,
                        description: p.description ?? '',
                        sourceProviderId: 'local',
                        tracks: const [],
                      ))
                  .toList();
              return PlaylistFolderTreeView(
                playlists: domainPlaylists,
                onOpenPlaylist: (pl) {
                  final match = playlists.firstWhere(
                    (e) => e.id == pl.id,
                    orElse: () => playlists.first,
                  );
                  widget.onOpenDetail?.call(match);
                },
              );
            }

            if (!_isGridView) {
              return ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: playlists.length + 1,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return GlassContainer(
                      useBackdropFilter: false,
                      borderRadius: ArgonRadii.radiusMd,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      onTap: () => setState(() => _activeTab = 'Liked Songs'),
                      child: Row(
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              gradient: theme.accentGradient,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(Icons.favorite_rounded, color: theme.playButtonForeground),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Liked Songs', style: TextStyle(fontWeight: FontWeight.w700, color: theme.textPrimary)),
                                Text('Your favorite tracks', style: TextStyle(fontSize: 12, color: theme.textSecondary)),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded, color: theme.textMuted),
                        ],
                      ),
                    );
                  }
                  final pl = playlists[index - 1];
                  return GlassContainer(
                    useBackdropFilter: false,
                    borderRadius: ArgonRadii.radiusMd,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    onTap: () => widget.onOpenDetail?.call(
                      Playlist(
                        id: pl.id,
                        title: pl.name,
                        description: pl.description,
                        sourceProviderId: pl.id.startsWith('yt_pl_') ? 'youtube' : 'local',
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: Color(pl.colorValue).withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(Icons.queue_music_rounded, color: Color(pl.colorValue)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(pl.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: theme.textPrimary)),
                              Text(
                                AppSettings().formatPlaylistCreatorDescription(pl.description),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: theme.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.edit_rounded, size: 18, color: theme.textMuted),
                          onPressed: () => _showRenamePlaylistDialog(pl),
                        ),
                      ],
                    ),
                  );
                },
              );
            }

            return LayoutBuilder(
              builder: (context, constraints) {
                final crossAxisCount = constraints.maxWidth > 950 ? 4 : (constraints.maxWidth > 650 ? 3 : 2);
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: crossAxisCount,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                    childAspectRatio: 0.82,
                  ),
                  itemCount: playlists.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return _buildLikedSongsCard();
                    }
                    final pl = playlists[index - 1];
                    return _buildDatabasePlaylistCard(pl);
                  },
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildLikedSongsCard() {
    return StreamBuilder<List<LocalLikedTrack>>(
      stream: widget.controller.database.watchAllLikedTracks(),
      builder: (context, snapshot) {
        final likedList = snapshot.data ?? [];
        final count = likedList.length;
        final coverUrls = likedList
            .map((t) => t.coverUrl ?? '')
            .where((u) => u.isNotEmpty)
            .take(4)
            .toList();
        return GlassContainer(
          useBackdropFilter: false,
          padding: const EdgeInsets.all(14),
          borderRadius: ArgonRadii.radiusLg,
          onTap: () => setState(() => _activeTab = 'Liked Songs'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: AnimatedPlaylistCover(
                  playlistId: 'liked_songs',
                  title: 'Liked Songs',
                  trackCoverUrls: coverUrls,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                "Liked Songs",
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: theme.textPrimary),
              ),
              const SizedBox(height: 4),
              Text("$count tracks", style: TextStyle(fontSize: 12, color: theme.textSecondary)),
            ],
          ),
        );
      },
    );
  }

  Future<List<Track>> _evaluateSmartPlaylist(SmartPlaylistDefinition def) async {
    final liked = await widget.controller.database.getAllLikedTracks();
    final history = await widget.controller.database.getAllListeningHistory();
    final playCounts = <String, int>{};
    for (final h in history) {
      playCounts[h.trackId] = (playCounts[h.trackId] ?? 0) + 1;
    }
    final tracksPool = <Track>[];
    final seenIds = <String>{};
    for (final l in liked) {
      if (seenIds.add(l.trackId)) {
        tracksPool.add(Track(
          id: l.trackId,
          title: l.title,
          artistName: l.artistName,
          albumName: l.albumName.isNotEmpty ? l.albumName : 'Single',
          coverUrl: l.coverUrl,
          durationMs: l.durationMs,
          sourceProviderId: l.sourceProviderId,
          isLossless: l.isLossless,
        ));
      }
    }
    for (final h in history) {
      if (seenIds.add(h.trackId)) {
        tracksPool.add(Track(
          id: h.trackId,
          title: h.title,
          artistName: h.artistName,
          albumName: h.albumName ?? 'Single',
          coverUrl: h.coverUrl,
          durationMs: h.durationMs,
          sourceProviderId: h.sourceProviderId,
          isLossless: true,
        ));
      }
    }
    return SmartPlaylistEngine.evaluate(
      tracks: tracksPool,
      definition: def,
      playCounts: playCounts,
    );
  }

  Widget _buildSmartPlaylistsTab() {
    final definitions = SmartPlaylistDefinition.builtInDefinitions;
    final hideBadges = AppSettings().isMinimalistBadgesHidden;
    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth > 950 ? 4 : (constraints.maxWidth > 650 ? 3 : 2);
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: 16,
            mainAxisSpacing: 16,
            childAspectRatio: 0.82,
          ),
          itemCount: definitions.length,
          itemBuilder: (context, index) {
            final def = definitions[index];
            final color = Color(def.colorValue);

            return GlassContainer(
              key: Key('smart_playlist_${def.id}'),
              useBackdropFilter: false,
              padding: const EdgeInsets.all(14),
              borderRadius: ArgonRadii.radiusLg,
              onTap: () async {
                final matched = await _evaluateSmartPlaylist(def);
                if (!mounted) return;
                if (widget.onOpenDetail != null) {
                  widget.onOpenDetail!(
                    Playlist(
                      id: 'smart_${def.id}',
                      title: def.title,
                      description: def.description,
                      ownerName: 'Smart Mix',
                      trackCount: matched.length,
                      sourceProviderId: 'smart',
                      tracks: matched,
                    ),
                  );
                } else if (matched.isNotEmpty) {
                  await widget.controller.playQueue(
                    matched,
                    startIndex: 0,
                    context: PlaybackContext(
                      title: def.title,
                      type: PlaybackContextType.playlist,
                    ),
                  );
                }
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Stack(
                      children: [
                        AnimatedPlaylistCover(
                          playlistId: 'smart_${def.id}',
                          title: def.title,
                          fallbackColorValue: def.colorValue,
                          fallbackIconCode: def.iconCode,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: InkWell(
                            onTap: () async {
                              final matched = await _evaluateSmartPlaylist(def);
                              if (matched.isNotEmpty) {
                                await widget.controller.playQueue(
                                  matched,
                                  startIndex: 0,
                                  context: PlaybackContext(
                                    title: def.title,
                                    type: PlaybackContextType.playlist,
                                  ),
                                );
                              } else if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text("No tracks currently match ${def.title}"),
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              }
                            },
                            borderRadius: BorderRadius.circular(20),
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.55),
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                              ),
                              child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 20),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (!hideBadges) ...[
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            "SMART",
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: color,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                  ],
                  Text(
                    def.title,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: theme.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    def.description,
                    style: TextStyle(
                      color: theme.textSecondary,
                      fontSize: 11,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildDatabasePlaylistCard(LocalPlaylist pl) {
    return _DatabasePlaylistCard(
      playlist: pl,
      controller: widget.controller,
      theme: theme,
      onOpen: () {
        widget.onOpenDetail?.call(
          Playlist(
            id: pl.id,
            title: pl.name,
            description: pl.description,
            sourceProviderId: 'local',
          ),
        );
      },
      onCustomizeCover: (coverUrls) async {
        if (!mounted) return;
        await PlaylistCoverCustomizerSheet.show(
          context,
          playlistId: pl.id,
          playlistTitle: pl.name,
          trackCoverUrls: coverUrls,
        );
      },
      onRename: () => _showRenamePlaylistDialog(pl),
      onDelete: () => _confirmDeletePlaylist(pl),
    );
  }

  Future<List<Map<String, dynamic>>> _loadArtistsData() async {
    final db = widget.controller.database;
    final followed = await db.getAllFollowedArtists();
    final liked = await db.getAllLikedTracks();
    final historyMap = await db.getTopArtistsFromHistory(limit: 30);

    final Map<String, Map<String, dynamic>> combined = {};

    for (final f in followed) {
      final key = f.artistName.toLowerCase().trim();
      combined[key] = {
        'id': f.artistId ?? 'artist_${f.artistName.hashCode}',
        'name': f.artistName,
        'avatarUrl': f.avatarUrl,
        'isFollowed': true,
        'subtitle': 'Followed',
        'order': 0,
      };
    }

    final Map<String, int> likedCounts = {};
    final Map<String, String?> likedAvatars = {};
    for (final l in liked) {
      final cleanName = l.artistName.trim();
      if (cleanName.isEmpty) continue;
      final key = cleanName.toLowerCase();
      likedCounts[key] = (likedCounts[key] ?? 0) + 1;
      if (l.coverUrl != null && !likedAvatars.containsKey(key)) {
        likedAvatars[key] = l.coverUrl;
      }
    }

    for (final entry in likedCounts.entries) {
      if (combined.containsKey(entry.key)) {
        combined[entry.key]!['subtitle'] = '${entry.value} liked ${entry.value == 1 ? "track" : "tracks"}';
      } else {
        final origTrack = liked.firstWhere((element) => element.artistName.toLowerCase().trim() == entry.key);
        combined[entry.key] = {
          'id': 'artist_${origTrack.artistName.hashCode}',
          'name': origTrack.artistName,
          'avatarUrl': likedAvatars[entry.key],
          'isFollowed': false,
          'subtitle': '${entry.value} liked ${entry.value == 1 ? "track" : "tracks"}',
          'order': 1,
        };
      }
    }

    for (final entry in historyMap.entries) {
      final key = entry.key.toLowerCase().trim();
      if (key.isEmpty) continue;
      if (!combined.containsKey(key)) {
        combined[key] = {
          'id': 'artist_${entry.key.hashCode}',
          'name': entry.key,
          'avatarUrl': null,
          'isFollowed': false,
          'subtitle': '${entry.value} played',
          'order': 2,
        };
      }
    }

    final list = combined.values.toList();
    list.sort((a, b) {
      final orderA = a['order'] as int;
      final orderB = b['order'] as int;
      if (orderA != orderB) return orderA.compareTo(orderB);
      return (a['name'] as String).toLowerCase().compareTo((b['name'] as String).toLowerCase());
    });
    return list;
  }

  Widget _buildArtistsTab() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _loadArtistsData(),
      builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: CircularProgressIndicator(color: theme.accent),
              ),
            );
          }

          final artists = snapshot.data ?? [];
          if (artists.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Column(
                  children: [
                    Icon(Icons.person_outline_rounded, size: 54, color: theme.textMuted),
                    const SizedBox(height: 16),
                    Text("No artists yet", style: ArgonTypography.sectionTitleOf(context)),
                    const SizedBox(height: 6),
                    Text("Follow your favorite artists or like their tracks to see them here", style: ArgonTypography.bodyOf(context)),
                  ],
                ),
              ),
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("${artists.length} Artists", style: ArgonTypography.sectionTitleOf(context)),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, constraints) {
                final crossAxisCount = constraints.maxWidth > 950 ? 5 : (constraints.maxWidth > 650 ? 4 : (constraints.maxWidth > 400 ? 3 : 2));
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: crossAxisCount,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                    childAspectRatio: 0.82,
                  ),
                  itemCount: artists.length,
                  itemBuilder: (context, index) {
                    final a = artists[index];
                    final name = a['name'] as String;
                    final avatarUrl = a['avatarUrl'] as String?;
                    final isFollowed = a['isFollowed'] as bool? ?? false;
                    final subtitle = a['subtitle'] as String;
                    final id = a['id'] as String? ?? 'artist_${name.hashCode}';

                    return GlassContainer(
                      useBackdropFilter: false,
                      padding: const EdgeInsets.all(12),
                      borderRadius: ArgonRadii.radiusLg,
                      onTap: () {
                        widget.onOpenDetail?.call(
                          Artist(
                            id: id,
                            name: name,
                            avatarUrl: avatarUrl,
                            sourceProviderId: 'local',
                          ),
                        );
                      },
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          ArgonArtworkImage(
                            url: avatarUrl,
                            width: 88,
                            height: 88,
                            borderRadius: BorderRadius.circular(44),
                            showGlassBorder: true,
                            fallbackIcon: Icons.person_rounded,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: ArgonTypography.fontFamily,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: theme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            isFollowed ? "Followed" : subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              color: isFollowed ? theme.accent : theme.textSecondary,
                              fontWeight: isFollowed ? FontWeight.w600 : FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ],
        );
      },
    );
  }

  Future<List<Album>> _loadAlbumsData() async {
    final db = widget.controller.database;
    final savedRows = await db.getSavedAlbums();
    final liked = await db.getAllLikedTracks();
    final history = await db.getDeduplicatedListeningHistory(limit: 80);
    final localAlbums = widget.controller.localProvider.scannedAlbums;

    final Map<String, Album> combined = {};
    void addAlbum(Album alb) {
      final t = alb.title.trim();
      if (t.isEmpty || t == '-' || t.toLowerCase() == 'streaming' || t.toLowerCase() == 'single') {
        return;
      }
      final key = '${t.toLowerCase()}|${alb.artistName.toLowerCase().trim()}';
      combined.putIfAbsent(key, () => alb);
    }

    // 1. Explicitly saved albums (+ button)
    for (final row in savedRows) {
      addAlbum(Album(
        id: row['album_id'] as String? ?? '',
        title: row['title'] as String? ?? '',
        artistName: row['artist_name'] as String? ?? 'Artist',
        artistId: row['artist_id'] as String?,
        coverUrl: row['cover_url'] as String?,
        releaseYear: row['release_year'] as int?,
        trackCount: row['track_count'] as int?,
        genre: row['genre'] as String?,
        description: row['description'] as String?,
        sourceProviderId: row['source_provider_id'] as String? ?? 'youtube',
      ));
    }

    // 2. Local scanned albums
    for (final a in localAlbums) {
      if (a.title.toLowerCase() != 'local audio') {
        addAlbum(a);
      }
    }

    // 3. Albums from Liked Songs & History
    for (final l in liked) {
      if (l.albumName.trim().isNotEmpty) {
        addAlbum(Album(
          id: l.albumName,
          title: l.albumName,
          artistName: l.artistName,
          coverUrl: l.coverUrl,
          sourceProviderId: l.sourceProviderId,
        ));
      }
    }
    for (final h in history) {
      final albName = h.albumName?.trim() ?? '';
      if (albName.isNotEmpty) {
        addAlbum(Album(
          id: albName,
          title: albName,
          artistName: h.artistName,
          coverUrl: h.coverUrl,
          sourceProviderId: h.sourceProviderId,
        ));
      }
    }

    return combined.values.toList();
  }

  Widget _buildAlbumsTab() {
    return FutureBuilder<List<Album>>(
      future: _loadAlbumsData(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: CircularProgressIndicator(color: theme.accent),
            ),
          );
        }

        final albums = snapshot.data ?? [];
        if (albums.isEmpty) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildAccountLibrarySyncBanner(),
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  child: Column(
                    children: [
                      Icon(Icons.album_outlined, size: 54, color: theme.textMuted),
                      const SizedBox(height: 16),
                      Text("No albums yet", style: ArgonTypography.sectionTitleOf(context)),
                      const SizedBox(height: 6),
                      Text(
                        "Save albums with + or listen to album tracks to see them here",
                        textAlign: TextAlign.center,
                        style: ArgonTypography.bodyOf(context),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildAccountLibrarySyncBanner(),
            Text("${albums.length} Albums", style: ArgonTypography.sectionTitleOf(context)),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, constraints) {
                final crossAxisCount = constraints.maxWidth > 950
                    ? 5
                    : (constraints.maxWidth > 650 ? 4 : (constraints.maxWidth > 400 ? 3 : 2));
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: crossAxisCount,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                    childAspectRatio: 0.78,
                  ),
                  itemCount: albums.length,
                  itemBuilder: (context, index) {
                    final album = albums[index];
                    return GlassContainer(
                      useBackdropFilter: false,
                      padding: const EdgeInsets.all(12),
                      borderRadius: ArgonRadii.radiusLg,
                      onTap: () => widget.onOpenDetail?.call(album),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: ArgonArtworkImage(
                              url: album.coverUrl,
                              width: double.infinity,
                              height: double.infinity,
                              targetResolution: 400,
                              borderRadius: BorderRadius.circular(12),
                              showGlassBorder: true,
                              fallbackIcon: Icons.album_rounded,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            album.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: ArgonTypography.fontFamily,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: theme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            album.releaseYear != null
                                ? '${album.artistName} • ${album.releaseYear}'
                                : album.artistName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: theme.textSecondary),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildLikedSongs() {
    return StreamBuilder<List<LocalLikedTrack>>(
      stream: widget.controller.database.watchAllLikedTracks(),
      builder: (context, snapshot) {
        final liked = snapshot.data ?? [];

        if (liked.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Column(
                children: [
                  Icon(Icons.favorite_border_rounded, size: 54, color: theme.textMuted),
                  const SizedBox(height: 16),
                  Text("No liked tracks yet", style: ArgonTypography.sectionTitleOf(context)),
                  const SizedBox(height: 6),
                  Text("Heart songs in the player or search results to save them here", style: ArgonTypography.bodyOf(context)),
                ],
              ),
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("${liked.length} Liked Tracks", style: ArgonTypography.sectionTitleOf(context)),
            const SizedBox(height: 16),
            ...() {
              final allLikedTracks = liked.map((item) => Track(
                id: item.trackId,
                title: item.title,
                artistName: item.artistName,
                albumName: item.albumName,
                durationMs: item.durationMs,
                coverUrl: item.coverUrl,
                sourceProviderId: item.sourceProviderId,
                isLossless: item.isLossless,
                localPath: item.localPath,
              )).toList();

              return allLikedTracks.asMap().entries.map((entry) {
                final index = entry.key;
                final track = entry.value;

                return SwipeableTrackRow(
                  track: track,
                  controller: widget.controller,
                  borderRadius: ArgonRadii.radiusMd,
                  backgroundMargin: const EdgeInsets.only(bottom: 8),
                  child: GlassContainer(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  borderRadius: ArgonRadii.radiusMd,
                  onTap: () => widget.controller.playQueue(allLikedTracks, startIndex: index),
                  child: Row(
                  children: [
                    Text("${index + 1}", style: TextStyle(color: theme.textMuted, fontSize: 13)),
                    const SizedBox(width: 14),
                    ArgonArtworkImage(
                      url: track.coverUrl,
                      width: 42,
                      height: 42,
                      borderRadius: BorderRadius.circular(8),
                      fallbackIcon: Icons.music_note_rounded,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(child: Text(track.title, style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary), maxLines: 1, overflow: TextOverflow.ellipsis)),
                              OfflineBadge(trackId: track.id),
                            ],
                          ),
                          Text(track.artistName, style: TextStyle(fontSize: 12, color: theme.textSecondary)),
                        ],
                      ),
                    ),
                    if (track.isLossless)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: theme.accent.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: theme.accent.withValues(alpha: 0.4)),
                        ),
                        child: Text(
                          "LOSSLESS",
                          style: TextStyle(
                            color: theme.accent,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    const SizedBox(width: 12),
                    IconButton(
                      icon: Icon(Icons.favorite_rounded, color: theme.isLight ? const Color(0xFFE11D48) : const Color(0xFFF472B6), size: 20),
                      tooltip: "Remove from Liked",
                      onPressed: () => widget.controller.toggleLikeTrack(track),
                    ),
                    ListenableBuilder(
                      listenable: widget.controller,
                      builder: (context, _) {
                        final isThis = widget.controller.currentTrack?.id == track.id;
                        final isPlaying = isThis && widget.controller.isPlaying;
                        return IconButton(
                          icon: Icon(
                            isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            color: isThis ? theme.accent : theme.textPrimary,
                          ),
                          tooltip: isPlaying ? "Pause" : "Play",
                          onPressed: () {
                            if (isThis) {
                              widget.controller.togglePlayPause();
                            } else {
                              widget.controller.playTrackItem(track);
                            }
                          },
                        );
                      },
                    ),
                  ],
                ),
                ),
              );
            }).toList();
            }(),
          ],
        );
      },
    );
  }

  Widget _buildDownloads() {
    final dm = DownloadManager.instance;
    return ListenableBuilder(
      listenable: dm,
      builder: (context, _) {
        final completed = dm.completedTasks;
        final active = dm.allTasks
            .where((t) =>
                t.status == DownloadStatus.downloading ||
                t.status == DownloadStatus.queued ||
                t.status == DownloadStatus.paused)
            .toList();
        final failed = dm.allTasks.where((t) => t.status == DownloadStatus.failed).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Storage Bar & Smart Downloads Card
            GlassContainer(
              padding: const EdgeInsets.all(16),
              margin: const EdgeInsets.only(bottom: 20),
              borderRadius: ArgonRadii.radiusMd,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text("Offline Storage Usage", style: TextStyle(fontWeight: FontWeight.bold, color: theme.textPrimary)),
                      const Spacer(),
                      FutureBuilder<String>(
                        future: dm.getStorageUsageFormatted(),
                        builder: (context, snap) => Text(snap.data ?? "0.0 MB", style: TextStyle(color: theme.accent, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  FutureBuilder<int>(
                    future: dm.getStorageUsageBytes(),
                    builder: (context, snap) {
                      final used = snap.data ?? 0;
                      final total = AppSettings().songCacheLimitMb * 1024 * 1024;
                      final fraction = total > 0 ? (used / total).clamp(0.0, 1.0) : 0.0;
                      return LinearProgressIndicator(
                        value: fraction,
                        backgroundColor: theme.surfaceElevated,
                        valueColor: AlwaysStoppedAnimation<Color>(theme.accent),
                        minHeight: 6,
                        borderRadius: BorderRadius.circular(3),
                      );
                    },
                  ),
                  Divider(color: theme.borderSubtle, height: 24),
                  Row(
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text("Smart Downloads for Liked Songs", style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary, fontSize: 13)),
                          const SizedBox(height: 2),
                          Text("Automatically save liked tracks for offline playback", style: TextStyle(color: theme.textSecondary, fontSize: 11)),
                        ],
                      ),
                      const Spacer(),
                      Switch(
                        value: AppSettings().smartDownloadsLikedSongs,
                        activeThumbColor: theme.playButtonForeground,
                        activeTrackColor: theme.accent,
                        onChanged: (val) async {
                          AppSettings().setSmartDownloadsLikedSongs(val);
                          if (val) {
                            final liked = await widget.controller.database.getAllLikedTracks();
                            final tracks = liked.map((l) => Track(
                              id: l.trackId,
                              title: l.title,
                              artistName: l.artistName,
                              albumName: l.albumName,
                              durationMs: l.durationMs,
                              coverUrl: l.coverUrl,
                              sourceProviderId: l.sourceProviderId,
                              isLossless: l.isLossless,
                              localPath: l.localPath,
                            )).toList();
                            dm.syncSmartDownloads(tracks);
                          }
                          setState(() {});
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Active Downloads Queue
            if (active.isNotEmpty || failed.isNotEmpty) ...[
              Text("Download Queue (${active.length + failed.length})", style: ArgonTypography.sectionTitleOf(context)),
              const SizedBox(height: 12),
              ...[...active, ...failed].map((task) => GlassContainer(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                borderRadius: ArgonRadii.radiusMd,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          task.status == DownloadStatus.downloading
                              ? Icons.downloading_rounded
                              : (task.status == DownloadStatus.failed
                                  ? Icons.error_outline_rounded
                                  : (task.status == DownloadStatus.paused
                                      ? Icons.pause_circle_outline_rounded
                                      : Icons.hourglass_top_rounded)),
                          color: task.status == DownloadStatus.failed
                              ? Colors.redAccent
                              : (task.status == DownloadStatus.paused ? Colors.amber : theme.accent),
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(task.track.title, style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary, fontSize: 13)),
                              Text('${task.track.artistName} • ${task.formattedProgress}', style: TextStyle(color: theme.textSecondary, fontSize: 11)),
                              if (task.error != null && task.error!.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  task.error!,
                                  style: TextStyle(
                                    color: task.status == DownloadStatus.failed ? Colors.redAccent : Colors.amber,
                                    fontSize: 10,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (task.status == DownloadStatus.downloading)
                          IconButton(
                            icon: Icon(Icons.pause_rounded, size: 18, color: theme.textSecondary),
                            onPressed: () => dm.pause(task.id),
                          )
                        else if (task.status == DownloadStatus.paused)
                          IconButton(
                            icon: Icon(Icons.play_arrow_rounded, size: 18, color: theme.accent),
                            onPressed: () => dm.resume(task.id),
                          )
                        else if (task.status == DownloadStatus.failed)
                          IconButton(
                            icon: Icon(Icons.refresh_rounded, size: 18, color: theme.accent),
                            onPressed: () => dm.retry(task.id),
                          ),
                        IconButton(
                          icon: Icon(Icons.close_rounded, size: 18, color: theme.textMuted),
                          onPressed: () => dm.cancel(task.id),
                        ),
                      ],
                    ),
                    if (task.status == DownloadStatus.downloading) ...[
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: task.progress > 0 ? task.progress : null,
                        backgroundColor: theme.surfaceElevated,
                        valueColor: AlwaysStoppedAnimation<Color>(theme.accent),
                        minHeight: 3,
                      ),
                    ],
                  ],
                ),
              )),
              const SizedBox(height: 20),
            ],

            // Completed Downloads List
            Text("Downloaded Tracks (${completed.length})", style: ArgonTypography.sectionTitleOf(context)),
            const SizedBox(height: 12),
            if (completed.isEmpty)
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  child: Text("No tracks downloaded yet. Tap \"Download for Offline\" on any song.", style: TextStyle(color: theme.textSecondary)),
                ),
              )
            else
              ...completed.map((task) => GlassContainer(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                borderRadius: ArgonRadii.radiusMd,
                child: Row(
                  children: [
                    Icon(Icons.download_done_rounded, color: theme.accent, size: 20),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(child: Text(task.track.title, style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary), maxLines: 1, overflow: TextOverflow.ellipsis)),
                              OfflineBadge(trackId: task.track.id),
                            ],
                          ),
                          Text(task.track.artistName, style: TextStyle(fontSize: 12, color: theme.textSecondary)),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.more_vert_rounded, size: 18, color: theme.textMuted),
                      onPressed: () => TrackContextMenu.show(context, controller: widget.controller, track: task.track),
                    ),
                    ListenableBuilder(
                      listenable: widget.controller,
                      builder: (context, _) {
                        final isThis = widget.controller.currentTrack?.id == task.track.id;
                        final isPlaying = isThis && widget.controller.isPlaying;
                        return IconButton(
                          icon: Icon(
                            isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            color: isThis ? theme.accent : theme.textPrimary,
                          ),
                          tooltip: isPlaying ? "Pause" : "Play",
                          onPressed: () {
                            if (isThis) {
                              widget.controller.togglePlayPause();
                            } else {
                              widget.controller.playTrackItem(task.track);
                            }
                          },
                        );
                      },
                    ),
                  ],
                ),
              )),
          ],
        );
      },
    );
  }

  Widget _buildLocalFolders() {
    return ListenableBuilder(
      listenable: Listenable.merge([
        AppSettings(),
        widget.controller.localProvider.revisionNotifier,
      ]),
      builder: (context, _) {
        final folders = _configuredFolders;
        final lp = widget.controller.localProvider;
        final allScanned = lp.scannedTracks;
        final flacCount = allScanned.where((t) => t.isLossless).length;
        final displayedTracks = _onlyLosslessLocalFilter
            ? allScanned.where((t) => t.isLossless).toList()
            : allScanned;
        final isScanning = lp.isScanning;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 10,
              children: [
                Text("Monitored Music Directories", style: ArgonTypography.sectionTitleOf(context)),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('local_rescan_all_btn'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.accent,
                        side: BorderSide(color: theme.borderLight),
                      ),
                      onPressed: isScanning ? null : () => _rescanLocalFolders(),
                      icon: isScanning
                          ? SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2, color: theme.accent),
                            )
                          : const Icon(Icons.sync_rounded, size: 16),
                      label: Text(isScanning ? "Scanning..." : "Scan Now"),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      key: const Key('local_add_folder_btn'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: theme.accent,
                        foregroundColor: theme.playButtonForeground,
                      ),
                      onPressed: _pickMusicFolder,
                      icon: const Icon(Icons.create_new_folder_rounded, size: 18),
                      label: const Text("Add Folder"),
                    ),
                  ],
                ),
              ],
            ),
            if (!kIsWeb && Platform.isAndroid && _hasStoragePermission == false) ...[
              const SizedBox(height: 12),
              GlassContainer(
                padding: const EdgeInsets.all(14),
                borderRadius: ArgonRadii.radiusMd,
                child: Row(
                  children: [
                    const Icon(Icons.security_rounded, color: Colors.orangeAccent, size: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        "Audio storage permission is needed on Android to discover & play local FLAC files.",
                        style: TextStyle(fontSize: 12, color: theme.textSecondary),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: theme.accent,
                        foregroundColor: theme.playButtonForeground,
                      ),
                      onPressed: () => _rescanLocalFolders(requestPermissionOnAndroid: true),
                      child: const Text("Allow"),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            if (folders.isEmpty && allScanned.isEmpty)
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 36),
                  child: Column(
                    children: [
                      Icon(Icons.folder_open_rounded, size: 48, color: theme.textMuted),
                      const SizedBox(height: 12),
                      Text("No local folders configured", style: ArgonTypography.sectionTitleOf(context)),
                      const SizedBox(height: 6),
                      Text(
                        "Add a folder containing FLAC, ALAC, WAV, or MP3 files to build your local library.",
                        textAlign: TextAlign.center,
                        style: ArgonTypography.bodyOf(context),
                      ),
                    ],
                  ),
                ),
              )
            else ...[
              ...folders.map((f) {
                final folderTracksCount = lp.tracksForFolder(f).length;
                return GlassContainer(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  borderRadius: ArgonRadii.radiusMd,
                  child: Row(
                    children: [
                      Icon(Icons.folder_rounded, color: theme.accent, size: 24),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              f,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              "$folderTracksCount track${folderTracksCount == 1 ? '' : 's'} indexed",
                              style: TextStyle(fontSize: 11, color: theme.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.refresh_rounded, color: theme.textSecondary),
                        tooltip: "Re-scan folder",
                        onPressed: () => _rescanLocalFolders(),
                      ),
                      IconButton(
                        icon: Icon(Icons.delete_outline_rounded, color: theme.textMuted),
                        tooltip: "Remove folder",
                        onPressed: () async {
                          AppSettings().removeLibraryFolder(f);
                          lp.removeDirectory(f);
                          if (!kIsWeb && Platform.isAndroid) {
                            await SystemIntegrationService.instance.removePersistedSafFolder(f);
                          }
                          await lp.syncFoldersAndScan(replaceExisting: true);
                          if (mounted) setState(() {});
                        },
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 20),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "Local Audio Files (${allScanned.length})",
                        style: ArgonTypography.sectionTitleOf(context),
                      ),
                      Text(
                        "$flacCount lossless / FLAC • Tap any song to play",
                        style: TextStyle(fontSize: 12, color: theme.textSecondary),
                      ),
                    ],
                  ),
                  if (allScanned.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text("All", style: TextStyle(fontSize: 11)),
                          selected: !_onlyLosslessLocalFilter,
                          onSelected: (_) => setState(() => _onlyLosslessLocalFilter = false),
                        ),
                        ChoiceChip(
                          label: Text("FLAC / Lossless ($flacCount)", style: const TextStyle(fontSize: 11)),
                          selected: _onlyLosslessLocalFilter,
                          onSelected: (_) => setState(() => _onlyLosslessLocalFilter = true),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (displayedTracks.isEmpty)
                GlassContainer(
                  padding: const EdgeInsets.all(20),
                  borderRadius: ArgonRadii.radiusMd,
                  child: Row(
                    children: [
                      Icon(Icons.library_music_outlined, color: theme.textMuted),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          lp.lastScanError ??
                              (isScanning
                                  ? "Scanning folders for FLAC, ALAC, WAV, MP3, and Opus files..."
                                  : "No audio files found in the selected folder(s). Tap 'Scan Now' after adding music files."),
                          style: TextStyle(color: theme.textSecondary, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: theme.accent,
                          foregroundColor: theme.playButtonForeground,
                        ),
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: const Text("Play All"),
                        onPressed: () {
                          widget.controller.playQueue(
                            displayedTracks,
                            startIndex: 0,
                            context: const PlaybackContext(
                              title: 'Local Folders',
                              type: PlaybackContextType.playlist,
                            ),
                          );
                        },
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: theme.textPrimary,
                          side: BorderSide(color: theme.borderLight),
                        ),
                        icon: const Icon(Icons.shuffle_rounded, size: 16),
                        label: const Text("Shuffle"),
                        onPressed: () {
                          final shuffled = List<Track>.from(displayedTracks)..shuffle();
                          widget.controller.playQueue(
                            shuffled,
                            startIndex: 0,
                            context: const PlaybackContext(
                              title: 'Local Folders (Shuffled)',
                              type: PlaybackContextType.playlist,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                ...List.generate(displayedTracks.length, (idx) {
                  final track = displayedTracks[idx];
                  final codecLabel = (track.codec ?? (track.isLossless ? 'FLAC' : 'AUDIO')).toUpperCase();
                  final isCurrent = widget.controller.currentTrack?.id == track.id;
                  return GlassContainer(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    borderRadius: ArgonRadii.radiusMd,
                    onTap: () {
                      widget.controller.playQueue(
                        displayedTracks,
                        startIndex: idx,
                        context: const PlaybackContext(
                          title: 'Local Folders',
                          type: PlaybackContextType.playlist,
                        ),
                      );
                    },
                    child: Row(
                      children: [
                        ArgonArtworkImage(
                          url: track.coverUrl,
                          width: 44,
                          height: 44,
                          borderRadius: ArgonRadii.radiusSm,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: isCurrent ? theme.accent : theme.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                "${track.artistName} • ${track.albumName}",
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: theme.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: track.isLossless
                                ? theme.accent.withValues(alpha: 0.16)
                                : theme.textPrimary.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: track.isLossless
                                  ? theme.accent.withValues(alpha: 0.45)
                                  : theme.borderSubtle,
                            ),
                          ),
                          child: Text(
                            codecLabel,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: track.isLossless ? theme.accent : theme.textSecondary,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.more_vert_rounded, size: 18, color: theme.textMuted),
                          onPressed: () => TrackContextMenu.show(
                            context,
                            controller: widget.controller,
                            track: track,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ],
          ],
        );
      },
    );
  }

  Widget _buildHistory() {
    return FutureBuilder<List<ListeningEvent>>(
      future: widget.controller.database.getDeduplicatedListeningHistory(limit: 50),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: CircularProgressIndicator(color: theme.accent, strokeWidth: 2),
            ),
          );
        }

        final events = snapshot.data!;
        if (events.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(
                children: [
                  Icon(Icons.history_rounded, size: 48, color: theme.textMuted),
                  const SizedBox(height: 12),
                  Text("No Listening History Yet", style: ArgonTypography.sectionTitleOf(context)),
                  const SizedBox(height: 6),
                  Text("Tracks you listen to will automatically appear here.", style: ArgonTypography.bodyOf(context)),
                ],
              ),
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text("Recently Played (${events.length})", style: ArgonTypography.sectionTitleOf(context)),
                const Spacer(),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton.icon(
                      onPressed: () async {
                        await widget.controller.clearListeningHistory();
                        if (context.mounted) setState(() {});
                      },
                      icon: const Icon(Icons.delete_sweep_rounded, size: 16, color: Colors.redAccent),
                      label: const Text("Clear", style: TextStyle(color: Colors.redAccent, fontSize: 12)),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: () {
                        setState(() {});
                      },
                      icon: Icon(Icons.refresh_rounded, size: 16, color: theme.accent),
                      label: Text("Refresh", style: TextStyle(color: theme.accent, fontSize: 12)),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...events.map((e) {
              final track = Track(
                id: e.trackId,
                title: e.title,
                artistName: e.artistName,
                albumName: e.albumName ?? '',
                durationMs: 0,
                sourceProviderId: e.sourceProviderId,
              );

              final timeDiff = DateTime.now().difference(e.timestamp);
              final timeAgoStr = timeDiff.inMinutes < 1
                  ? "Just now"
                  : (timeDiff.inHours < 1 ? "${timeDiff.inMinutes}m ago" : "${timeDiff.inHours}h ago");

              Color badgeColor;
              String badgeText;
              if (e.eventType == 'complete') {
                badgeColor = theme.accent;
                badgeText = "Completed";
              } else if (e.eventType == 'dwell') {
                badgeColor = ArgonColors.argonViolet;
                badgeText = "${e.dwellSeconds}s";
              } else if (e.eventType == 'skip') {
                badgeColor = Colors.orangeAccent;
                badgeText = "Skipped";
              } else {
                badgeColor = theme.textMuted;
                badgeText = "Started";
              }

              return GlassContainer(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                borderRadius: ArgonRadii.radiusMd,
                child: Row(
                  children: [
                    Icon(Icons.music_note_rounded, color: theme.textSecondary, size: 20),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(child: Text(e.title, style: TextStyle(fontWeight: FontWeight.w600, color: theme.textPrimary), maxLines: 1, overflow: TextOverflow.ellipsis)),
                              OfflineBadge(trackId: e.trackId),
                            ],
                          ),
                          Text("${e.artistName} • $timeAgoStr", style: TextStyle(fontSize: 12, color: theme.textSecondary)),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: badgeColor.withValues(alpha: 0.4), width: 1),
                      ),
                      child: Text(
                        badgeText,
                        style: TextStyle(color: badgeColor, fontSize: 10, fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: Icon(Icons.more_vert_rounded, size: 18, color: theme.textMuted),
                      onPressed: () => TrackContextMenu.show(
                        context,
                        controller: widget.controller,
                        track: track,
                        onRemoveFromHistory: () async {
                          await widget.controller.removeTrackFromHistory(e.trackId);
                          if (context.mounted) setState(() {});
                        },
                      ),
                    ),
                    ListenableBuilder(
                      listenable: widget.controller,
                      builder: (context, _) {
                        final isThis = widget.controller.currentTrack?.id == track.id;
                        final isPlaying = isThis && widget.controller.isPlaying;
                        return IconButton(
                          icon: Icon(
                            isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            color: isThis ? theme.accent : theme.textPrimary,
                          ),
                          tooltip: isPlaying ? "Pause" : "Play",
                          onPressed: () {
                            if (isThis) {
                              widget.controller.togglePlayPause();
                            } else {
                              widget.controller.playTrackItem(track);
                            }
                          },
                        );
                      },
                    ),
                  ],
                ),
              );
            }),
          ],
        );
      },
    );
  }
}

class _DatabasePlaylistCard extends StatefulWidget {
  final LocalPlaylist playlist;
  final PlayerController controller;
  final ArgonThemeData theme;
  final VoidCallback onOpen;
  final Future<void> Function(List<String> coverUrls) onCustomizeCover;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  const _DatabasePlaylistCard({
    required this.playlist,
    required this.controller,
    required this.theme,
    required this.onOpen,
    required this.onCustomizeCover,
    required this.onRename,
    required this.onDelete,
  });

  @override
  State<_DatabasePlaylistCard> createState() => _DatabasePlaylistCardState();
}

class _DatabasePlaylistCardState extends State<_DatabasePlaylistCard> {
  bool _hovered = false;

  List<Track> _toTracks(List<LocalPlaylistTrack> rows) {
    return rows
        .map((r) => Track(
              id: r.trackId,
              title: r.trackTitle,
              artistName: r.artistName,
              albumName: r.albumName,
              durationMs: r.durationMs,
              coverUrl: r.coverUrl,
              sourceProviderId: r.sourceProviderId,
              isLossless: r.isLossless,
              localPath: r.localPath,
            ))
        .toList();
  }

  String _formatDurationLabel(List<LocalPlaylistTrack> rows) {
    final totalMs = rows.fold<int>(0, (sum, r) => sum + (r.durationMs > 0 ? r.durationMs : 0));
    if (totalMs <= 0) return '';
    final mins = (totalMs / 60000).round();
    if (mins < 60) return '${mins}m';
    final h = mins ~/ 60;
    final m = mins % 60;
    return m > 0 ? '${h}h ${m}m' : '${h}h';
  }

  @override
  Widget build(BuildContext context) {
    final pl = widget.playlist;
    final theme = widget.theme;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: _hovered
              ? theme.textPrimary.withValues(alpha: theme.isLight ? 0.06 : 0.08)
              : theme.surfaceCard.withValues(alpha: theme.isLight ? 0.72 : 0.45),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: _hovered
                ? theme.borderLight
                : theme.borderSubtle.withValues(alpha: 0.55),
          ),
        ),
        child: InkWell(
          onTap: widget.onOpen,
          borderRadius: BorderRadius.circular(12),
          child: FutureBuilder<List<LocalPlaylistTrack>>(
            future: widget.controller.database.getTracksForPlaylist(pl.id),
            builder: (context, trackSnap) {
              final dbTracks = trackSnap.data ?? const [];
              final coverUrls = dbTracks
                  .map((t) => t.coverUrl ?? '')
                  .where((u) => u.isNotEmpty)
                  .toSet()
                  .take(4)
                  .toList();
              final durLabel = _formatDurationLabel(dbTracks);
              final metaText = dbTracks.isEmpty
                  ? 'Empty playlist'
                  : "${dbTracks.length} track${dbTracks.length == 1 ? '' : 's'}${durLabel.isNotEmpty ? ' · $durLabel' : ''}";

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AnimatedPlaylistCover(
                          playlistId: pl.id,
                          title: pl.name,
                          fallbackColorValue: pl.colorValue,
                          fallbackIconCode: pl.iconCode,
                          trackCoverUrls: coverUrls,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        if (dbTracks.isNotEmpty)
                          Positioned(
                            right: 8,
                            bottom: 8,
                            child: AnimatedOpacity(
                              opacity: _hovered ? 1.0 : 0.0,
                              duration: const Duration(milliseconds: 160),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  GestureDetector(
                                    onTap: () {
                                      final list = _toTracks(dbTracks)..shuffle();
                                      widget.controller.playQueue(
                                        list,
                                        context: PlaybackContext(
                                          title: pl.name,
                                          type: PlaybackContextType.playlist,
                                        ),
                                      );
                                    },
                                    child: Container(
                                      width: 32,
                                      height: 32,
                                      margin: const EdgeInsets.only(right: 6),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(alpha: 0.72),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(Icons.shuffle_rounded, color: Colors.white, size: 16),
                                    ),
                                  ),
                                  GestureDetector(
                                    onTap: () {
                                      final list = _toTracks(dbTracks);
                                      widget.controller.playQueue(
                                        list,
                                        context: PlaybackContext(
                                          title: pl.name,
                                          type: PlaybackContextType.playlist,
                                        ),
                                      );
                                    },
                                    child: Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: theme.accent,
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(alpha: 0.35),
                                            blurRadius: 10,
                                          ),
                                        ],
                                      ),
                                      child: Icon(
                                        Icons.play_arrow_rounded,
                                        color: theme.playButtonForeground,
                                        size: 22,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          pl.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: theme.textPrimary),
                        ),
                      ),
                      PopupMenuButton<String>(
                        icon: Icon(Icons.more_horiz_rounded, size: 18, color: theme.textMuted),
                        color: theme.surfaceCard,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onSelected: (val) async {
                          if (val == 'play' && dbTracks.isNotEmpty) {
                            widget.controller.playQueue(
                              _toTracks(dbTracks),
                              context: PlaybackContext(
                                title: pl.name,
                                type: PlaybackContextType.playlist,
                              ),
                            );
                          } else if (val == 'shuffle' && dbTracks.isNotEmpty) {
                            final list = _toTracks(dbTracks)..shuffle();
                            widget.controller.playQueue(
                              list,
                              context: PlaybackContext(
                                title: pl.name,
                                type: PlaybackContextType.playlist,
                              ),
                            );
                          } else if (val == 'cover') {
                            await widget.onCustomizeCover(coverUrls);
                          } else if (val == 'rename') {
                            widget.onRename();
                          } else if (val == 'delete') {
                            widget.onDelete();
                          }
                        },
                        itemBuilder: (context) => [
                          if (dbTracks.isNotEmpty) ...[
                            PopupMenuItem(value: 'play', child: Text("Play Playlist", style: TextStyle(color: theme.textPrimary))),
                            PopupMenuItem(value: 'shuffle', child: Text("Shuffle Play", style: TextStyle(color: theme.textPrimary))),
                          ],
                          PopupMenuItem(value: 'cover', child: Text("Customize Cover", style: TextStyle(color: theme.textPrimary))),
                          PopupMenuItem(value: 'rename', child: Text("Rename", style: TextStyle(color: theme.textPrimary))),
                          const PopupMenuItem(value: 'delete', child: Text("Delete", style: TextStyle(color: ArgonColors.error))),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    metaText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: theme.textSecondary, fontWeight: FontWeight.w500),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
