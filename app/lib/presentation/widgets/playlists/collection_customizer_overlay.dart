import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../domain/playlists/playlist_cover_models.dart';
import '../../../domain/playlists/playlist_cover_service.dart';
import 'animated_playlist_cover.dart';

/// Interactive 360-degree HSV Color Picker Wheel with saturation/brightness sliders.
class ArgonColorWheelPicker extends StatefulWidget {
  final Color color;
  final ValueChanged<Color> onChanged;
  final double size;

  const ArgonColorWheelPicker({
    super.key,
    required this.color,
    required this.onChanged,
    this.size = 164,
  });

  @override
  State<ArgonColorWheelPicker> createState() => _ArgonColorWheelPickerState();
}

class _ArgonColorWheelPickerState extends State<ArgonColorWheelPicker> {
  late HSVColor _hsv;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.color);
  }

  @override
  void didUpdateWidget(covariant ArgonColorWheelPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.color.toARGB32() != widget.color.toARGB32()) {
      _hsv = HSVColor.fromColor(widget.color);
    }
  }

  void _updateFromLocalOffset(Offset localPos) {
    final radius = widget.size / 2;
    final dx = localPos.dx - radius;
    final dy = localPos.dy - radius;
    final dist = math.sqrt(dx * dx + dy * dy);
    final sat = (dist / radius).clamp(0.0, 1.0);
    final angleRad = math.atan2(dy, dx);
    final hue = ((angleRad * 180 / math.pi) + 360) % 360;
    final next = _hsv.withHue(hue).withSaturation(sat);
    setState(() => _hsv = next);
    widget.onChanged(next.toColor());
  }

  @override
  Widget build(BuildContext context) {
    final radius = widget.size / 2;
    final angle = _hsv.hue * math.pi / 180;
    final thumbX = radius + math.cos(angle) * (_hsv.saturation * (radius - 8));
    final thumbY = radius + math.sin(angle) * (_hsv.saturation * (radius - 8));
    final activeColor = _hsv.toColor();
    final hex = '#${activeColor.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          key: const Key('collection_color_picker_wheel'),
          onPanDown: (d) => _updateFromLocalOffset(d.localPosition),
          onPanUpdate: (d) => _updateFromLocalOffset(d.localPosition),
          child: SizedBox(
            width: widget.size,
            height: widget.size,
            child: Stack(
              children: [
                CustomPaint(
                  size: Size(widget.size, widget.size),
                  painter: _ColorWheelPainter(value: _hsv.value),
                ),
                Positioned(
                  left: thumbX - 10,
                  top: thumbY - 10,
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: activeColor,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2.5),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.5),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            const Icon(Icons.brightness_6_rounded, size: 15, color: Colors.white70),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 4,
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6.5),
                  activeTrackColor: activeColor,
                  inactiveTrackColor: Colors.white24,
                  thumbColor: Colors.white,
                ),
                child: Slider(
                  value: _hsv.value,
                  min: 0.18,
                  max: 1.0,
                  onChanged: (v) {
                    final next = _hsv.withValue(v);
                    setState(() => _hsv = next);
                    widget.onChanged(next.toColor());
                  },
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: activeColor.withValues(alpha: 0.55)),
              ),
              child: Text(
                hex,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ColorWheelPainter extends CustomPainter {
  final double value;
  const _ColorWheelPainter({required this.value});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final sweep = Paint()
      ..shader = const SweepGradient(
        colors: [
          Color(0xFFFF0000),
          Color(0xFFFFFF00),
          Color(0xFF00FF00),
          Color(0xFF00FFFF),
          Color(0xFF0000FF),
          Color(0xFFFF00FF),
          Color(0xFFFF0000),
        ],
      ).createShader(rect);
    canvas.drawCircle(center, radius, sweep);

    final radial = Paint()
      ..shader = const RadialGradient(
        colors: [Colors.white, Colors.transparent],
      ).createShader(rect);
    canvas.drawCircle(center, radius, radial);

    if (value < 1.0) {
      final dark = Paint()
        ..color = Colors.black.withValues(alpha: (1.0 - value).clamp(0.0, 0.85));
      canvas.drawCircle(center, radius, dark);
    }

    canvas.drawCircle(
      center,
      radius - 1,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white.withValues(alpha: 0.22),
    );
  }

  @override
  bool shouldRepaint(covariant _ColorWheelPainter old) => old.value != value;
}

/// Floating Album & Playlist Customisation Overlay that smoothly collapses into a
/// floating circular orb button so users can preview changes live and re-open anytime.
class CollectionCustomizerOverlay extends StatefulWidget {
  final String collectionId;
  final String collectionTitle;
  final Color initialAccentColor;
  final List<String> trackCoverUrls;
  final ValueChanged<CustomPlaylistCoverConfig> onConfigChanged;
  final VoidCallback onClose;

