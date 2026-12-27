import 'package:flutter/material.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/widgets/argon_artwork.dart';
import '../../core/widgets/glass_container.dart';
import '../../domain/models/music_models.dart';
import '../../domain/recommendations/recommendation_models.dart';
import '../controllers/player_controller.dart';

/// Interactive Radio Builder sheet allowing listeners to combine multiple artists,
/// specific songs, and genres to tune a single unified custom radio queue.
class RadioBuilderSheet extends StatefulWidget {
  final PlayerController controller;
  final ValueChanged<RecommendationShelf>? onStationBuilt;

  const RadioBuilderSheet({
    super.key,
    required this.controller,
    this.onStationBuilt,
  });

  static Future<RecommendationShelf?> show(
    BuildContext context, {
    required PlayerController controller,
    ValueChanged<RecommendationShelf>? onStationBuilt,
  }) {
    return showModalBottomSheet<RecommendationShelf>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => RadioBuilderSheet(
        controller: controller,
        onStationBuilt: onStationBuilt,
      ),
    );
  }

  @override
  State<RadioBuilderSheet> createState() => _RadioBuilderSheetState();
}

class _RadioBuilderSheetState extends State<RadioBuilderSheet> {
  final TextEditingController _artistInput = TextEditingController();
  final TextEditingController _songSearchInput = TextEditingController();
  final TextEditingController _genreInput = TextEditingController();
  final TextEditingController _stationNameInput = TextEditingController();

  final List<String> _selectedArtists = [];
  final List<Track> _selectedSongs = [];
  final List<String> _selectedGenres = [];

  List<String> _suggestedArtists = [];
  List<Track> _suggestedSongs = [];
  List<Track> _songSearchResults = [];
  bool _isSearchingSongs = false;
  bool _isBuilding = false;
  String? _error;

  static const List<String> _presetGenres = [
    'Pop',
    'Indie',
    'R&B',
    'Hip-Hop',
    'Electronic',
    'Lo-Fi',
    'Rock',
    'Jazz',
    'Classical',
    'Ambient',
    'Synthwave',
    'Acoustic',
    'Soul',
    'Metal',
    'Country',
  ];

  @override
  void initState() {
    super.initState();
    _loadUserSeeds();
  }

  @override
  void dispose() {
    _artistInput.dispose();
    _songSearchInput.dispose();
    _genreInput.dispose();
    _stationNameInput.dispose();
    super.dispose();
  }

  Future<void> _loadUserSeeds() async {
    try {
      final taste = await widget.controller.getTasteProfile();
      final recent = await widget.controller.database.getPreviouslyListenedEvents(limit: 12);
      if (!mounted) return;
      final artists = taste.topArtists.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      setState(() {
        _suggestedArtists = artists.take(8).map((e) => e.key).where((k) => k.isNotEmpty).toList();
        _suggestedSongs = recent
            .map((e) => Track(
                  id: e.trackId,
                  title: e.title,
                  artistName: e.artistName,
                  albumName: e.albumName ?? '',
                  coverUrl: e.coverUrl,
                  durationMs: e.durationMs,
                  sourceProviderId: 'youtube',
                ))
            .take(8)
            .toList();
      });
    } catch (_) {}
  }

