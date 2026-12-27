import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../domain/genres/genre_universe_models.dart';
import '../../../domain/genres/genre_universe_service.dart';
import '../../../domain/models/genre_models.dart';
import '../../controllers/player_controller.dart';
import '../../screens/genre_universe_screen.dart';
import 'genre_universe_map.dart';

/// Interactive Genre Universe galaxy map preview embedded in ExploreScreen,
/// with instant SQLite-cached precomputed layout and Fullscreen expansion.
class GenreExplorerWidget extends StatefulWidget {
  final PlayerController controller;
  final List<GenreItem> availableGenres;

  const GenreExplorerWidget({
    super.key,
    required this.controller,
    required this.availableGenres,
  });

  @override
  State<GenreExplorerWidget> createState() => _GenreExplorerWidgetState();
}

class _GenreExplorerWidgetState extends State<GenreExplorerWidget> {
  final GenreUniverseService _service = GenreUniverseService();
  GenreUniverseGraph? _graph;

  @override
  void initState() {
    super.initState();
    // Deterministic instant synchronous seed so widget tests & initial frame render immediately
    _graph = GenreUniverseService.buildSourcedGraph(
      genres: widget.availableGenres,
    );
    unawaited(_hydrateFromCacheAndRefresh());
  }

  Future<void> _hydrateFromCacheAndRefresh() async {
    try {
      final loaded = await _service.loadOrBuildUniverse(
        widget.controller,
        initialGenres: widget.availableGenres,
        onRefreshed: (fresh) {
          if (mounted) setState(() => _graph = fresh);
        },
      );
      if (mounted) setState(() => _graph = loaded);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final graph = _graph;

    return GlassContainer(
      borderRadius: BorderRadius.circular(20),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, color: theme.accent, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Genre Universe Map',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: theme.textPrimary,
                      ),
                    ),
                    Text(
                      'Explore interconnected genre constellations, search, or trace paths between styles',
                      style: TextStyle(fontSize: 12, color: theme.textSecondary),
                    ),
                  ],
                ),
              ),
              if (graph != null)
                TextButton.icon(
                  onPressed: () => GenreUniverseScreen.show(
                    context,
                    widget.controller,
                    initialGenres: widget.availableGenres,
                    preloadedGraph: graph,
                  ),
                  icon: Icon(Icons.open_in_full_rounded,
                      size: 16, color: theme.accent),
                  label: Text(
                    'Open Map',
                    style: TextStyle(
                      color: theme.accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 360,
            width: double.infinity,
            child: graph == null
                ? Center(child: CircularProgressIndicator(color: theme.accent))
                : GenreUniverseMap(
                    controller: widget.controller,
                    graph: graph,
                    isCompactPreview: true,
                    onOpenFullscreen: () => GenreUniverseScreen.show(
                      context,
                      widget.controller,
                      initialGenres: widget.availableGenres,
                      preloadedGraph: graph,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
