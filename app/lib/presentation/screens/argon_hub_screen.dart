import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/argon_colors.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/glass_container.dart';
import '../../domain/models/music_models.dart';
import '../../domain/social/argon_social_service.dart';
import '../controllers/player_controller.dart';
import '../widgets/account/account_management_dialog.dart';

/// Unified v3.0 Hub for Argon Identity, Personal Music Profile, Album Relationship
/// Scores, Monthly Music Story, Forgotten Gems, Music Diary & Achievements.
class ArgonHubScreen extends StatefulWidget {
  final PlayerController controller;
  final int initialTab;

  const ArgonHubScreen({
    super.key,
    required this.controller,
    this.initialTab = 0,
  });

  static Future<void> show(
    BuildContext context,
    PlayerController controller, {
    int initialTab = 0,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ArgonHubScreen(
          controller: controller,
          initialTab: initialTab,
        ),
      ),
    );
  }

  @override
  State<ArgonHubScreen> createState() => _ArgonHubScreenState();
}

class _ArgonHubScreenState extends State<ArgonHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final ArgonSocialService _social = ArgonSocialService.instance;

  PersonalMusicProfile? _profile;
  MonthlyMusicStory? _story;
  List<Track> _forgottenGems = [];
  List<MusicDiaryEntryData> _diaryEntries = [];
  List<UserAchievementStatus> _achievements = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this, initialIndex: widget.initialTab.clamp(0, 4));
    _loadAll();
  }

  Future<void> _loadAll() async {
    final db = widget.controller.database;
    final res = await Future.wait([
      _social.buildPersonalProfile(db),
      _social.buildMonthlyStory(db),
      _social.getForgottenGems(db),
      _social.getDiaryEntries(db),
      _social.evaluateAchievements(db),
    ]);
    if (!mounted) return;
    setState(() {
      _profile = res[0] as PersonalMusicProfile;
      _story = res[1] as MonthlyMusicStory;
      _forgottenGems = res[2] as List<Track>;
      _diaryEntries = res[3] as List<MusicDiaryEntryData>;
      _achievements = res[4] as List<UserAchievementStatus>;
      _loading = false;
    });
  }

  Future<void> _addDiaryNoteDialog() async {
    final track = widget.controller.currentTrack;
    if (track == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Play a song first to attach a Music Diary memory!')),
      );
      return;
    }
    final noteCtrl = TextEditingController();
    String mood = 'Reflective';
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Music Diary: ${track.title}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              value: mood,
              items: ['Reflective', 'Euphoric', 'Nostalgic', 'Midnight Chill', 'Energetic']
                  .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                  .toList(),
              onChanged: (v) {
                if (v != null) mood = v;
              },
              decoration: const InputDecoration(labelText: 'Mood'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: noteCtrl,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'What memory does this track hold?',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (noteCtrl.text.trim().isNotEmpty) {
                await _social.addDiaryEntry(
                  widget.controller.database,
                  track: track,
                  note: noteCtrl.text,
                  mood: mood,
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
                _loadAll();
              }
            },
            child: const Text('Save Memory'),
          ),
        ],
      ),
    );
    noteCtrl.dispose();
  }

  Future<void> _editIdentityDialog() async {
    final idMap = AppSettings().argonIdentity;
    final nameCtrl = TextEditingController(text: idMap['displayName']?.toString() ?? 'Argon Listener');
    final bioCtrl = TextEditingController(text: idMap['bio']?.toString() ?? '');
    String avatarPath = idMap['avatarPath']?.toString() ?? '';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Customize Argon Identity'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundImage: (avatarPath.isNotEmpty && File(avatarPath).existsSync())
                        ? FileImage(File(avatarPath))
                        : null,
                    child: (avatarPath.isEmpty || !File(avatarPath).existsSync())
                        ? const Icon(Icons.person_rounded)
                        : null,
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton(
                    onPressed: () async {
                      final picked = await FilePicker.pickFiles(type: FileType.image);
                      if (picked.isNotEmpty && picked.first.path != null) {
                        setDlgState(() => avatarPath = picked.first.path!);
                      }
                    },
                    child: const Text('Pick Avatar'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Display Name')),
              const SizedBox(height: 8),
              TextField(controller: bioCtrl, decoration: const InputDecoration(labelText: 'Music Bio / Aesthetic')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                AppSettings().updateArgonIdentity({
                  'displayName': nameCtrl.text.trim(),
                  'bio': bioCtrl.text.trim(),
                  'avatarPath': avatarPath,
                });
                Navigator.of(ctx).pop();
                setState(() {});
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    bioCtrl.dispose();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    return Scaffold(
      backgroundColor: theme.background,
      appBar: AppBar(
        backgroundColor: theme.backgroundSecondary,
        foregroundColor: theme.textPrimary,
        title: const Text('My Space & Account'),
        actions: [
          TextButton.icon(
            icon: Icon(Icons.manage_accounts_rounded, size: 18, color: theme.accent),
            label: Text('Account', style: TextStyle(color: theme.accent, fontWeight: FontWeight.w700)),
            onPressed: () => AccountManagementDialog.show(context, widget.controller),
          ),
          const SizedBox(width: 6),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          indicatorColor: theme.accent,
          labelColor: theme.accent,
          unselectedLabelColor: theme.textSecondary,
          tabs: const [
            Tab(text: 'Identity & Profile'),
            Tab(text: 'Monthly Story'),
            Tab(text: 'Forgotten Gems'),
            Tab(text: 'Music Diary'),
            Tab(text: 'Achievements'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                _buildIdentityTab(theme),
                _buildMonthlyStoryTab(theme),
                _buildForgottenGemsTab(theme),
                _buildDiaryTab(theme),
                _buildAchievementsTab(theme),
              ],
            ),
    );
  }

  Widget _buildIdentityTab(ArgonThemeData theme) {
    final idMap = AppSettings().argonIdentity;
    final avatarPath = idMap['avatarPath']?.toString() ?? '';
    final prof = _profile!;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GlassContainer(
            padding: const EdgeInsets.all(18),
            borderRadius: BorderRadius.circular(18),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 34,
                  backgroundColor: theme.accent.withValues(alpha: 0.2),
                  backgroundImage: (avatarPath.isNotEmpty && File(avatarPath).existsSync())
                      ? FileImage(File(avatarPath))
                      : null,
                  child: (avatarPath.isEmpty || !File(avatarPath).existsSync())
                      ? Icon(Icons.person_rounded, size: 34, color: theme.accent)
                      : null,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        idMap['displayName']?.toString() ?? 'Argon Listener',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: theme.textPrimary),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        idMap['bio']?.toString() ?? '',
                        style: TextStyle(fontSize: 12.5, color: theme.textSecondary),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Edit Identity',
                  icon: Icon(Icons.edit_rounded, color: theme.accent),
                  onPressed: _editIdentityDialog,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _statBox(theme, '${prof.totalHours.toStringAsFixed(1)}h', 'Hours Listened'),
              const SizedBox(width: 10),
              _statBox(theme, '${prof.streakDays}d', 'Active Streak'),
              const SizedBox(width: 10),
              _statBox(theme, '${prof.totalPlays}', 'Total Plays'),
            ],
          ),
          const SizedBox(height: 18),
          Text('Top Genres & Top Artists', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: theme.textPrimary)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ...prof.topGenres.map((g) => Chip(label: Text('${g.key} (${g.value})'))),
              ...prof.topArtists.take(5).map((a) => Chip(label: Text('${a.key} · ${a.value}'))),
            ],
          ),
          const SizedBox(height: 18),
          Text('Album Relationship Scores', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: theme.textPrimary)),
          const SizedBox(height: 8),
          if (prof.topAlbumRelationships.isEmpty)
            Text('Play full albums to build your relationship scores!', style: TextStyle(color: theme.textMuted))
          else
            ...prof.topAlbumRelationships.map((alb) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: ArgonArtworkImage(url: alb.coverUrl, width: 46, height: 46, borderRadius: BorderRadius.circular(8)),
                  title: Text(alb.albumName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w600)),
                  subtitle: Text('${alb.artistName} • ${alb.uniqueTracks} tracks • ${alb.playCount} plays', style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: theme.accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text('${alb.score}%', style: TextStyle(color: theme.accent, fontWeight: FontWeight.w800)),
                  ),
                )),
        ],
      ),
    );
  }

  Widget _statBox(ArgonThemeData theme, String val, String label) {
    return Expanded(
      child: GlassContainer(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        borderRadius: BorderRadius.circular(14),
        child: Column(
          children: [
            Text(val, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: theme.accent)),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(fontSize: 11.5, color: theme.textSecondary)),
          ],
        ),
      ),
    );
  }

  Widget _buildMonthlyStoryTab(ArgonThemeData theme) {
    final s = _story!;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: GlassContainer(
        borderRadius: BorderRadius.circular(22),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.monthLabel.toUpperCase(), style: TextStyle(color: theme.accent, fontWeight: FontWeight.w800, letterSpacing: 1.4, fontSize: 12)),
            const SizedBox(height: 6),
            Text(s.vibePersona, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: theme.textPrimary)),
            const SizedBox(height: 14),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                Chip(label: Text('${s.totalMinutes} mins listened')),
                Chip(label: Text('${s.totalPlays} plays')),
                Chip(label: Text('${s.uniqueArtists} artists')),
                Chip(label: Text('${s.currentStreakDays}-day streak')),
              ],
            ),
            const Divider(height: 28),
            Text('Top Tracks This Month', style: TextStyle(fontWeight: FontWeight.bold, color: theme.textPrimary, fontSize: 15)),
            const SizedBox(height: 8),
            if (s.topTracks.isEmpty)
              Text('Keep listening to generate your monthly recap!', style: TextStyle(color: theme.textMuted))
            else
              ...s.topTracks.asMap().entries.map((e) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(child: Text('#${e.key + 1}')),
                    title: Text(e.value.title, style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w600)),
                    subtitle: Text(e.value.artistName, style: TextStyle(color: theme.textSecondary)),
                  )),
          ],
        ),
      ),
    );
  }

  Widget _buildForgottenGemsTab(ArgonThemeData theme) {
    if (_forgottenGems.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Forgotten Gems resurfaces tracks you loved or completed that have waited quietly for months.',
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.textSecondary),
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: _forgottenGems.length + 1,
      itemBuilder: (_, idx) {
        if (idx == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: FilledButton.icon(
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Rediscover All Forgotten Gems'),
              onPressed: () => widget.controller.playQueue(_forgottenGems),
            ),
          );
        }
        final t = _forgottenGems[idx - 1];
        return ListTile(
          leading: ArgonArtworkImage(url: t.coverUrl, width: 48, height: 48, borderRadius: BorderRadius.circular(8)),
          title: Text(t.title, style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w600)),
          subtitle: Text(t.artistName, style: TextStyle(color: theme.textSecondary)),
          trailing: const Icon(Icons.auto_awesome_outlined),
          onTap: () => widget.controller.playTrackItem(t),
        );
      },
    );
  }

  Widget _buildDiaryTab(ArgonThemeData theme) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: Text('Personal Memories Attached to Songs', style: TextStyle(color: theme.textSecondary, fontSize: 13)),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.edit_note_rounded, size: 18),
                label: const Text('Add Entry'),
                onPressed: _addDiaryNoteDialog,
              ),
            ],
          ),
        ),
        Expanded(
          child: _diaryEntries.isEmpty
              ? Center(child: Text('No diary memories yet. Add one for the song playing now!', style: TextStyle(color: theme.textMuted)))
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  itemCount: _diaryEntries.length,
                  itemBuilder: (_, i) {
                    final e = _diaryEntries[i];
                    return Card(
                      color: theme.surfaceCard,
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        leading: ArgonArtworkImage(url: e.coverUrl, width: 46, height: 46, borderRadius: BorderRadius.circular(8)),
                        title: Text('${e.trackTitle} • ${e.mood}', style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.bold, fontSize: 13.5)),
                        subtitle: Text('${e.note}\n${e.artistName} — ${e.createdAt.toLocal().toString().split(" ").first}', style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                        isThreeLine: true,
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline_rounded, size: 18),
                          onPressed: () async {
                            await _social.deleteDiaryEntry(widget.controller.database, e.id);
                            _loadAll();
                          },
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildAchievementsTab(ArgonThemeData theme) {
    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: _achievements.length,
      itemBuilder: (_, i) {
        final a = _achievements[i];
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: a.isUnlocked ? theme.accent.withValues(alpha: 0.14) : theme.surfaceCard,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: a.isUnlocked ? theme.accent.withValues(alpha: 0.55) : theme.borderSubtle,
            ),
          ),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: a.isUnlocked ? theme.accent : theme.surfaceElevated,
                child: Icon(
                  a.isUnlocked ? Icons.emoji_events_rounded : Icons.lock_outline_rounded,
                  color: a.isUnlocked ? (theme.isLight ? Colors.white : Colors.black) : theme.textMuted,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(a.definition.title, style: TextStyle(fontWeight: FontWeight.bold, color: theme.textPrimary)),
                    Text(a.definition.description, style: TextStyle(fontSize: 12, color: theme.textSecondary)),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: a.ratio,
                      color: a.isUnlocked ? ArgonColors.success : theme.accent,
                      backgroundColor: theme.borderSubtle,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text('${a.progress}/${a.definition.targetCount}', style: TextStyle(fontSize: 11.5, color: theme.textSecondary, fontWeight: FontWeight.w700)),
            ],
          ),
        );
      },
    );
  }
}
