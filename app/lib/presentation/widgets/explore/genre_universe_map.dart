import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../domain/genres/genre_universe_models.dart';
import '../../../domain/genres/genre_universe_service.dart';
import '../../../domain/models/music_models.dart';
import '../../controllers/player_controller.dart';
import '../../screens/genre_screen.dart';

/// High-performance single-CustomPainter Galaxy Map for the Genre Universe.
/// Supports spatial culling, LOD labels, wheel/pinch zoom, inertia pan, D-pad
/// navigation, search fly-to, My Universe mode, Surprise Me, and shortest path.
class GenreUniversePainter extends CustomPainter {
  final GenreUniverseGraph graph;
  final Offset pan;
  final double zoom;
  final String? selectedId;
  final String? hoveredId;
  final bool myUniverseOnly;
  final List<String> highlightedPath;
  final ArgonThemeData theme;

  const GenreUniversePainter({
    required this.graph,
    required this.pan,
    required this.zoom,
    required this.selectedId,
    required this.hoveredId,
    required this.myUniverseOnly,
    required this.highlightedPath,
    required this.theme,
  });

  static final Map<String, TextPainter> _labelCache = {};

  static TextPainter _getCachedLabel(String title, Color color, bool bold) {
    final key = '${title}_${color.toARGB32()}_$bold';
    final cached = _labelCache[key];
    if (cached != null) return cached;
    final tp = TextPainter(
      text: TextSpan(
        text: title,
        style: TextStyle(
          fontFamily: ArgonTypography.fontFamily,
          color: color,
          fontSize: bold ? 13.0 : 11.5,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: 140);
    if (_labelCache.length > 512) {
      _labelCache.clear();
    }
    _labelCache[key] = tp;
    return tp;
  }

  static Offset worldToScreen(
    double wx,
    double wy,
    Size viewport,
    Offset pan,
    double zoom,
  ) {
    return Offset(
      viewport.width * 0.5 + (wx * zoom) + pan.dx,
      viewport.height * 0.5 + (wy * zoom) + pan.dy,
    );
  }

  static Offset screenToWorld(
    Offset screen,
    Size viewport,
    Offset pan,
    double zoom,
  ) {
    return Offset(
      (screen.dx - viewport.width * 0.5 - pan.dx) / zoom,
      (screen.dy - viewport.height * 0.5 - pan.dy) / zoom,
    );
  }

  static GenreUniverseNode? hitTestNode(
    GenreUniverseGraph graph,
    Offset localPos,
    Size viewport,
    Offset pan,
    double zoom,
  ) {
    final world = screenToWorld(localPos, viewport, pan, zoom);
    GenreUniverseNode? best;
    double bestDist2 = double.infinity;
    final baseHitWorld = math.max(22.0, 26.0 / zoom);

    for (final node in graph.nodes) {
      final dx = world.dx - node.x;
      final dy = world.dy - node.y;
      final d2 = dx * dx + dy * dy;
      final r = (8.0 + node.popularity * 11.0) + baseHitWorld * 0.5;
      if (d2 <= r * r && d2 < bestDist2) {
        bestDist2 = d2;
        best = node;
      }
    }
    return best;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.5;
    final minWorldX = (-cx - pan.dx) / zoom - 120;
    final maxWorldX = (size.width - cx - pan.dx) / zoom + 120;
    final minWorldY = (-cy - pan.dy) / zoom - 120;
    final maxWorldY = (size.height - cy - pan.dy) / zoom + 120;

    // 1. Subtle deep-space backdrop & deterministic star dust
    final bgPaint = Paint()
      ..shader = RadialGradient(
        center: Alignment.center,
        radius: 1.15,
        colors: [
          Color.lerp(theme.background, theme.accent, theme.isLight ? 0.06 : 0.11)!,
          theme.background,
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, bgPaint);

    final starPaint = Paint()
      ..color = theme.textMuted.withValues(alpha: theme.isLight ? 0.18 : 0.25);
    for (int i = 0; i < 64; i++) {
      final sx = ((i * 197 + 43) % 997) / 997.0 * size.width;
      final sy = ((i * 313 + 71) % 991) / 991.0 * size.height;
      canvas.drawCircle(Offset(sx, sy), (i % 3 == 0) ? 1.5 : 0.9, starPaint);
    }

    // Build path edge lookup
    final pathEdgeKeys = <String>{};
    for (int i = 0; i + 1 < highlightedPath.length; i++) {
      final a = highlightedPath[i];
      final b = highlightedPath[i + 1];
      pathEdgeKeys.add(a.compareTo(b) < 0 ? '$a|$b' : '$b|$a');
    }
    final pathNodeSet = highlightedPath.toSet();

    // 2. Constellation edges (spatially culled)
    final edgePaint = Paint()..style = PaintingStyle.stroke;
    final showRegularEdges = zoom >= 0.35;
    for (final e in graph.edges) {
      final a = graph.nodeMap[e.fromId];
      final b = graph.nodeMap[e.toId];
      if (a == null || b == null) continue;

      if ((a.x < minWorldX && b.x < minWorldX) ||
          (a.x > maxWorldX && b.x > maxWorldX) ||
          (a.y < minWorldY && b.y < minWorldY) ||
          (a.y > maxWorldY && b.y > maxWorldY)) {
        continue;
      }

      final key = a.id.compareTo(b.id) < 0 ? '${a.id}|${b.id}' : '${b.id}|${a.id}';
      final isPathEdge = pathEdgeKeys.contains(key);
      if (!isPathEdge && !showRegularEdges) continue;

      final pA = worldToScreen(a.x, a.y, size, pan, zoom);
      final pB = worldToScreen(b.x, b.y, size, pan, zoom);

      if (isPathEdge) {
        edgePaint
          ..color = theme.accent
          ..strokeWidth = 3.2;
      } else {
        final isSelectedEdge = a.id == selectedId || b.id == selectedId;
        final dimFactor = myUniverseOnly && a.userAffinity <= 0.1 && b.userAffinity <= 0.1
            ? 0.05
            : (isSelectedEdge ? 0.55 : 0.16);
        edgePaint
          ..color = Color(a.familyColorValue).withValues(alpha: dimFactor)
          ..strokeWidth = isSelectedEdge ? 1.8 : 1.0;
      }
      canvas.drawLine(pA, pB, edgePaint);
    }

    // 3. Genre star nodes (spatially culled + LOD labels)
    final fillPaint = Paint()..style = PaintingStyle.fill;
    final strokePaint = Paint()..style = PaintingStyle.stroke;
    final showLabels = zoom >= 0.55;
    final showDetailDots = zoom >= 1.1;
    final maxLabels = zoom >= 1.4 ? 55 : 32;
    int drawnLabels = 0;

    for (final node in graph.nodes) {
      if (node.x < minWorldX ||
          node.x > maxWorldX ||
          node.y < minWorldY ||
          node.y > maxWorldY) {
        continue;
      }

      final center = worldToScreen(node.x, node.y, size, pan, zoom);
      final baseR = (6.0 + node.popularity * 11.0) * zoom.clamp(0.45, 1.55);
      final isSelected = node.id == selectedId;
      final isHovered = node.id == hoveredId;
      final isOnPath = pathNodeSet.contains(node.id);
      final isListened = node.userAffinity > 0.1;

      final familyColor = Color(node.familyColorValue);
      final dimmed = myUniverseOnly && !isListened && !isSelected && !isOnPath;
      final nodeAlpha = dimmed ? 0.22 : (isListened || isSelected || isOnPath ? 1.0 : 0.72);

      // Soft aura for user's listened genres / selected / path nodes (no live blur)
      if (isListened || isSelected || isOnPath) {
        fillPaint.color =
            (isSelected || isOnPath ? theme.accent : familyColor).withValues(alpha: 0.22);
        canvas.drawCircle(center, baseR * 1.9, fillPaint);
      }

      // Main star core
      fillPaint.color = familyColor.withValues(alpha: nodeAlpha);
      canvas.drawCircle(center, baseR, fillPaint);

      // Selection / Hover / Trending halo
      if (isSelected || isHovered || isOnPath) {
        strokePaint
          ..color = isSelected ? Colors.white : theme.accent
          ..strokeWidth = isSelected ? 2.6 : 1.8;
        canvas.drawCircle(center, baseR + 4.0, strokePaint);
      } else if (node.isTrending && !dimmed) {
        strokePaint
          ..color = Colors.amberAccent.withValues(alpha: 0.85)
          ..strokeWidth = 1.4;
        canvas.drawCircle(center, baseR + 3.0, strokePaint);
      }

      // Small content presence dots (Songs, Albums, Playlists, Artists)
      if (showDetailDots && !dimmed) {
        final flags = [
          node.hasSongs,
          node.hasAlbums,
          node.hasPlaylists,
          node.hasArtists,
        ];
        const dotColors = [
          Color(0xFF2EE6C5),
          Color(0xFFF59E0B),
          Color(0xFFA78BFA),
          Color(0xFFEC4899),
        ];
        for (int b = 0; b < 4; b++) {
          if (!flags[b]) continue;
          final angle = -math.pi * 0.75 + b * (math.pi * 0.25);
          final dotPos = Offset(
            center.dx + math.cos(angle) * (baseR + 4.5),
            center.dy + math.sin(angle) * (baseR + 4.5),
          );
          fillPaint.color = dotColors[b];
          canvas.drawCircle(dotPos, 2.2, fillPaint);
        }
      }

      // LOD label rendering (cached TextPainter + bounded per-frame budget)
      final priorityLabel = isSelected || isHovered || isOnPath || isListened;
      final shouldDrawLabel = priorityLabel ||
          (showLabels &&
              !dimmed &&
              drawnLabels < maxLabels &&
              (zoom >= 0.95 || node.popularity >= 0.72));
      if (shouldDrawLabel) {
        drawnLabels++;
        final labelColor =
            theme.textPrimary.withValues(alpha: dimmed ? 0.35 : 0.95);
        final tp = _getCachedLabel(
          node.title,
          labelColor,
          isSelected || isListened,
        );
        tp.paint(
          canvas,
          Offset(center.dx - tp.width * 0.5, center.dy + baseR + 5),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant GenreUniversePainter oldDelegate) {
    return oldDelegate.graph != graph ||
        oldDelegate.pan != pan ||
        oldDelegate.zoom != zoom ||
        oldDelegate.selectedId != selectedId ||
        oldDelegate.hoveredId != hoveredId ||
        oldDelegate.myUniverseOnly != myUniverseOnly ||
        oldDelegate.highlightedPath != highlightedPath ||
        oldDelegate.theme != theme;
  }
}

/// Interactive Genre Universe Map widget supporting mouse wheel, drag inertia,
/// pinch zoom, D-pad traversal, search fly-to, path finding, and track preview.
class GenreUniverseMap extends StatefulWidget {
  final PlayerController controller;
  final GenreUniverseGraph graph;
  final bool isCompactPreview;
  final VoidCallback? onOpenFullscreen;

  const GenreUniverseMap({
    super.key,
    required this.controller,
    required this.graph,
    this.isCompactPreview = false,
    this.onOpenFullscreen,
  });

  @override
  State<GenreUniverseMap> createState() => GenreUniverseMapState();
}

class GenreUniverseMapState extends State<GenreUniverseMap>
    with SingleTickerProviderStateMixin {
  Offset _pan = Offset.zero;
  double _zoom = 0.85;
  double _baseScaleZoom = 0.85;
  Offset _lastFocal = Offset.zero;
  Offset _velocity = Offset.zero;
  late final Ticker _inertiaTicker;

  String? _selectedId;
  String? _hoveredId;
  bool _myUniverseOnly = false;
  bool _showLegend = false;
  bool _pathPickMode = false;
  String? _pathStartId;
  List<String> _highlightedPath = const [];

  final TextEditingController _searchController = TextEditingController();
  List<Track> _previewSongs = const [];
  bool _loadingPreviewSongs = false;
  Size _viewportSize = const Size(800, 500);

  @visibleForTesting
  Offset get panForTesting => _pan;

  @visibleForTesting
  double get zoomForTesting => _zoom;

  @visibleForTesting
  String? get selectedIdForTesting => _selectedId;

  @visibleForTesting
  List<String> get highlightedPathForTesting => _highlightedPath;

  @override
  void initState() {
    super.initState();
    _zoom = widget.isCompactPreview ? 0.55 : 0.88;
    _inertiaTicker = createTicker(_onInertiaTick);
  }

  @override
  void dispose() {
    _inertiaTicker.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onInertiaTick(Duration _) {
    if (_velocity.distance < 0.35) {
      _velocity = Offset.zero;
      _inertiaTicker.stop();
      return;
    }
    setState(() {
      _pan += _velocity;
      _velocity *= 0.88;
    });
  }

  void flyToNode(GenreUniverseNode node, {double targetZoom = 1.25}) {
    _inertiaTicker.stop();
    _velocity = Offset.zero;
    setState(() {
      _zoom = targetZoom.clamp(0.35, 2.5);
      _pan = Offset(-node.x * _zoom, -node.y * _zoom);
      _selectedId = node.id;
    });
    unawaited(_loadPreviewForNode(node));
  }

  void searchAndFly(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return;
    final exact = widget.graph.nodes
        .where((n) => n.title.toLowerCase() == q)
        .firstOrNull;
    final partial = widget.graph.nodes
        .where((n) => n.title.toLowerCase().contains(q))
        .firstOrNull;
    final hit = exact ?? partial;
    if (hit != null) {
      flyToNode(hit);
    }
  }

  void _selectNode(GenreUniverseNode node) {
    if (_pathPickMode) {
      if (_pathStartId == null) {
        setState(() {
          _pathStartId = node.id;
          _selectedId = node.id;
          _highlightedPath = [node.id];
        });
      } else {
        final path = GenreUniverseService.findShortestPath(
          widget.graph,
          _pathStartId!,
          node.id,
        );
        setState(() {
          _selectedId = node.id;
          _highlightedPath = path;
          _pathPickMode = false;
          _pathStartId = null;
        });
      }
      return;
    }
    setState(() {
      _selectedId = node.id;
      _highlightedPath = const [];
    });
    unawaited(_loadPreviewForNode(node));
  }

  Future<void> _loadPreviewForNode(GenreUniverseNode node) async {
    setState(() {
      _loadingPreviewSongs = true;
      _previewSongs = const [];
    });
    try {
      final details = await widget.controller
          .getGenreCategoryPage(node.browseParams, genreName: node.title)
          .timeout(const Duration(seconds: 6));
      if (!mounted || _selectedId != node.id) return;
      setState(() {
        _previewSongs = details.popularSongs.take(4).toList();
        _loadingPreviewSongs = false;
      });
    } catch (_) {
      if (mounted && _selectedId == node.id) {
        setState(() => _loadingPreviewSongs = false);
      }
    }
  }

  void _openGenrePage(GenreUniverseNode node) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GenreScreen(
          controller: widget.controller,
          genreTitle: node.title,
          params: node.browseParams.isNotEmpty ? node.browseParams : null,
          initialCoverUrl: node.thumbnailUrl,
        ),
      ),
    );
  }

  void _moveDpadDirection(Offset dir) {
    if (widget.graph.nodes.isEmpty) return;
    final cur = _selectedId != null
        ? widget.graph.nodeMap[_selectedId!]
        : widget.graph.nodes.first;
    if (cur == null) return;

    GenreUniverseNode? best;
    double bestScore = double.infinity;
    for (final candidate in widget.graph.nodes) {
      if (candidate.id == cur.id) continue;
      final dx = candidate.x - cur.x;
      final dy = candidate.y - cur.y;
      final dot = dx * dir.dx + dy * dir.dy;
      if (dot <= 8) continue;
      final dist = math.sqrt(dx * dx + dy * dy);
      final alignPenalty = dist / (dot / dist).clamp(0.25, 1.0);
      if (alignPenalty < bestScore) {
        bestScore = alignPenalty;
        best = candidate;
      }
    }
    if (best != null) {
      flyToNode(best, targetZoom: _zoom);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ArgonTheme.of(context);
    final selectedNode =
        _selectedId != null ? widget.graph.nodeMap[_selectedId!] : null;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _moveDpadDirection(const Offset(1, 0)),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _moveDpadDirection(const Offset(-1, 0)),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _moveDpadDirection(const Offset(0, 1)),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _moveDpadDirection(const Offset(0, -1)),
        const SingleActivator(LogicalKeyboardKey.equal): () =>
            setState(() => _zoom = (_zoom * 1.18).clamp(0.35, 2.5)),
        const SingleActivator(LogicalKeyboardKey.minus): () =>
            setState(() => _zoom = (_zoom / 1.18).clamp(0.35, 2.5)),
      },
      child: Focus(
        child: ClipRRect(
          borderRadius:
              BorderRadius.circular(widget.isCompactPreview ? 20 : 0),
          child: LayoutBuilder(
            builder: (context, constraints) {
              _viewportSize = Size(constraints.maxWidth, constraints.maxHeight);
              return Stack(
                children: [
                  Positioned.fill(
                    child: Listener(
                      onPointerSignal: (event) {
                        if (event is PointerScrollEvent) {
                          _inertiaTicker.stop();
                          final factor =
                              event.scrollDelta.dy < 0 ? 1.12 : 0.89;
                          setState(() {
                            _zoom = (_zoom * factor).clamp(0.35, 2.5);
                          });
                        }
                      },
                      child: MouseRegion(
                        onHover: (ev) {
                          final hit = GenreUniversePainter.hitTestNode(
                            widget.graph,
                            ev.localPosition,
                            _viewportSize,
                            _pan,
                            _zoom,
                          );
                          if (hit?.id != _hoveredId) {
                            setState(() => _hoveredId = hit?.id);
                          }
                        },
                        child: GestureDetector(
                          onTapUp: (details) {
                            final hit = GenreUniversePainter.hitTestNode(
                              widget.graph,
                              details.localPosition,
                              _viewportSize,
                              _pan,
                              _zoom,
                            );
                            if (hit != null) {
                              _selectNode(hit);
                            } else {
                              setState(() {
                                _selectedId = null;
                                _highlightedPath = const [];
                              });
                            }
                          },
                          onScaleStart: (details) {
                            _inertiaTicker.stop();
                            _velocity = Offset.zero;
                            _baseScaleZoom = _zoom;
                            _lastFocal = details.localFocalPoint;
                          },
                          onScaleUpdate: (details) {
                            setState(() {
                              final delta = details.localFocalPoint - _lastFocal;
                              _lastFocal = details.localFocalPoint;
                              _pan += delta;
                              if ((details.scale - 1.0).abs() > 0.01) {
                                _zoom = (_baseScaleZoom * details.scale)
                                    .clamp(0.35, 2.5);
                              }
                            });
                          },
                          onScaleEnd: (details) {
                            final v = details.velocity.pixelsPerSecond * 0.016;
                            if (v.distance > 1.2) {
                              _velocity = Offset(
                                v.dx.clamp(-24, 24),
                                v.dy.clamp(-24, 24),
                              );
                              _inertiaTicker.start();
                            }
                          },
                          child: CustomPaint(
                            key: const Key('genre_universe_canvas'),
                            size: _viewportSize,
                            painter: GenreUniversePainter(
                              graph: widget.graph,
                              pan: _pan,
                              zoom: _zoom,
                              selectedId: _selectedId,
                              hoveredId: _hoveredId,
                              myUniverseOnly: _myUniverseOnly,
                              highlightedPath: _highlightedPath,
                              theme: t,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Top Controls Toolbar
                  Positioned(
                    top: 12,
                    left: 12,
                    right: 12,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: widget.isCompactPreview ? 210 : 260,
                          height: 38,
                          child: TextField(
                            key: const Key('genre_universe_search'),
                            controller: _searchController,
                            style: TextStyle(
                              color: t.textPrimary,
                              fontSize: 13,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Fly to genre...',
                              hintStyle: TextStyle(
                                color: t.textMuted,
                                fontSize: 12.5,
                              ),
                              prefixIcon: Icon(Icons.search_rounded,
                                  size: 18, color: t.accent),
                              filled: true,
                              fillColor:
                                  t.surfaceCard.withValues(alpha: 0.90),
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(20),
                                borderSide:
                                    BorderSide(color: t.borderSubtle),
                              ),
                            ),
                            onSubmitted: searchAndFly,
                          ),
                        ),
                        _pillBtn(
                          t,
                          icon: Icons.auto_awesome_rounded,
                          label: 'Surprise me',
                          active: false,
                          onTap: () {
                            final node = GenreUniverseService.pickSurpriseGenre(
                              widget.graph,
                            );
                            if (node != null) flyToNode(node);
                          },
                        ),
                        _pillBtn(
                          t,
                          icon: Icons.person_pin_circle_rounded,
                          label: 'My universe',
                          active: _myUniverseOnly,
                          onTap: () => setState(
                              () => _myUniverseOnly = !_myUniverseOnly),
                        ),
                        _pillBtn(
                          t,
                          icon: Icons.route_rounded,
                          label: _pathPickMode
                              ? (_pathStartId == null
                                  ? 'Pick start'
                                  : 'Pick target')
                              : 'Find path',
                          active: _pathPickMode || _highlightedPath.length > 1,
                          onTap: () => setState(() {
                            _pathPickMode = !_pathPickMode;
                            _pathStartId = null;
                            if (!_pathPickMode) _highlightedPath = const [];
                          }),
                        ),
                        _pillBtn(
                          t,
                          icon: Icons.info_outline_rounded,
                          label: 'Legend',
                          active: _showLegend,
                          onTap: () =>
                              setState(() => _showLegend = !_showLegend),
                        ),
                        if (widget.onOpenFullscreen != null)
                          _pillBtn(
                            t,
                            icon: Icons.open_in_full_rounded,
                            label: 'Fullscreen',
                            active: false,
                            onTap: widget.onOpenFullscreen!,
                          ),
                      ],
                    ),
                  ),

                  // Legend card
                  if (_showLegend)
                    Positioned(
                      top: 62,
                      right: 14,
                      child: Container(
                        width: 240,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: t.surfaceCard.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: t.borderLight),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Universe Legend',
                              style: TextStyle(
                                color: t.textPrimary,
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 6),
                            _legendRow(t, t.accent, 'Glow: Genres you listen to'),
                            _legendRow(t, t.textMuted, 'Dimmed: Unexplored genres'),
                            _legendRow(t, Colors.amberAccent, 'Amber Ring: Trending / popular'),
                            _legendRow(t, const Color(0xFF2EE6C5), 'Dots: Songs • Albums • Playlists • Artists'),
                          ],
                        ),
                      ),
                    ),

                  // Zoom +/- controls
                  Positioned(
                    right: 14,
                    bottom: selectedNode != null ? 148 : 14,
                    child: Column(
                      children: [
                        _zoomBtn(t, Icons.add_rounded, () {
                          setState(() => _zoom = (_zoom * 1.2).clamp(0.35, 2.5));
                        }),
                        const SizedBox(height: 6),
                        _zoomBtn(t, Icons.remove_rounded, () {
                          setState(() => _zoom = (_zoom / 1.2).clamp(0.35, 2.5));
                        }),
                        const SizedBox(height: 6),
                        _zoomBtn(t, Icons.center_focus_strong_rounded, () {
                          setState(() {
                            _pan = Offset.zero;
                            _zoom = widget.isCompactPreview ? 0.55 : 0.88;
                          });
                        }),
                      ],
                    ),
                  ),

                  // Selected Genre Preview Card
                  if (selectedNode != null)
                    Positioned(
                      left: 14,
                      right: 14,
                      bottom: 14,
                      child: _buildPreviewCard(t, selectedNode),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _legendRow(ArgonThemeData t, Color color, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: t.textSecondary, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pillBtn(
    ArgonThemeData t, {
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? t.accent.withValues(alpha: 0.24)
              : t.surfaceCard.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active ? t.accent : t.borderSubtle,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: active ? t.accent : t.textPrimary),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: active ? t.accent : t.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _zoomBtn(ArgonThemeData t, IconData icon, VoidCallback onTap) {
    return Material(
      color: t.surfaceCard.withValues(alpha: 0.92),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(icon, size: 18, color: t.textPrimary),
        ),
      ),
    );
  }

  Widget _buildPreviewCard(ArgonThemeData t, GenreUniverseNode node) {
    final badges = <String>[
      if (node.hasSongs) 'Songs',
      if (node.hasAlbums) 'Albums',
      if (node.hasPlaylists) 'Playlists',
      if (node.hasArtists) 'Artists',
    ];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.surfaceCard.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: Color(node.familyColorValue).withValues(alpha: 0.6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: Color(node.familyColorValue),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${node.title} • ${node.family}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: t.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
              Text(
                badges.join(' · '),
                style: TextStyle(color: t.textMuted, fontSize: 11),
              ),
              const SizedBox(width: 8),
              IconButton(
                icon: Icon(Icons.close_rounded, size: 18, color: t.textMuted),
                onPressed: () => setState(() => _selectedId = null),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
            ],
          ),
          if (_highlightedPath.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Path: ${_highlightedPath.map((id) => widget.graph.nodeMap[id]?.title ?? id).join(' → ')}',
                style: TextStyle(
                  color: t.accent,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          if (_loadingPreviewSongs)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: LinearProgressIndicator(minHeight: 2),
            )
          else if (_previewSongs.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Preview: ${_previewSongs.map((s) => s.title).join(' · ')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: t.textSecondary, fontSize: 12),
              ),
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: () {
                  if (_previewSongs.isNotEmpty) {
                    widget.controller.playQueue(_previewSongs);
                  } else {
                    _openGenrePage(node);
                  }
                },
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Play'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: t.accent,
                  foregroundColor: t.playButtonForeground,
                ),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  if (_previewSongs.isNotEmpty) {
                    final shuffled = List<Track>.from(_previewSongs)..shuffle();
                    widget.controller.playQueue(shuffled);
                  } else {
                    _openGenrePage(node);
                  }
                },
                icon: const Icon(Icons.shuffle_rounded, size: 16),
                label: const Text('Shuffle'),
              ),
              OutlinedButton.icon(
                onPressed: () => _openGenrePage(node),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('Open Genre'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
