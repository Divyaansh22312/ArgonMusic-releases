import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_colors.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/core/widgets/glass_container.dart';

double _srgbLuminance(Color color) {
  double channel(double c) {
    c = c / 255.0;
    return (c <= 0.04045) ? (c / 12.92) : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  final r = channel(color.r * 255);
  final g = channel(color.g * 255);
  final b = channel(color.b * 255);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

double contrastRatio(Color fg, Color bg) {
  final l1 = _srgbLuminance(fg);
  final l2 = _srgbLuminance(bg);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

Widget buildThemedAppView(ArgonThemeData theme, {required bool isMobile}) {
  return ArgonTheme(
    theme: theme,
    child: Builder(
      builder: (context) {
        final t = context.argonTheme;
        return Scaffold(
          backgroundColor: t.background,
          body: SafeArea(
            child: Row(
              children: [
                if (!isMobile)
                  // Desktop Sidebar
                  Container(
                    width: 200,
                    decoration: BoxDecoration(
                      color: t.backgroundSecondary,
                      border: Border(right: BorderSide(color: t.borderSubtle)),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: t.accentGradient,
                              ),
                              child: const Icon(Icons.graphic_eq, color: Colors.white, size: 16),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'ARGON',
                                style: TextStyle(
                                  color: t.textPrimary,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                  letterSpacing: 1.2,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 28),
                        _buildNavItem(Icons.home_filled, 'Home', true, t),
                        _buildNavItem(Icons.explore_outlined, 'Explore', false, t),
                        _buildNavItem(Icons.library_music_outlined, 'Library', false, t),
                        _buildNavItem(Icons.auto_awesome, 'AI', false, t),
                        _buildNavItem(Icons.settings_outlined, 'Settings', false, t),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          decoration: BoxDecoration(
                            color: t.badgeBackground,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: t.badgeBorder),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.shield_outlined, color: t.badgeText, size: 14),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'Bit-Perfect',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: t.badgeText,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                // Main Content
                Expanded(
                  child: Column(
                    children: [
                      // Top Bar
                      Container(
                        height: 50,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: t.backgroundSecondary.withValues(alpha: 0.8),
                          border: Border(bottom: BorderSide(color: t.borderSubtle)),
                        ),
                        child: Row(
                          children: [
                            Text(
                              'Now Playing',
                              style: TextStyle(
                                color: t.textPrimary,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: t.badgeBackground,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: t.badgeBorder),
                              ),
                              child: Text(
                                t.isLight ? 'Light' : 'Dark',
                                style: TextStyle(
                                  color: t.badgeText,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Content Body
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Featured Track Glass Container
                              GlassContainer(
                                padding: const EdgeInsets.all(16),
                                borderRadius: BorderRadius.circular(14),
                                child: Row(
                                  children: [
                                    Container(
                                      width: isMobile ? 64 : 80,
                                      height: isMobile ? 64 : 80,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(10),
                                        gradient: t.accentGradient,
                                        boxShadow: [
                                          BoxShadow(
                                            color: t.accent.withValues(alpha: 0.35),
                                            blurRadius: 12,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                      child: const Icon(Icons.music_note, color: Colors.white, size: 36),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Starlight Reverie',
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: t.textPrimary,
                                              fontSize: isMobile ? 15 : 18,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            'Aetheria • Celestial Echoes',
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: t.textSecondary,
                                              fontSize: 12,
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: t.accent.withValues(alpha: 0.15),
                                                  borderRadius: BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  '192 kHz',
                                                  style: TextStyle(
                                                    color: t.accent,
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                              Text(
                                                'Master FLAC',
                                                style: TextStyle(color: t.textMuted, fontSize: 10),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),

                              // Player Controls & Sliders
                              GlassContainer(
                                padding: const EdgeInsets.all(14),
                                borderRadius: BorderRadius.circular(12),
                                child: Column(
                                  children: [
                                    // Progress Bar
                                    Row(
                                      children: [
                                        Text('1:42', style: TextStyle(color: t.textMuted, fontSize: 10)),
                                        Expanded(
                                          child: SliderTheme(
                                            data: SliderThemeData(
                                              trackHeight: 3,
                                              activeTrackColor: t.sliderActiveTrack,
                                              inactiveTrackColor: t.sliderInactiveTrack,
                                              thumbColor: t.sliderThumb,
                                              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                                              overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
                                            ),
                                            child: Slider(
                                              value: 0.42,
                                              onChanged: (v) {},
                                            ),
                                          ),
                                        ),
                                        Text('3:58', style: TextStyle(color: t.textMuted, fontSize: 10)),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        IconButton(
                                          icon: Icon(Icons.shuffle, color: t.textMuted, size: 18),
                                          onPressed: () {},
                                        ),
                                        IconButton(
                                          icon: Icon(Icons.skip_previous, color: t.textPrimary, size: 22),
                                          onPressed: () {},
                                        ),
                                        const SizedBox(width: 6),
                                        Container(
                                          width: 42,
                                          height: 42,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            gradient: t.playButtonBackground,
                                            boxShadow: [
                                              BoxShadow(
                                                color: t.accent.withValues(alpha: 0.4),
                                                blurRadius: 10,
                                              ),
                                            ],
                                          ),
                                          child: Icon(Icons.play_arrow, color: t.playButtonForeground, size: 24),
                                        ),
                                        const SizedBox(width: 6),
                                        IconButton(
                                          icon: Icon(Icons.skip_next, color: t.textPrimary, size: 22),
                                          onPressed: () {},
                                        ),
                                        IconButton(
                                          icon: Icon(Icons.repeat, color: t.textMuted, size: 18),
                                          onPressed: () {},
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Widget _buildNavItem(IconData icon, String label, bool isSelected, ArgonThemeData t) {
  return Container(
    margin: const EdgeInsets.only(bottom: 4),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: isSelected ? t.navSelectedBackground : Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      border: isSelected ? Border.all(color: t.navSelectedBorder) : null,
    ),
    child: Row(
      children: [
        Icon(icon, color: isSelected ? t.navSelectedIcon : t.textMuted, size: 16),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isSelected ? t.navSelectedText : t.textSecondary,
              fontSize: 12,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
        ),
      ],
    ),
  );
}

void main() {
  group('Part 1: Themes Verification', () {
    test('1. Contrast WCAG AA check for all 4 themes', () {
      final darkIce = ArgonThemeData.dark(isGold: false);
      final darkGold = ArgonThemeData.dark(isGold: true);
      final blackPurple = ArgonThemeData.blackAndPurple();
      final whiteGold = ArgonThemeData.light();
      final whiteGreen = ArgonThemeData.whiteAndForestGreen();

      // Normal text threshold: 4.5:1
      expect(contrastRatio(darkIce.textPrimary, darkIce.background), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(darkIce.textSecondary, darkIce.background), greaterThanOrEqualTo(4.5));

      expect(contrastRatio(darkGold.textPrimary, darkGold.background), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(darkGold.textSecondary, darkGold.background), greaterThanOrEqualTo(4.5));

      expect(contrastRatio(blackPurple.textPrimary, blackPurple.background), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(blackPurple.textSecondary, blackPurple.background), greaterThanOrEqualTo(4.5));

      expect(contrastRatio(whiteGold.textPrimary, whiteGold.background), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(whiteGold.textSecondary, whiteGold.background), greaterThanOrEqualTo(4.5));

      expect(contrastRatio(whiteGreen.textPrimary, whiteGreen.background), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(whiteGreen.textSecondary, whiteGreen.background), greaterThanOrEqualTo(4.5));

      // Forest green light theme specific contrast
      final greenContrast = contrastRatio(ArgonColors.forestGreenTextPrimary, ArgonColors.forestGreenBackground);
      expect(greenContrast, greaterThanOrEqualTo(7.0)); // WCAG AAA is 7:1

      // Black & purple dark theme specific contrast
      final purpleContrast = contrastRatio(ArgonColors.purpleDarkTextPrimary, ArgonColors.purpleDarkBackground);
      expect(purpleContrast, greaterThanOrEqualTo(15.0)); // Ultra-high contrast > 15:1
    });

    test('2. Token uniqueness & liquid-glass properties', () {
      final whiteGreen = ArgonThemeData.whiteAndForestGreen();
      final blackPurple = ArgonThemeData.blackAndPurple();

      expect(whiteGreen.isLight, isTrue);
      expect(whiteGreen.accent, ArgonColors.forestGreen);
      expect(whiteGreen.glassBaseFill, const Color(0xF2FFFFFF));

      expect(blackPurple.isLight, isFalse);
      expect(blackPurple.background, ArgonColors.purpleDarkBackground);
      expect(blackPurple.accent, ArgonColors.purpleAccent);
      expect(blackPurple.glassBaseFill, const Color(0xE8120C1C));
    });

    test('3. Custom accent color propagates properly', () {
      const customPink = Color(0xFFE91E63);
      final themed = ArgonThemeData.blackAndPurple(customAccent: customPink);

      expect(themed.accent, customPink);
      expect(themed.sliderActiveTrack, customPink);
      expect(themed.sliderThumb, customPink);
      expect(themed.switchActiveColor, customPink);
      expect(themed.logoBackground, customPink);
    });

    test('4. Settings migration backwards compatibility', () {
      final settings = AppSettings();

      // Simulate legacy JSON with only `accentColor: Gold`
      final legacyJson = {
        'themeMode': 'Dark',
        'accentColor': 'Gold',
      };
      settings.fromJson(legacyJson);

      expect(settings.selectedDarkTheme, 'Dark (Gold)');
      expect(settings.selectedLightTheme, 'White and Gold');

      // Now set to Black & Purple
      settings.setSelectedDarkTheme('Black and Purple');
      expect(settings.selectedDarkTheme, 'Black and Purple');

      // Now set to White and Forest Green
      settings.setSelectedLightTheme('White and Forest Green');
      expect(settings.selectedLightTheme, 'White and Forest Green');

      // Verify toJson serialization includes new fields
      final exported = settings.toJson();
      expect(exported['selectedDarkTheme'], 'Black and Purple');
      expect(exported['selectedLightTheme'], 'White and Forest Green');
      expect(exported['useCustomAccent'], isFalse);
    });

    testWidgets('5. Capture Theme Proof Screenshots (Desktop & Mobile)', (tester) async {
      final dir = Directory('D:/ArgonMusic/docs/screenshots');
      if (!dir.existsSync()) dir.createSync(recursive: true);

      // Desktop Size
      await tester.binding.setSurfaceSize(const Size(1280, 800));

      final themesToCapture = <String, ArgonThemeData>{
        'part1_theme_dark_icewhite.png': ArgonThemeData.dark(isGold: false),
        'part1_theme_dark_gold.png': ArgonThemeData.dark(isGold: true),
        'part1_theme_black_purple.png': ArgonThemeData.blackAndPurple(),
        'part1_theme_white_gold.png': ArgonThemeData.light(),
        'part1_theme_white_forest_green.png': ArgonThemeData.whiteAndForestGreen(),
      };

      for (final entry in themesToCapture.entries) {
        final key = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: RepaintBoundary(
              key: key,
              child: buildThemedAppView(entry.value, isMobile: false),
            ),
          ),
        );
        await tester.pump();

        await tester.runAsync(() async {
          final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 1.0);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File('D:/ArgonMusic/docs/screenshots/${entry.key}')
              .writeAsBytesSync(bytes!.buffer.asUint8List());
        });

        expect(File('D:/ArgonMusic/docs/screenshots/${entry.key}').existsSync(), isTrue);
      }

      // Mobile Size for Forest Green & Black Purple
      await tester.binding.setSurfaceSize(const Size(400, 750));

      final mobileThemes = <String, ArgonThemeData>{
        'part1_theme_black_purple_mobile.png': ArgonThemeData.blackAndPurple(),
        'part1_theme_forest_green_mobile.png': ArgonThemeData.whiteAndForestGreen(),
      };

      for (final entry in mobileThemes.entries) {
        final key = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: RepaintBoundary(
              key: key,
              child: buildThemedAppView(entry.value, isMobile: true),
            ),
          ),
        );
        await tester.pump();

        await tester.runAsync(() async {
          final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 1.0);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File('D:/ArgonMusic/docs/screenshots/${entry.key}')
              .writeAsBytesSync(bytes!.buffer.asUint8List());
        });

        expect(File('D:/ArgonMusic/docs/screenshots/${entry.key}').existsSync(), isTrue);
      }

      await tester.binding.setSurfaceSize(null);
    });
  });
}
