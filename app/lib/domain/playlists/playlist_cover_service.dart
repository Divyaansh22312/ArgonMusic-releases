import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../core/settings/app_settings.dart';
import 'playlist_cover_models.dart';

/// Persists and resolves bespoke animated playlist cover configurations.
class PlaylistCoverService extends ChangeNotifier {
  static final PlaylistCoverService instance = PlaylistCoverService._internal();
  PlaylistCoverService._internal() {
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      _loadFromDisk();
    }
  }

  final Map<String, CustomPlaylistCoverConfig> _configs = {};
  File? _customStorageFile;
  bool _loaded = false;

  @visibleForTesting
  void setCustomStorageFile(File? file) {
    _customStorageFile = file;
  }

  @visibleForTesting
  void clearInMemoryForTesting() {
    _configs.clear();
  }

  /// Resolves the active configuration for any playlist ID, falling back cleanly to
  /// curated animated defaults for Liked Songs, Smart Playlists, AI Mixes, or custom playlists.
  CustomPlaylistCoverConfig resolveConfig({
    required String playlistId,
    String? title,
    int? fallbackColorValue,
    int? fallbackIconCode,
  }) {
    if (_configs.containsKey(playlistId)) {
      return _configs[playlistId]!;
    }

    // Built-in signature defaults
    if (playlistId == 'liked_songs') {
      return CustomPlaylistCoverConfig(
        playlistId: playlistId,
        style: AnimatedCoverStyle.auroraMesh,
        paletteId: 'crimson_velvet',
        customColors: const [0xFFE11D48, 0xFF7B2CBF, 0xFF1E293B],
        iconCode: Icons.favorite_rounded.codePoint,
        customLabel: 'FAVORITES',
      );
    }

    if (playlistId.contains('heavy_rotation')) {
      return CustomPlaylistCoverConfig(
        playlistId: playlistId,
        style: AnimatedCoverStyle.orbitalVinyl,
        paletteId: 'sunset_coral',
        customColors: const [0xFFFF0055, 0xFFFF7A3D, 0xFF581C87],
        iconCode: Icons.repeat_rounded.codePoint,
        customLabel: 'REPLAY MIX',
      );
    }

    if (playlistId.contains('lossless_sanctuary')) {
      return CustomPlaylistCoverConfig(
        playlistId: playlistId,
        style: AnimatedCoverStyle.prismWaves,
        paletteId: 'obsidian_ice',
        customColors: const [0xFF0EA5E9, 0xFF38BDF8, 0xFF0F172A],
        iconCode: Icons.high_quality_rounded.codePoint,
        customLabel: 'STUDIO MASTER',
      );
    }

    if (playlistId.contains('long_jams')) {
      return CustomPlaylistCoverConfig(
        playlistId: playlistId,
        style: AnimatedCoverStyle.kineticType,
        paletteId: 'royal_violet',
        customColors: const [0xFF8B5CF6, 0xFFC026D3, 0xFF1E1B4B],
        iconCode: Icons.waves_rounded.codePoint,
        customLabel: 'EXTENDED',
      );
    }

    if (playlistId.contains('quick_bangers')) {
      return CustomPlaylistCoverConfig(
        playlistId: playlistId,
        style: AnimatedCoverStyle.auroraMesh,
        paletteId: 'warm_gold',
        customColors: const [0xFFF59E0B, 0xFFEF4444, 0xFF451A03],
        iconCode: Icons.bolt_rounded.codePoint,
        customLabel: 'HIGH TEMPO',
      );
    }

    if (playlistId.startsWith('ai_')) {
      final hash = (title ?? playlistId).hashCode.abs();
      final style = AnimatedCoverStyle.values[hash % 4];
      final palette = PlaylistCoverPalette.presets[1 + (hash % (PlaylistCoverPalette.presets.length - 1))];
      return CustomPlaylistCoverConfig(
        playlistId: playlistId,
        style: style,
        paletteId: palette.id,
        customColors: palette.colors,
        iconCode: fallbackIconCode ?? Icons.auto_awesome_rounded.codePoint,
        customLabel: 'CURATED MIX',
      );
    }

    // Deterministic signature cover for regular user playlists
    final hash = (playlistId + (title ?? '')).hashCode.abs();
    final styles = [
      AnimatedCoverStyle.auroraMesh,
      AnimatedCoverStyle.orbitalVinyl,
      AnimatedCoverStyle.prismWaves,
      AnimatedCoverStyle.kineticType,
    ];
    final style = styles[hash % styles.length];

    if (fallbackColorValue != null) {
      final base = Color(fallbackColorValue);
      final hsl = HSLColor.fromColor(base);
      final complementary = hsl.withHue((hsl.hue + 48) % 360).toColor();
      final deep = hsl.withLightness((hsl.lightness * 0.35).clamp(0.08, 0.4)).toColor();
      return CustomPlaylistCoverConfig(
        playlistId: playlistId,
        style: style,
        paletteId: 'custom',
        customColors: [base.toARGB32(), complementary.toARGB32(), deep.toARGB32()],
        iconCode: fallbackIconCode ?? Icons.music_note_rounded.codePoint,
        customLabel: null,
      );
    }

    return CustomPlaylistCoverConfig(
      playlistId: playlistId,
      style: style,
      paletteId: 'theme_sync',
      iconCode: fallbackIconCode ?? Icons.music_note_rounded.codePoint,
    );
  }

  CustomPlaylistCoverConfig? getSavedConfig(String playlistId) => _configs[playlistId];

  Future<void> saveConfig(CustomPlaylistCoverConfig config) async {
    _configs[config.playlistId] = config;
    notifyListeners();
    await _persistToDisk();
  }

  Future<void> removeConfig(String playlistId) async {
    if (_configs.remove(playlistId) != null) {
      notifyListeners();
      await _persistToDisk();
    }
  }

  Future<File?> _resolveStorageFile() async {
    if (_customStorageFile != null) return _customStorageFile;
    try {
      String? baseDir = AppSettings.cachedSupportDirPath;
      if (baseDir == null || baseDir.isEmpty) {
        final dir = await getApplicationSupportDirectory();
        baseDir = dir.path;
      }
      return File(p.join(baseDir, 'argon_playlist_covers.json'));
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadFromDisk() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final file = await _resolveStorageFile();
      if (file != null && await file.exists()) {
        final raw = await file.readAsString();
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          if (entry.value is Map<String, dynamic>) {
            final cfg = CustomPlaylistCoverConfig.fromJson(entry.value as Map<String, dynamic>);
            if (cfg.playlistId.isNotEmpty) {
              _configs[cfg.playlistId] = cfg;
            }
          }
        }
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[PlaylistCoverService] Load note: $e');
    }
  }

  Future<void> _persistToDisk() async {
    try {
      final file = await _resolveStorageFile();
      if (file == null) return;
      if (!await file.parent.exists()) {
        await file.parent.create(recursive: true);
      }
      final payload = _configs.map((k, v) => MapEntry(k, v.toJson()));
      await file.writeAsString(const JsonEncoder.withIndent('  ').convert(payload));
    } catch (e) {
      debugPrint('[PlaylistCoverService] Save note: $e');
    }
  }
}
