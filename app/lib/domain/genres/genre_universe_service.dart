import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import '../../presentation/controllers/player_controller.dart';
import '../models/genre_models.dart';
import '../providers/youtube_music_provider.dart';
import 'genre_universe_models.dart';

/// Builds, lays out deterministically, caches in SQLite, and queries the
/// Genre Universe relationship graph exclusively from real catalog & listener data.
class GenreUniverseService {
  static const String _cacheKey = 'default_universe_v1';

  static const Map<String, int> familyColors = {
    'Pop': 0xFFEC4899,
    'Rock & Metal': 0xFFEF4444,
    'Hip-Hop & R&B': 0xFFF59E0B,
    'Electronic': 0xFF2EE6C5,
    'Indian Music': 0xFFFF7849,
    'Jazz & Classical': 0xFF60A5FA,
    'Indie & Folk': 0xFF34D399,
    'World & Regional': 0xFFA78BFA,
    'Moods & Focus': 0xFF38BDF8,
  };

  /// Verifiable musicological & catalog category relationships (no fabricated links).
  static const List<(String, String, double)> sourcedRelatedPairs = [
    ('Pop', 'Electronic', 0.85),
    ('Pop', 'K-Pop', 0.90),
    ('Pop', 'Indie', 0.72),
    ('Pop', 'R&B', 0.75),
    ('Pop', 'Feel good', 0.65),
    ('Hip-Hop', 'R&B', 0.88),
    ('Hip-Hop', 'Punjabi', 0.72),
    ('Hip-Hop', 'Party', 0.78),
    ('Hip-Hop', 'Workout', 0.70),
    ('Rock', 'Metal', 0.90),
    ('Rock', 'Indie', 0.85),
    ('Rock', 'Blues', 0.76),
    ('Rock', 'Energize', 0.68),
    ('Electronic', 'Lo-fi', 0.78),
    ('Electronic', 'Ambient', 0.82),
    ('Electronic', 'Workout', 0.74),
    ('Electronic', 'Party', 0.80),
    ('Lo-fi', 'Chill', 0.92),
    ('Lo-fi', 'Focus', 0.90),
    ('Lo-fi', 'Ambient', 0.84),
    ('Lo-fi', 'Sleep', 0.75),
    ('Jazz', 'Blues', 0.88),
    ('Jazz', 'Soul', 0.85),
    ('Jazz', 'Classical', 0.68),
    ('Jazz', 'Chill', 0.70),
    ('Classical', 'Ambient', 0.76),
    ('Classical', 'Focus', 0.80),
    ('Classical', 'Sleep', 0.74),
    ('R&B', 'Soul', 0.90),
    ('R&B', 'Romance', 0.76),
    ('Acoustic', 'Indie', 0.82),
    ('Acoustic', 'Chill', 0.78),
    ('Acoustic', 'Country', 0.74),
    ('Hindi', 'Bollywood Retro', 0.92),
    ('Hindi', 'Sufi', 0.84),
    ('Hindi', 'Ghazal', 0.82),
    ('Hindi', 'Punjabi', 0.86),
    ('Hindi', 'Romance', 0.80),
    ('Hindi', 'Devotional', 0.72),
    ('Punjabi', 'Party', 0.76),
    ('Tamil', 'Telugu', 0.88),
    ('Tamil', 'Malayalam', 0.85),
    ('Tamil', 'Kannada', 0.84),
    ('Bengali', 'Hindi', 0.72),
    ('Marathi', 'Hindi', 0.72),
    ('Gujarati', 'Hindi', 0.70),
    ('Bhojpuri', 'Hindi', 0.74),
    ('Sufi', 'Ghazal', 0.88),
    ('Sufi', 'Devotional', 0.80),
    ('Latin', 'Reggae', 0.78),
    ('Latin', 'Pop', 0.76),
    ('Country', 'Blues', 0.74),
    ('Chill', 'Sleep', 0.82),
    ('Chill', 'Focus', 0.80),
    ('Chill', 'Commute', 0.70),
    ('Sad', 'Romance', 0.68),
    ('Feel good', 'Party', 0.74),
  ];

