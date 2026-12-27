import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/argon_theme.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../domain/models/music_models.dart';
import '../../../domain/musical_universe/musical_universe_models.dart';
import '../../../domain/musical_universe/musical_universe_service.dart';
import '../../controllers/player_controller.dart';
import '../../../core/widgets/argon_motion_widgets.dart';
import '../../screens/musical_universe_fullscreen_page.dart';

/// Highly Interactive Canvas & Constellation Widget for Exploring Musical Universes
class MusicalUniverseWidget extends StatefulWidget {
  final Track track;
  final PlayerController controller;
  final bool isFullscreen;

  const MusicalUniverseWidget({
    super.key,
    required this.track,
    required this.controller,
    this.isFullscreen = false,
  });

  @override
  State<MusicalUniverseWidget> createState() => _MusicalUniverseWidgetState();
}

class _MusicalUniverseWidgetState extends State<MusicalUniverseWidget>
    with SingleTickerProviderStateMixin {
  late Track _currentCenterTrack;
  MusicalUniverse? _universe;
  bool _isLoading = true;
  UniverseNode? _selectedNode;

  // Space Exploration Journey History (Breadcrumbs)
  final List<Track> _travelHistory = [];

  // Drag physics: custom drag offset per satellite node (keyed by track.id)
  final Map<String, Offset> _dragOffsets = {};

  // Filters
  String? _selectedMood;
  String? _selectedDecade;
  bool _obscureOnly = false;
  UniverseBranchType? _focusedBranch;

  // Canvas transformation (pan & zoom)
  Offset _panOffset = Offset.zero;
  double _scale = 1.0;
  double _baseScale = 1.0;
  final FocusNode _universeFocusNode = FocusNode();

  // Starlight pulse and audio aura animation
  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _currentCenterTrack = widget.track;
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat(reverse: true);
    _loadUniverse();
  }

  @override
  void didUpdateWidget(covariant MusicalUniverseWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.id != widget.track.id && _currentCenterTrack.id != widget.track.id) {
      _currentCenterTrack = widget.track;
      _dragOffsets.clear();
      _loadUniverse();
    }
  }

  @override
  void dispose() {
    _universeFocusNode.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _loadUniverse() async {
    setState(() => _isLoading = true);
    try {
      final pool = widget.controller.queue;
      final universe = await MusicalUniverseService.instance.generateUniverse(
        _currentCenterTrack,
        repository: widget.controller.repository,
        database: widget.controller.database,
        libraryPool: pool,
      );
      if (mounted) {
        setState(() {
          _universe = universe;
          _isLoading = false;
          _selectedNode = null;
          _panOffset = Offset.zero;
          _scale = 1.0;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _travelToNode(UniverseNode node) {
    setState(() {
      _travelHistory.add(_currentCenterTrack);
      _currentCenterTrack = node.track;
      _dragOffsets.clear();
    });
    _loadUniverse();
  }

  void _travelBack() {
    if (_travelHistory.isEmpty) return;
    setState(() {
      _currentCenterTrack = _travelHistory.removeLast();
      _dragOffsets.clear();
    });
    _loadUniverse();
  }

  void _travelToHistoryTrack(int index) {
    if (index < 0 || index >= _travelHistory.length) return;
    final targetTrack = _travelHistory[index];
    setState(() {
      _travelHistory.removeRange(index, _travelHistory.length);
      _currentCenterTrack = targetTrack;
      _dragOffsets.clear();
    });
    _loadUniverse();
  }

  void _resetCanvasTransform() {
    setState(() {
      _panOffset = Offset.zero;
      _scale = 1.0;
      _baseScale = 1.0;
      _dragOffsets.clear();
    });
  }

  void _nudgePan(Offset delta) {
    setState(() {
      _panOffset += delta;
    });
  }

  void _zoomBy(double factor, {Offset? focalLocal, Size? viewport}) {
    final prev = _scale;
    final next = (_scale * factor).clamp(0.45, 2.8);
    if ((next - prev).abs() < 0.001) return;
    setState(() {
      if (focalLocal != null && viewport != null) {
        final center = Offset(viewport.width / 2, viewport.height / 2);
        final worldUnderPointer = (focalLocal - center - _panOffset) / prev;
        _scale = next;
        _panOffset = focalLocal - center - worldUnderPointer * next;
      } else {
        _scale = next;
      }
    });
  }

  Future<void> _saveUniversePlaylist(ArgonThemeData theme) async {
    if (_universe == null) return;
    final db = widget.controller.database;
    final count = await MusicalUniverseService.instance.saveUniverseAsPlaylist(db, _universe!);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: theme.surfaceElevated,
          content: Text(
            '✓ Saved Musical Universe ($count tracks) to Playlists!',
            style: TextStyle(color: theme.accent, fontWeight: FontWeight.bold),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _saveBranchPlaylist(UniverseBranchType branch, ArgonThemeData theme) async {
    if (_universe == null) return;
    final db = widget.controller.database;
    final count = await MusicalUniverseService.instance.saveBranchAsPlaylist(db, _universe!, branch);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: theme.surfaceElevated,
          content: Text(
            '✓ Created playlist "${_universe!.centerTrack.title} (${branch.displayName})" ($count tracks)!',
            style: TextStyle(color: theme.accent, fontWeight: FontWeight.bold),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);

    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: theme.accent, strokeWidth: 2.5),
            const SizedBox(height: 16),
            Text(
              'Mapping Musical Universe...',
              style: TextStyle(
                color: theme.textSecondary,
                fontSize: 13,
                letterSpacing: 0.8,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }

    if (_universe == null) {
      return Center(
        child: Text(
          'Unable to map universe for this track',
          style: TextStyle(color: theme.textMuted),
        ),
      );
    }

    final filteredNodes = _universe!.filter(
      mood: _selectedMood,
      decade: _selectedDecade,
      obscureOnly: _obscureOnly,
    ).where((n) => _focusedBranch == null || n.branchType == _focusedBranch).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportSize = Size(constraints.maxWidth, constraints.maxHeight);
        final canvasCenter = Offset(constraints.maxWidth / 2, constraints.maxHeight / 2);

        return Focus(
          focusNode: _universeFocusNode,
          onKeyEvent: (node, event) {
            if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
              return KeyEventResult.ignored;
            }
            const step = 42.0;
            final key = event.logicalKey;
            if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.keyA) {
              _nudgePan(const Offset(step, 0));
              return KeyEventResult.handled;
            } else if (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.keyD) {
              _nudgePan(const Offset(-step, 0));
              return KeyEventResult.handled;
            } else if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.keyW) {
              _nudgePan(const Offset(0, step));
              return KeyEventResult.handled;
            } else if (key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.keyS) {
              _nudgePan(const Offset(0, -step));
              return KeyEventResult.handled;
            } else if (key == LogicalKeyboardKey.equal || key == LogicalKeyboardKey.numpadAdd) {
              _zoomBy(1.15);
              return KeyEventResult.handled;
            } else if (key == LogicalKeyboardKey.minus || key == LogicalKeyboardKey.numpadSubtract) {
              _zoomBy(0.87);
              return KeyEventResult.handled;
            } else if (key == LogicalKeyboardKey.digit0 || key == LogicalKeyboardKey.home) {
              _resetCanvasTransform();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: ClipRect(
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerSignal: (signal) {
                if (signal is PointerScrollEvent) {
                  final factor = signal.scrollDelta.dy < 0 ? 1.12 : 0.89;
                  _zoomBy(factor, focalLocal: signal.localPosition, viewport: viewportSize);
                }
              },
              child: Stack(
                children: [
                  // Interactive Cosmic Starfield & Graph Canvas (drag anywhere to pan, pinch/scroll to zoom, double-tap to recenter)
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _universeFocusNode.requestFocus(),
                      onDoubleTap: _resetCanvasTransform,
                      onScaleStart: (_) {
                        _universeFocusNode.requestFocus();
                        _baseScale = _scale;
                      },
                      onScaleUpdate: (details) {
                        setState(() {
                          _panOffset += details.focalPointDelta;
                          if ((details.scale - 1.0).abs() > 0.001) {
                            _scale = (_baseScale * details.scale).clamp(0.45, 2.8);
                          }
                        });
                      },
                      child: AnimatedBuilder(
                        animation: _pulseController,
                        builder: (context, child) {
                          return CustomPaint(
                            painter: _UniverseCanvasPainter(
                              center: canvasCenter + _panOffset,
                              scale: _scale,
                              theme: theme,
                              nodes: filteredNodes,
                              pulseValue: _pulseController.value,
                              selectedNode: _selectedNode,
                              dragOffsets: _dragOffsets,
                              isPlaying: widget.controller.isPlaying,
                            ),
                            child: const SizedBox.expand(),
                          );
                        },
                      ),
                    ),
                  ),

                  // Center Seed Track Node
                  Positioned(
                    left: (canvasCenter.dx + _panOffset.dx) - (38 * _scale),
                    top: (canvasCenter.dy + _panOffset.dy) - (38 * _scale),
                    child: GestureDetector(
                      onTap: _resetCanvasTransform,
                      child: _buildCenterNode(theme, 76 * _scale),
                    ),
                  ),

                  // Draggable Satellite Nodes
                  for (final node in filteredNodes) ...[
                    _buildPositionedSatelliteNode(node, canvasCenter, theme),
                  ],

                  // Top Header: Controls Bar & Journey Breadcrumb Trail
                  Positioned(
                    top: widget.isFullscreen ? 68 : 12,
                    left: 12,
                    right: 12,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildControlsBar(theme),
                        if (_travelHistory.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          _buildBreadcrumbTrail(theme),
                        ],
                      ],
                    ),
                  ),

                  // Interactive Pan & Zoom Navigation Pad (Bottom-Right)
                  Positioned(
                    right: 12,
                    bottom: _selectedNode != null ? 196 : 14,
                    child: _buildInteractiveNavPad(theme),
                  ),

                  // Bottom Callout / Connection Details Sheet (When a node is tapped)
                  if (_selectedNode != null)
                    Positioned(
                      bottom: 12,
                      left: 12,
                      right: 12,
                      child: _buildNodeCallout(_selectedNode!, theme),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildInteractiveNavPad(ArgonThemeData theme) {
    Widget padBtn({
      required IconData icon,
      required String tooltip,
      required VoidCallback onTap,
    }) {
      return Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 28,
            height: 28,
            child: Icon(icon, size: 17, color: theme.textPrimary),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: theme.surfaceCard.withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.borderLight, width: 0.9),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 12,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              padBtn(
                icon: Icons.keyboard_arrow_up_rounded,
                tooltip: 'Move Up (W / ↑)',
                onTap: () => _nudgePan(const Offset(0, 65)),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  padBtn(
                    icon: Icons.keyboard_arrow_left_rounded,
                    tooltip: 'Move Left (A / ←)',
                    onTap: () => _nudgePan(const Offset(65, 0)),
                  ),
                  padBtn(
                    icon: Icons.center_focus_strong_rounded,
                    tooltip: 'Recenter Universe',
                    onTap: _resetCanvasTransform,
                  ),
                  padBtn(
                    icon: Icons.keyboard_arrow_right_rounded,
                    tooltip: 'Move Right (D / →)',
                    onTap: () => _nudgePan(const Offset(-65, 0)),
                  ),
                ],
              ),
              padBtn(
                icon: Icons.keyboard_arrow_down_rounded,
                tooltip: 'Move Down (S / ↓)',
                onTap: () => _nudgePan(const Offset(0, -65)),
              ),
            ],
          ),
          Container(
            width: 1,
            height: 64,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            color: theme.borderSubtle,
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              padBtn(
                icon: Icons.add_rounded,
                tooltip: 'Zoom In (+)',
                onTap: () => _zoomBy(1.2),
              ),
              const SizedBox(height: 6),
              padBtn(
                icon: Icons.remove_rounded,
                tooltip: 'Zoom Out (-)',
                onTap: () => _zoomBy(0.84),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBreadcrumbTrail(ArgonThemeData theme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: theme.surfaceCard.withOpacity(0.85),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.borderLight, width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PressableScale(
            onPressed: _travelBack,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.arrow_back_rounded, size: 14, color: theme.accent),
                const SizedBox(width: 4),
                Text(
                  'Back',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: theme.accent),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(width: 1, height: 12, color: theme.borderLight),
          const SizedBox(width: 8),
          Icon(Icons.auto_awesome_rounded, size: 12, color: theme.textMuted),
          const SizedBox(width: 4),
          Flexible(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (int i = 0; i < _travelHistory.length; i++) ...[
                    InkWell(
                      onTap: () => _travelToHistoryTrack(i),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        child: Text(
                          _travelHistory[i].title,
                          style: TextStyle(fontSize: 10, color: theme.textSecondary),
                        ),
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, size: 12, color: theme.textMuted),
                  ],
                  Text(
                    _currentCenterTrack.title,
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: theme.accent),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildControlsBar(ArgonThemeData theme) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          // Obscure Gems Filter
          _buildFilterChip(
            label: '✦ Obscure Gems',
            isSelected: _obscureOnly,
            color: const Color(0xFFFFD700),
            onTap: () => setState(() => _obscureOnly = !_obscureOnly),
            theme: theme,
          ),
          const SizedBox(width: 6),

          // Branch Filter Dropdown / Pills
          for (final branch in UniverseBranchType.values) ...[
            _buildFilterChip(
              label: branch.displayName,
              icon: branch.icon,
              isSelected: _focusedBranch == branch,
              color: branch.defaultColor,
              onTap: () => setState(() {
                _focusedBranch = (_focusedBranch == branch) ? null : branch;
              }),
              theme: theme,
            ),
            const SizedBox(width: 6),
          ],

          // Save Universe Button
          PressableScale(
            onPressed: () => _saveUniversePlaylist(theme),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: theme.surfaceCard,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: theme.accent.withOpacity(0.5), width: 1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.playlist_add_check_rounded, size: 14, color: theme.accent),
                  const SizedBox(width: 4),
                  Text(
                    'Save Universe',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: theme.accent),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),

          // Reset Positions Button (if user dragged nodes or panned)
          if (_dragOffsets.isNotEmpty || _panOffset != Offset.zero || _scale != 1.0) ...[
            PressableScale(
              onPressed: _resetCanvasTransform,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: theme.surfaceCard,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: theme.borderLight, width: 0.8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.center_focus_strong_rounded, size: 13, color: theme.textSecondary),
                    const SizedBox(width: 4),
                    Text(
                      'Recenter',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: theme.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],

          // Fullscreen Explore Button
          if (!widget.isFullscreen) ...[
            PressableScale(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => MusicalUniverseFullscreenPage(
                      track: _currentCenterTrack,
                      controller: widget.controller,
                    ),
                  ),
                );
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: theme.surfaceCard,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: theme.borderLight, width: 0.8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.fullscreen_rounded, size: 14, color: theme.textPrimary),
                    const SizedBox(width: 4),
                    Text(
                      'Deep Dive',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: theme.textPrimary),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    IconData? icon,
    required bool isSelected,
    required Color color,
    required VoidCallback onTap,
    required ArgonThemeData theme,
  }) {
    return PressableScale(
      onPressed: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? color.withOpacity(0.22) : (theme.isLight ? Colors.black.withOpacity(0.04) : Colors.white.withOpacity(0.06)),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? color : theme.borderLight,
            width: isSelected ? 1.2 : 0.8,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13, color: isSelected ? color : theme.textSecondary),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? color : theme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCenterNode(ArgonThemeData theme, double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: theme.accent.withOpacity(0.4),
            blurRadius: 18,
            spreadRadius: 3,
          ),
        ],
        border: Border.all(color: theme.accent, width: 2.5),
      ),
      child: ClipOval(
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: ArgonArtworkImage(
                url: _currentCenterTrack.coverUrl,
                width: size,
                height: size,
              ),
            ),
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Container(
                color: Colors.black.withOpacity(0.7),
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: const Text(
                  'CENTER',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 8,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPositionedSatelliteNode(
    UniverseNode node,
    Offset canvasCenter,
    ArgonThemeData theme,
  ) {
    final drag = _dragOffsets[node.track.id] ?? Offset.zero;
    final nodeSize = node.radius * 2 * _scale;
    final nodeCenter = (canvasCenter + _panOffset + Offset(node.distance * math.cos(node.angle), node.distance * math.sin(node.angle)) * _scale) + drag;

    return Positioned(
      left: nodeCenter.dx - (node.radius * _scale),
      top: nodeCenter.dy - (node.radius * _scale),
      child: GestureDetector(
        onPanUpdate: (details) {
          setState(() {
            _dragOffsets[node.track.id] = (_dragOffsets[node.track.id] ?? Offset.zero) + details.delta;
          });
        },
        onDoubleTap: () {
          setState(() {
            _dragOffsets.remove(node.track.id);
          });
        },
        onTap: () {
          setState(() {
            _selectedNode = (_selectedNode == node) ? null : node;
          });
        },
        child: _buildSatelliteNode(node, theme, nodeSize),
      ),
    );
  }

  Widget _buildSatelliteNode(UniverseNode node, ArgonThemeData theme, double size) {
    final isSelected = _selectedNode == node;
    final branchColor = node.branchType.defaultColor;
    final isPlayingThis = widget.controller.currentTrack?.id == node.track.id;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: isSelected ? size * 1.25 : size,
      height: isSelected ? size * 1.25 : size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: isSelected ? branchColor.withOpacity(0.8) : (isPlayingThis ? theme.accent.withOpacity(0.7) : branchColor.withOpacity(0.3)),
            blurRadius: isSelected ? 16 : (isPlayingThis ? 12 : 8),
            spreadRadius: isSelected ? 2 : (isPlayingThis ? 2 : 0),
          ),
        ],
        border: Border.all(
          color: isSelected ? Colors.white : (isPlayingThis ? theme.accent : branchColor),
          width: isSelected ? 2.5 : (isPlayingThis ? 2.0 : 1.5),
        ),
      ),
      child: ClipOval(
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: ArgonArtworkImage(
                url: node.track.coverUrl,
                width: size,
                height: size,
              ),
            ),
            if (node.isObscure)
              Positioned(
                top: 2,
                right: 2,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: const BoxDecoration(
                    color: Color(0xFFFFD700),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.star, size: 8, color: Colors.black),
                ),
              ),
            if (isPlayingThis)
              Positioned(
                bottom: 2,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: theme.accent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Icon(Icons.graphic_eq_rounded, size: 10, color: Colors.black),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildNodeCallout(UniverseNode node, ArgonThemeData theme) {
    return GlassContainer(
      borderRadius: BorderRadius.circular(18),
      padding: const EdgeInsets.all(14),
      customBorder: Border.all(color: node.branchType.defaultColor.withOpacity(0.7), width: 1.2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: ArgonArtworkImage(
                  url: node.track.coverUrl,
                  width: 44,
                  height: 44,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: node.branchType.defaultColor.withOpacity(0.2),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(node.branchType.icon, size: 11, color: node.branchType.defaultColor),
                              const SizedBox(width: 3),
                              Text(
                                node.branchType.displayName,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: node.branchType.defaultColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (node.isObscure) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFD700).withOpacity(0.2),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text(
                              '✦ Obscure Gem',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFFFD700),
                              ),
                            ),
                          ),
                        ],
                        const Spacer(),
                        Text(
                          '${(node.similarityScore * 100).round()}% Match',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: theme.accent),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      node.track.title,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: theme.textPrimary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      node.track.artistName,
                      style: TextStyle(fontSize: 11, color: theme.textSecondary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => setState(() => _selectedNode = null),
                color: theme.textSecondary,
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Connection Reason Banner
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: theme.isLight ? Colors.black.withOpacity(0.04) : Colors.white.withOpacity(0.05),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: theme.borderLight, width: 0.6),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.auto_awesome_rounded, size: 14, color: theme.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    node.connectionReason,
                    style: TextStyle(fontSize: 11, color: theme.textSecondary, height: 1.35),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Action Buttons: Play Now / Travel Here / Queue / Create Branch Playlist
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.accent,
                    foregroundColor: theme.playButtonForeground,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('Play Now', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  onPressed: () {
                    widget.controller.playTrackItem(node.track);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.textPrimary,
                    side: BorderSide(color: theme.borderLight),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  icon: const Icon(Icons.travel_explore_rounded, size: 16),
                  label: const Text('Travel Here', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  onPressed: () => _travelToNode(node),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                style: IconButton.styleFrom(
                  backgroundColor: theme.surfaceCard,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: theme.borderLight)),
                ),
                icon: Icon(Icons.queue_music_rounded, size: 18, color: theme.textPrimary),
                tooltip: 'Add to Queue',
                onPressed: () {
                  widget.controller.addToQueue(node.track);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: theme.surfaceElevated,
                      content: Text('✓ Queued "${node.track.title}"', style: TextStyle(color: theme.accent)),
                      behavior: SnackBarBehavior.floating,
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
              ),
              const SizedBox(width: 6),
              IconButton(
                style: IconButton.styleFrom(
                  backgroundColor: theme.surfaceCard,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: theme.borderLight)),
                ),
                icon: Icon(Icons.playlist_add_rounded, size: 18, color: theme.accent),
                tooltip: 'Create Branch Playlist',
                onPressed: () => _saveBranchPlaylist(node.branchType, theme),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Custom painter for the cosmic universe graph
class _UniverseCanvasPainter extends CustomPainter {
  final Offset center;
  final double scale;
  final ArgonThemeData theme;
  final List<UniverseNode> nodes;
  final double pulseValue;
  final UniverseNode? selectedNode;
  final Map<String, Offset> dragOffsets;
  final bool isPlaying;

  _UniverseCanvasPainter({
    required this.center,
    required this.scale,
    required this.theme,
    required this.nodes,
    required this.pulseValue,
    this.selectedNode,
    required this.dragOffsets,
    required this.isPlaying,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Draw subtle concentric orbital rings
    final orbitPaint = Paint()
      ..color = theme.accent.withOpacity(0.08 + (pulseValue * 0.04))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (double r = 130.0; r <= 280.0; r += 50.0) {
      canvas.drawCircle(center, r * scale, orbitPaint);
    }

    // 2. Center Node Pulsing Soundwave Aura (when audio is playing)
    if (isPlaying) {
      final auraPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      for (int i = 1; i <= 3; i++) {
        final phase = (pulseValue + (i * 0.33)) % 1.0;
        final auraRadius = (38.0 * scale) + (phase * 35.0 * scale);
        final auraAlpha = ((1.0 - phase) * 0.40).clamp(0.0, 1.0);
        auraPaint.color = theme.accent.withOpacity(auraAlpha);
        canvas.drawCircle(center, auraRadius, auraPaint);
      }
    }

    // 3. Draw starlight background particles
    final starPaint = Paint()..style = PaintingStyle.fill;
    final random = math.Random(42);
    for (int i = 0; i < 40; i++) {
      final sx = (random.nextDouble() * size.width);
      final sy = (random.nextDouble() * size.height);
      final starAlpha = 0.15 + (math.sin(pulseValue * math.pi + i) * 0.15);
      starPaint.color = Colors.white.withOpacity(starAlpha.clamp(0.05, 0.4));
      canvas.drawCircle(Offset(sx, sy), (1.0 + (i % 2)).toDouble(), starPaint);
    }

    // 4. Draw luminous connection paths from center to satellite nodes
    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (final node in nodes) {
      final drag = dragOffsets[node.track.id] ?? Offset.zero;
      final target = (center + Offset(node.distance * math.cos(node.angle), node.distance * math.sin(node.angle)) * scale) + drag;
      final isSelected = selectedNode == node;
      final branchColor = node.branchType.defaultColor;

      linePaint.color = isSelected
          ? branchColor.withOpacity(0.9)
          : branchColor.withOpacity(0.25 + (pulseValue * 0.1));
      linePaint.strokeWidth = isSelected ? 2.5 : 1.2;

      canvas.drawLine(center, target, linePaint);

      // Flowing photon starlight on connection thread
      final photonProgress = (pulseValue + (node.angle / (2 * math.pi))) % 1.0;
      final photonPos = Offset.lerp(center, target, photonProgress)!;
      final photonPaint = Paint()
        ..color = isSelected ? Colors.white : branchColor.withOpacity(0.85)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(photonPos, isSelected ? 3.5 : 2.0, photonPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _UniverseCanvasPainter oldDelegate) {
    return oldDelegate.center != center ||
        oldDelegate.scale != scale ||
        oldDelegate.pulseValue != pulseValue ||
        oldDelegate.selectedNode != selectedNode ||
        oldDelegate.nodes.length != nodes.length ||
        oldDelegate.dragOffsets.length != dragOffsets.length ||
        oldDelegate.isPlaying != isPlaying;
  }
}