  void _addArtist(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty) return;
    if (_selectedArtists.any((a) => a.toLowerCase() == clean.toLowerCase())) return;
    setState(() {
      _selectedArtists.add(clean);
      _artistInput.clear();
    });
  }

  void _addGenre(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty) return;
    if (_selectedGenres.any((g) => g.toLowerCase() == clean.toLowerCase())) return;
    setState(() {
      _selectedGenres.add(clean);
      _genreInput.clear();
    });
  }

  void _toggleSong(Track t) {
    final exists = _selectedSongs.any((s) => s.id == t.id);
    setState(() {
      if (exists) {
        _selectedSongs.removeWhere((s) => s.id == t.id);
      } else {
        _selectedSongs.add(t);
      }
    });
  }

  Future<void> _searchSongs(String q) async {
    final query = q.trim();
    if (query.isEmpty) {
      setState(() => _songSearchResults = []);
      return;
    }
    setState(() => _isSearchingSongs = true);
    try {
      final res = await widget.controller.repository.unifiedSearch(query);
      if (mounted) {
        setState(() {
          _songSearchResults = res.tracks.take(6).toList();
          _isSearchingSongs = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isSearchingSongs = false);
    }
  }

  Future<void> _tuneRadio() async {
    if (_selectedArtists.isEmpty && _selectedSongs.isEmpty && _selectedGenres.isEmpty) {
      setState(() => _error = 'Pick at least one artist, song, or genre to tune your radio.');
      return;
    }
    setState(() {
      _isBuilding = true;
      _error = null;
    });
    try {
      final taste = await widget.controller.getTasteProfile();
      final station = await widget.controller.personalizedMixService.generateCustomRadioMix(
        artists: _selectedArtists,
        seedTracks: _selectedSongs,
        genres: _selectedGenres,
        tasteProfile: taste,
        stationName: _stationNameInput.text.trim(),
      );
      final tracks = station.candidates.map((c) => c.track).toList();
      if (tracks.isEmpty) {
        if (mounted) {
          setState(() {
            _isBuilding = false;
            _error = 'Could not find enough radio matches. Try broadening your picks.';
          });
        }
        return;
      }

      widget.onStationBuilt?.call(station);
      if (mounted) Navigator.of(context).pop(station);
      await widget.controller.playQueue(
        tracks,
        startIndex: 0,
        context: PlaybackContext(
          type: PlaybackContextType.playlist,
          title: station.title,
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _isBuilding = false;
          _error = 'Failed to build radio station: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final totalSeeds = _selectedArtists.length + _selectedSongs.length + _selectedGenres.length;

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.90),
      child: GlassContainer(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        padding: EdgeInsets.fromLTRB(20, 14, 20, MediaQuery.of(context).viewInsets.bottom + 20),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: theme.textMuted.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Icon(Icons.radio_rounded, color: theme.accent, size: 24),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Radio Builder',
                          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: theme.textPrimary),
                        ),
                        Text(
                          'Pick artists, songs, and genres to tune one unified radio station',
                          style: TextStyle(fontSize: 12, color: theme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: theme.textMuted),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              TextField(
                controller: _stationNameInput,
                decoration: const InputDecoration(
                  labelText: 'Station Name (optional)',
                  hintText: 'e.g. Midnight Indie & Synth FM',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 16),

              // 1. Artists Picker
              Text('1. Artists (${_selectedArtists.length})',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: theme.textPrimary)),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _artistInput,
                      decoration: const InputDecoration(
                        hintText: 'Add artist name...',
                        isDense: true,
                      ),
                      onSubmitted: _addArtist,
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => _addArtist(_artistInput.text),
                    child: const Text('Add'),
                  ),
                ],
              ),
              if (_suggestedArtists.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _suggestedArtists.map((a) {
                    final sel = _selectedArtists.any((x) => x.toLowerCase() == a.toLowerCase());
                    return FilterChip(
                      label: Text(a, style: const TextStyle(fontSize: 11.5)),
                      selected: sel,
                      selectedColor: theme.accent.withValues(alpha: 0.22),
                      onSelected: (v) {
                        if (v) {
                          _addArtist(a);
                        } else {
                          setState(() => _selectedArtists.removeWhere((x) => x.toLowerCase() == a.toLowerCase()));
                        }
                      },
                    );
                  }).toList(),
                ),
              ],
              if (_selectedArtists.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _selectedArtists
                      .map((a) => Chip(
                            label: Text(a, style: const TextStyle(fontSize: 11.5)),
                            onDeleted: () => setState(() => _selectedArtists.remove(a)),
                          ))
                      .toList(),
                ),
              ],
              const SizedBox(height: 16),

              // 2. Songs Picker
              Text('2. Seed Songs (${_selectedSongs.length})',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: theme.textPrimary)),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _songSearchInput,
                      decoration: const InputDecoration(
                        hintText: 'Search for a seed song...',
                        isDense: true,
                      ),
                      onSubmitted: _searchSongs,
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _isSearchingSongs ? null : () => _searchSongs(_songSearchInput.text),
                    child: _isSearchingSongs
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Find'),
                  ),
                ],
              ),
              if (_songSearchResults.isNotEmpty) ...[
                const SizedBox(height: 8),
                ..._songSearchResults.map((t) {
                  final sel = _selectedSongs.any((s) => s.id == t.id);
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: ArgonArtworkImage(url: t.coverUrl, width: 36, height: 36, borderRadius: BorderRadius.circular(6)),
                    title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: theme.textPrimary, fontSize: 13)),
                    subtitle: Text(t.artistName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: theme.textSecondary, fontSize: 11)),
                    trailing: Icon(sel ? Icons.check_circle_rounded : Icons.add_circle_outline_rounded, color: theme.accent),
                    onTap: () => _toggleSong(t),
                  );
                }),
              ],
              if (_suggestedSongs.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _suggestedSongs.take(6).map((t) {
                    final sel = _selectedSongs.any((s) => s.id == t.id);
                    return FilterChip(
                      label: Text('${t.title} • ${t.artistName}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                      selected: sel,
                      selectedColor: theme.accent.withValues(alpha: 0.22),
                      onSelected: (_) => _toggleSong(t),
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 16),

              // 3. Genres Picker
              Text('3. Genres (${_selectedGenres.length})',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: theme.textPrimary)),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _genreInput,
                      decoration: const InputDecoration(
                        hintText: 'Or type custom genre (e.g. City Pop)...',
                        isDense: true,
                      ),
                      onSubmitted: _addGenre,
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () => _addGenre(_genreInput.text),
                    child: const Text('Add'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: {
                  ..._presetGenres,
                  ..._selectedGenres,
                }.map((g) {
                  final sel = _selectedGenres.any((x) => x.toLowerCase() == g.toLowerCase());
                  return FilterChip(
                    label: Text(g, style: const TextStyle(fontSize: 11.5)),
                    selected: sel,
                    selectedColor: theme.accent.withValues(alpha: 0.22),
                    onSelected: (v) {
                      if (v) {
                        _addGenre(g);
                      } else {
                        setState(() => _selectedGenres.removeWhere((x) => x.toLowerCase() == g.toLowerCase()));
                      }
                    },
                  );
                }).toList(),
              ),

              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
              ],

              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  key: const Key('tune_custom_radio_button'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.accent,
                    foregroundColor: theme.playButtonForeground,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _isBuilding ? null : _tuneRadio,
                  icon: _isBuilding
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: theme.playButtonForeground),
                        )
                      : const Icon(Icons.radio_rounded),
                  label: Text(
                    _isBuilding
                        ? 'Tuning your radio...'
                        : 'Tune Unified Radio ($totalSeeds pick${totalSeeds == 1 ? '' : 's'})',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