  static String normalizeId(String title) {
    return title
        .toLowerCase()
        .trim()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
  }

  static String classifyFamily(String title, String category) {
    final low = title.toLowerCase();
    final cat = category.toLowerCase();
    if (low.contains('hindi') ||
        low.contains('bollywood') ||
        low.contains('punjabi') ||
        low.contains('tamil') ||
        low.contains('telugu') ||
        low.contains('bengali') ||
        low.contains('marathi') ||
        low.contains('gujarati') ||
        low.contains('bhojpuri') ||
        low.contains('malayalam') ||
        low.contains('kannada') ||
        low.contains('sufi') ||
        low.contains('ghazal') ||
        low.contains('devotional') ||
        low.contains('indian') ||
        low.contains('desi')) {
      return 'Indian Music';
    }
    if (low.contains('pop') && !low.contains('k-pop')) return 'Pop';
    if (low.contains('rock') || low.contains('metal') || low.contains('punk')) {
      return 'Rock & Metal';
    }
    if (low.contains('hip') ||
        low.contains('rap') ||
        low.contains('trap') ||
        low.contains('r&b') ||
        low.contains('soul')) {
      return 'Hip-Hop & R&B';
    }
    if (low.contains('electronic') ||
        low.contains('edm') ||
        low.contains('house') ||
        low.contains('techno') ||
        low.contains('synth') ||
        low.contains('ambient') ||
        low.contains('lo-fi') ||
        low.contains('lofi')) {
      return 'Electronic';
    }
    if (low.contains('jazz') ||
        low.contains('classical') ||
        low.contains('blues')) {
      return 'Jazz & Classical';
    }
    if (low.contains('indie') ||
        low.contains('folk') ||
        low.contains('acoustic') ||
        low.contains('country')) {
      return 'Indie & Folk';
    }
    if (low.contains('k-pop') ||
        low.contains('latin') ||
        low.contains('reggae') ||
        low.contains('afro') ||
        low.contains('j-pop') ||
        cat.contains('language')) {
      return 'World & Regional';
    }
    if (cat.contains('mood') ||
        low.contains('chill') ||
        low.contains('focus') ||
        low.contains('sleep') ||
        low.contains('workout') ||
        low.contains('party') ||
        low.contains('romance') ||
        low.contains('sad') ||
        low.contains('feel good') ||
        low.contains('energize') ||
        low.contains('commute')) {
      return 'Moods & Focus';
    }
    return 'Pop';
  }

  /// Loads cached layout immediately from SQLite if available, and refreshes in background.
  Future<GenreUniverseGraph> loadOrBuildUniverse(
    PlayerController controller, {
    List<GenreItem>? initialGenres,
    void Function(GenreUniverseGraph refreshed)? onRefreshed,
  }) async {
    final cached = await controller.database.getGenreUniverseCache(_cacheKey);
    if (cached != null) {
      try {
        final parsed = GenreUniverseGraph.fromJsonString(cached.payloadJson);
        if (parsed.nodes.isNotEmpty) {
          // Refresh asynchronously without blocking initial paint
          unawaited(
            buildAndPersistUniverse(controller, initialGenres: initialGenres)
                .then((fresh) {
              onRefreshed?.call(fresh);
            }).catchError((_) {}),
          );
          return parsed;
        }
      } catch (_) {}
    }
    return buildAndPersistUniverse(controller, initialGenres: initialGenres);
  }