  const CollectionCustomizerOverlay({
    super.key,
    required this.collectionId,
    required this.collectionTitle,
    required this.initialAccentColor,
    this.trackCoverUrls = const [],
    required this.onConfigChanged,
    required this.onClose,
  });

  @override
  State<CollectionCustomizerOverlay> createState() =>
      _CollectionCustomizerOverlayState();
}

class _CollectionCustomizerOverlayState
    extends State<CollectionCustomizerOverlay> {
  bool _collapsed = false;
  int _activeTab = 0; // 0 = Color Wheel, 1 = Artwork Maker / Picker
  late CustomPlaylistCoverConfig _draft;
  late Color _pickedColor;
  late TextEditingController _labelCtrl;

  @override
  void initState() {
    super.initState();
    _draft = PlaylistCoverService.instance.resolveConfig(
      playlistId: widget.collectionId,
      title: widget.collectionTitle,
    );
    _pickedColor = _draft.accentColorValue != null
        ? Color(_draft.accentColorValue!)
        : widget.initialAccentColor;
    _labelCtrl = TextEditingController(text: _draft.customLabel ?? '');
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    super.dispose();
  }

  Future<void> _applyDraft(CustomPlaylistCoverConfig next) async {
    setState(() => _draft = next);
    await PlaylistCoverService.instance.saveConfig(next);
    widget.onConfigChanged(next);
  }

  Future<void> _pickLocalArtwork() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.image,
      );
      final path = result.isNotEmpty ? result.first.path : null;
      if (path != null && path.isNotEmpty && File(path).existsSync()) {
        await _applyDraft(_draft.copyWith(customImagePath: path));
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final panelWidth = math.min(340.0, screenWidth - 28);

    // Collapsed Floating Circle Orb
    if (_collapsed) {
      return Positioned(
        right: 20,
        bottom: 108,
        child: GestureDetector(
          key: const Key('collection_customizer_floating_circle'),
          onTap: () => setState(() => _collapsed = false),
          child: Tooltip(
            message: 'Expand Customisation Studio',
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutBack,
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: SweepGradient(
                  colors: [
                    _pickedColor,
                    Color.lerp(_pickedColor, const Color(0xFFF6D365), 0.5)!,
                    Color.lerp(_pickedColor, Colors.white, 0.35)!,
                    _pickedColor,
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: _pickedColor.withValues(alpha: 0.48),
                    blurRadius: 22,
                    spreadRadius: 2,
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.55),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(3),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF131318),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                ),
                child: Icon(
                  Icons.palette_rounded,
                  color: _pickedColor,
                  size: 24,
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Expanded Frosted Customisation Panel
    return Positioned(
      right: 16,
      bottom: 96,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            key: const Key('collection_customizer_panel'),
            width: panelWidth,
            constraints: const BoxConstraints(maxHeight: 500),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            decoration: BoxDecoration(
              color: theme.surfaceCard.withValues(alpha: 0.90),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: _pickedColor.withValues(alpha: 0.42),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.52),
                  blurRadius: 30,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header + Collapse-to-Circle & Close actions
                  Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _pickedColor.withValues(alpha: 0.22),
                          border: Border.all(color: _pickedColor),
                        ),
                        child: Icon(Icons.auto_fix_high_rounded, size: 15, color: _pickedColor),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Customize Collection',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: theme.textPrimary,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Tooltip(
                        message: 'Collapse to floating circle',
                        child: IconButton(
                          key: const Key('collection_customizer_collapse_btn'),
                          visualDensity: VisualDensity.compact,
                          icon: Icon(Icons.minimize_rounded, color: theme.textSecondary, size: 20),
                          onPressed: () => setState(() => _collapsed = true),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.close_rounded, color: theme.textMuted, size: 19),
                        onPressed: widget.onClose,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Mode Switcher: Color Wheel vs Artwork Maker/Picker
                  Row(
                    children: [
                      Expanded(
                        child: _buildTabButton(
                          label: 'Color Wheel',
                          icon: Icons.color_lens_rounded,
                          selected: _activeTab == 0,
                          accent: _pickedColor,
                          onTap: () => setState(() => _activeTab = 0),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildTabButton(
                          label: 'Artwork Maker',
                          icon: Icons.brush_rounded,
                          selected: _activeTab == 1,
                          accent: _pickedColor,
                          onTap: () => setState(() => _activeTab = 1),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  if (_activeTab == 0) ...[
                    Center(
                      child: ArgonColorWheelPicker(
                        color: _pickedColor,
                        size: 162,
                        onChanged: (col) {
                          setState(() => _pickedColor = col);
                          final darker = Color.lerp(col, Colors.black, 0.55)!;
                          final lighter = Color.lerp(col, Colors.white, 0.25)!;
                          _applyDraft(_draft.copyWith(
                            paletteId: 'custom_wheel',
                            accentColorValue: col.toARGB32(),
                            customColors: [
                              col.toARGB32(),
                              lighter.toARGB32(),
                              darker.toARGB32(),
                            ],
                          ));
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: const [
                        Color(0xFFD4AF37),
                        Color(0xFF38BDF8),
                        Color(0xFFE11D48),
                        Color(0xFF10B981),
                        Color(0xFF8B5CF6),
                        Color(0xFFF97316),
                      ].map((swatch) {
                        return GestureDetector(
                          onTap: () {
                            setState(() => _pickedColor = swatch);
                            _applyDraft(_draft.copyWith(
                              paletteId: 'custom_wheel',
                              accentColorValue: swatch.toARGB32(),
                              customColors: [
                                swatch.toARGB32(),
                                Color.lerp(swatch, Colors.white, 0.25)!.toARGB32(),
                                Color.lerp(swatch, Colors.black, 0.55)!.toARGB32(),
                              ],
                            ));
                          },
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: swatch,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white54, width: 1.4),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ] else ...[
                    // Artwork Maker & Local Image Picker
                    Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: SizedBox(
                            width: 84,
                            height: 84,
                            child: _draft.customImagePath != null &&
                                    File(_draft.customImagePath!).existsSync()
                                ? Image.file(
                                    File(_draft.customImagePath!),
                                    fit: BoxFit.cover,
                                  )
                                : AnimatedPlaylistCover(
                                    playlistId: widget.collectionId,
                                    title: widget.collectionTitle,
                                    configOverride: _draft,
                                    trackCoverUrls: widget.trackCoverUrls,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ElevatedButton.icon(
                                key: const Key('collection_pick_artwork_btn'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _pickedColor,
                                  foregroundColor: Colors.black,
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                icon: const Icon(Icons.photo_library_rounded, size: 16),
                                label: const Text(
                                  'Pick Image',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                                onPressed: _pickLocalArtwork,
                              ),
                              if (_draft.customImagePath != null) ...[
                                const SizedBox(height: 6),
                                TextButton(
                                  onPressed: () =>
                                      _applyDraft(_draft.copyWith(clearImagePath: true)),
                                  child: Text(
                                    'Use Generated Art',
                                    style: TextStyle(color: theme.textSecondary, fontSize: 11.5),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: AnimatedCoverStyle.values.map((style) {
                          final sel = _draft.style == style && _draft.customImagePath == null;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(style.displayName, style: const TextStyle(fontSize: 11)),
                              selected: sel,
                              selectedColor: _pickedColor.withValues(alpha: 0.25),
                              onSelected: (_) => _applyDraft(
                                _draft.copyWith(style: style, clearImagePath: true),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _labelCtrl,
                      style: TextStyle(color: theme.textPrimary, fontSize: 12.5),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Cover badge / monogram text',
                        hintStyle: TextStyle(color: theme.textMuted, fontSize: 12),
                        filled: true,
                        fillColor: theme.surfaceElevated,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onChanged: (v) => _applyDraft(
                        _draft.copyWith(
                          customLabel: v.trim().isEmpty ? null : v.trim(),
                          clearLabel: v.trim().isEmpty,
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton.icon(
                        icon: const Icon(Icons.restore_rounded, size: 15),
                        label: const Text('Reset', style: TextStyle(fontSize: 12)),
                        onPressed: () async {
                          await PlaylistCoverService.instance.removeConfig(widget.collectionId);
                          final fresh = PlaylistCoverService.instance.resolveConfig(
                            playlistId: widget.collectionId,
                            title: widget.collectionTitle,
                          );
                          setState(() {
                            _draft = fresh;
                            _pickedColor = widget.initialAccentColor;
                            _labelCtrl.text = fresh.customLabel ?? '';
                          });
                          widget.onConfigChanged(fresh);
                        },
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: _pickedColor,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.check_rounded, size: 16),
                        label: const Text('Done', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                        onPressed: widget.onClose,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTabButton({
    required String label,
    required IconData icon,
    required bool selected,
    required Color accent,
    required VoidCallback onTap,
  }) {
    final theme = ArgonTheme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.20) : theme.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? accent : theme.borderSubtle,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 14, color: selected ? accent : theme.textSecondary),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? theme.textPrimary : theme.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
