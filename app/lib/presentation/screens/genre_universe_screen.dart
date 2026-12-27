import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/theme/argon_theme.dart';
import '../../domain/genres/genre_universe_models.dart';
import '../../domain/genres/genre_universe_service.dart';
import '../../domain/models/genre_models.dart';
import '../controllers/player_controller.dart';
import '../widgets/explore/genre_universe_map.dart';

/// Fullscreen interactive Genre Universe Galaxy Map page.
class GenreUniverseScreen extends StatefulWidget {
  final PlayerController controller;
  final List<GenreItem>? initialGenres;
  final GenreUniverseGraph? preloadedGraph;

  const GenreUniverseScreen({
    super.key,
    required this.controller,
    this.initialGenres,
    this.preloadedGraph,
  });

  static Future<void> show(
    BuildContext context,
    PlayerController controller, {
    List<GenreItem>? initialGenres,
    GenreUniverseGraph? preloadedGraph,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GenreUniverseScreen(
          controller: controller,
          initialGenres: initialGenres,
          preloadedGraph: preloadedGraph,
        ),
      ),
    );
  }

  @override
  State<GenreUniverseScreen> createState() => _GenreUniverseScreenState();
}

class _GenreUniverseScreenState extends State<GenreUniverseScreen> {
  final GenreUniverseService _service = GenreUniverseService();
  GenreUniverseGraph? _graph;

  @override
  void initState() {
    super.initState();
    _graph = widget.preloadedGraph;
    if (_graph == null) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final g = await _service.loadOrBuildUniverse(
      widget.controller,
      initialGenres: widget.initialGenres,
      onRefreshed: (fresh) {
        if (mounted) setState(() => _graph = fresh);
      },
    );
    if (mounted) setState(() => _graph = g);
  }

  @override
  Widget build(BuildContext context) {
    final t = ArgonTheme.of(context);
    return Scaffold(
      backgroundColor: t.background,
      appBar: AppBar(
        backgroundColor: t.backgroundSecondary,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'Genre Universe Map',
          style: TextStyle(
            color: t.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: t.textPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: _graph == null
          ? Center(child: CircularProgressIndicator(color: t.accent))
          : GenreUniverseMap(
              controller: widget.controller,
              graph: _graph!,
            ),
    );
  }
}