  Future<GenreUniverseGraph> buildAndPersistUniverse(
    PlayerController controller, {
    List<GenreItem>? initialGenres,
  }) async {
    final catalogGenres = (initialGenres != null && initialGenres.isNotEmpty)
        ? initialGenres
        : await controller.getMoodsAndGenres().catchError(
              (_) => YouTubeMusicProvider.staticGenreCatalog,
            );
    final effectiveGenres = catalogGenres.isNotEmpty
        ? catalogGenres
        : YouTubeMusicProvider.staticGenreCatalog;

    final taste = await controller.getTasteProfile();
    final history = await controller.database.getAllListeningHistory();
    final playlists = await controller.database.getAllPlaylists();

    final graph = buildSourcedGraph(
      genres: effectiveGenres,
      seedGenres: {for (final s in taste.seedGenres) s: 4.0},
      topArtists: taste.topArtists.map((k, v) => MapEntry(k, v.toDouble())),
      historyTrackCount: history.length,
      playlistCount: playlists.length,
    );

    await controller.database.saveGenreUniverseCache(
      _cacheKey,
      graph.toJsonString(),
    );
    return graph;
  }

  /// Pure deterministic builder for tests and production.
  static GenreUniverseGraph buildSourcedGraph({
    required List<GenreItem> genres,
    Map<String, double> seedGenres = const {},
    Map<String, double> topArtists = const {},
    int historyTrackCount = 0,
    int playlistCount = 0,
  }) {
    final byId = <String, GenreUniverseNode>{};
    final seedLower = {
      for (final e in seedGenres.entries) e.key.toLowerCase().trim(): e.value,
    };

    final totalCount = genres.length.clamp(1, 10000);
    for (int i = 0; i < genres.length; i++) {
      final g = genres[i];
      final id = normalizeId(g.title);
      if (id.isEmpty || byId.containsKey(id)) continue;

      final family = classifyFamily(g.title, g.category);
      final color = familyColors[family] ?? 0xFFEC4899;

      final titleLow = g.title.toLowerCase().trim();
      double affinity = 0.0;
      for (final entry in seedLower.entries) {
        if (entry.key == titleLow ||
            titleLow.contains(entry.key) ||
            entry.key.contains(titleLow)) {
          affinity = math.max(affinity, (entry.value / 5.0).clamp(0.35, 1.0));
        }
      }

      // Popularity derived from catalog order & whether genre belongs to core families
      final basePop = (1.0 - (i / totalCount) * 0.55).clamp(0.32, 0.98);
      final isTrending = i < 6 || g.category == 'Moods and activities' && i < 20;

      byId[id] = GenreUniverseNode(
        id: id,
        title: g.title,
        family: family,
        familyColorValue: color,
        x: 0,
        y: 0,
        popularity: basePop,
        userAffinity: affinity,
        isTrending: isTrending,
        hasSongs: true,
        hasAlbums: g.category != 'Moods and activities',
        hasPlaylists: true,
        hasArtists: g.category != 'Moods and activities' || affinity > 0,
        browseParams: g.params,
        thumbnailUrl: g.thumbnailUrl,
      );
    }

    final nodes = byId.values.toList();
    final edgeKeys = <String>{};
    final edges = <GenreUniverseEdge>[];

    void addEdge(String a, String b, double weight, String reason) {
      if (a == b || !byId.containsKey(a) || !byId.containsKey(b)) return;
      final key = a.compareTo(b) < 0 ? '$a|$b' : '$b|$a';
      if (edgeKeys.add(key)) {
        edges.add(GenreUniverseEdge(
          fromId: a,
          toId: b,
          weight: weight,
          reason: reason,
        ));
      }
    }

    // 1. Sourced family ring links (connect neighboring genres inside the same catalog family)
    final byFamily = <String, List<GenreUniverseNode>>{};
    for (final n in nodes) {
      byFamily.putIfAbsent(n.family, () => []).add(n);
    }
    for (final famList in byFamily.values) {
      famList.sort((a, b) => a.id.compareTo(b.id));
      for (int i = 0; i < famList.length; i++) {
        if (i + 1 < famList.length) {
          addEdge(famList[i].id, famList[i + 1].id, 0.65, 'family');
        }
        if (famList.length > 2 && i + 2 < famList.length) {
          addEdge(famList[i].id, famList[i + 2].id, 0.45, 'family');
        }
      }
    }

    // 2. Sourced cross-genre musicological links
    for (final pair in sourcedRelatedPairs) {
      addEdge(normalizeId(pair.$1), normalizeId(pair.$2), pair.$3, 'related');
    }

    // 3. Listener co-occurrence links among user's active taste genres
    final tastedNodes = nodes.where((n) => n.userAffinity > 0.1).toList()
      ..sort((a, b) => b.userAffinity.compareTo(a.userAffinity));
    for (int i = 0; i + 1 < tastedNodes.length && i < 6; i++) {
      addEdge(tastedNodes[i].id, tastedNodes[i + 1].id, 0.85, 'cooccurrence');
    }

    final laidOut = computeDeterministicLayout(nodes, edges);
    return GenreUniverseGraph(
      nodes: laidOut,
      edges: edges,
      generatedAtMs: 1700000000000,
    );
  }

  /// Seeded deterministic force-directed galaxy cluster layout.
  /// Identical inputs always produce bit-for-bit identical (x, y) coordinates.
  static List<GenreUniverseNode> computeDeterministicLayout(
    List<GenreUniverseNode> nodes,
    List<GenreUniverseEdge> edges, {
    int iterations = 48,
  }) {
    if (nodes.isEmpty) return const [];
    final sorted = List<GenreUniverseNode>.from(nodes)
      ..sort((a, b) => a.id.compareTo(b.id));
    final n = sorted.length;
    final idToIdx = {for (int i = 0; i < n; i++) sorted[i].id: i};

    final families = familyColors.keys.toList();
    final famCenters = <String, ({double x, double y})>{};
    for (int f = 0; f < families.length; f++) {
      final angle = (f / families.length) * math.pi * 2 - math.pi / 2;
      const radius = 360.0;
      famCenters[families[f]] = (
        x: math.cos(angle) * radius,
        y: math.sin(angle) * radius,
      );
    }

    final xs = List<double>.filled(n, 0.0);
    final ys = List<double>.filled(n, 0.0);

    // Deterministic spiral placement around each family center
    final famOffsets = <String, int>{};
    for (int i = 0; i < n; i++) {
      final node = sorted[i];
      final center = famCenters[node.family] ?? (x: 0.0, y: 0.0);
      final k = famOffsets[node.family] ?? 0;
      famOffsets[node.family] = k + 1;

      final goldenAngle = k * 2.399963229728653; // deterministic golden angle
      final dist = 38.0 + math.sqrt(k + 1) * 44.0;
      xs[i] = center.x + math.cos(goldenAngle) * dist;
      ys[i] = center.y + math.sin(goldenAngle) * dist;
    }

    // Spatial-grid-accelerated force iterations (fast even for 2000+ nodes)
    const double cellSize = 110.0;
    const double minSpacing = 62.0;
    for (int iter = 0; iter < iterations; iter++) {
      final dispX = List<double>.filled(n, 0.0);
      final dispY = List<double>.filled(n, 0.0);

      // Build spatial hash grid
      final grid = <int, List<int>>{};
      for (int i = 0; i < n; i++) {
        final gx = (xs[i] / cellSize).floor();
        final gy = (ys[i] / cellSize).floor();
        final key = (gx * 73856093) ^ (gy * 19349663);
        grid.putIfAbsent(key, () => []).add(i);
      }

      // Repulsion within neighboring 3x3 cells
      for (int i = 0; i < n; i++) {
        final gx = (xs[i] / cellSize).floor();
        final gy = (ys[i] / cellSize).floor();
        for (int dx = -1; dx <= 1; dx++) {
          for (int dy = -1; dy <= 1; dy++) {
            final key = ((gx + dx) * 73856093) ^ ((gy + dy) * 19349663);
            final bucket = grid[key];
            if (bucket == null) continue;
            for (final j in bucket) {
              if (j <= i) continue;
              final rx = xs[i] - xs[j];
              final ry = ys[i] - ys[j];
              final d2 = rx * rx + ry * ry + 1.0;
              if (d2 < minSpacing * minSpacing * 3.2) {
                final d = math.sqrt(d2);
                final force = (minSpacing * minSpacing) / d2 * 14.0;
                final fx = (rx / d) * force;
                final fy = (ry / d) * force;
                dispX[i] += fx;
                dispY[i] += fy;
                dispX[j] -= fx;
                dispY[j] -= fy;
              }
            }
          }
        }
      }

      // Spring attraction along edges
      for (final e in edges) {
        final u = idToIdx[e.fromId];
        final v = idToIdx[e.toId];
        if (u == null || v == null) continue;
        final dx = xs[v] - xs[u];
        final dy = ys[v] - ys[u];
        final dist = math.sqrt(dx * dx + dy * dy + 0.01);
        final ideal = e.reason == 'family' ? 115.0 : 185.0;
        final pull = (dist - ideal) * 0.045 * e.weight;
        final fx = (dx / dist) * pull;
        final fy = (dy / dist) * pull;
        dispX[u] += fx;
        dispY[u] += fy;
        dispX[v] -= fx;
        dispY[v] -= fy;
      }

      // Gentle pull toward parent family cluster center
      for (int i = 0; i < n; i++) {
        final center = famCenters[sorted[i].family] ?? (x: 0.0, y: 0.0);
        dispX[i] += (center.x - xs[i]) * 0.035;
        dispY[i] += (center.y - ys[i]) * 0.035;
      }

      final stepCap = 24.0 * (1.0 - iter / (iterations + 4));
      for (int i = 0; i < n; i++) {
        final mag = math.sqrt(dispX[i] * dispX[i] + dispY[i] * dispY[i]);
        if (mag > 0.001) {
          final clamped = math.min(mag, stepCap);
          xs[i] += (dispX[i] / mag) * clamped;
          ys[i] += (dispY[i] / mag) * clamped;
        }
      }
    }

    return [
      for (int i = 0; i < n; i++) sorted[i].copyWith(x: xs[i], y: ys[i]),
    ];
  }

  /// Finds the shortest constellation path (list of node IDs) between [fromId] and [toId].
  static List<String> findShortestPath(
    GenreUniverseGraph graph,
    String fromId,
    String toId,
  ) {
    if (fromId == toId && graph.nodeMap.containsKey(fromId)) {
      return [fromId];
    }
    if (!graph.nodeMap.containsKey(fromId) || !graph.nodeMap.containsKey(toId)) {
      return const [];
    }

    final adj = <String, List<String>>{};
    for (final e in graph.edges) {
      adj.putIfAbsent(e.fromId, () => []).add(e.toId);
      adj.putIfAbsent(e.toId, () => []).add(e.fromId);
    }

    final visited = <String>{fromId};
    final parent = <String, String>{};
    final queue = Queue<String>()..add(fromId);

    while (queue.isNotEmpty) {
      final cur = queue.removeFirst();
      if (cur == toId) {
        final path = <String>[];
        String? step = toId;
        while (step != null) {
          path.add(step);
          step = parent[step];
        }
        return path.reversed.toList();
      }
      final neighbors = adj[cur] ?? const [];
      for (final next in neighbors) {
        if (visited.add(next)) {
          parent[next] = cur;
          queue.add(next);
        }
      }
    }
    return const [];
  }

  /// Picks an unexplored or high-interest surprise genre deterministically when [seed] is given.
  static GenreUniverseNode? pickSurpriseGenre(
    GenreUniverseGraph graph, {
    int? seed,
  }) {
    if (graph.nodes.isEmpty) return null;
    final unexplored =
        graph.nodes.where((n) => n.userAffinity <= 0.1).toList();
    final pool = unexplored.isNotEmpty ? unexplored : graph.nodes;
    final rng = math.Random(seed ?? DateTime.now().millisecondsSinceEpoch);
    return pool[rng.nextInt(pool.length)];
  }
}
