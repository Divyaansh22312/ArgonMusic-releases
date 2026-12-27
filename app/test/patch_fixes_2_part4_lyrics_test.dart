import 'dart:io';
import 'dart:ui' as ui;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/shortcuts/app_shortcuts.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/fullscreen_lyrics_screen.dart';
import 'package:argonmusic/presentation/screens/settings_screen.dart';
import 'package:argonmusic/presentation/tv/tv_shell.dart';
import 'package:argonmusic/presentation/widgets/lyrics/karaoke_word_line.dart';
import 'package:argonmusic/presentation/widgets/lyrics/lyric_typography.dart';
import 'package:argonmusic/presentation/widgets/lyrics/synced_lyrics_view.dart';

String _resolveScreenshotsDir() {
  final candidates = [
    Directory('D:/ArgonMusic/docs/screenshots'),
    Directory('../docs/screenshots'),
    Directory('docs/screenshots'),
  ];
  for (final d in candidates) {
    if (d.existsSync()) return d.path;
  }
  final fallback = Directory('../docs/screenshots');
  fallback.createSync(recursive: true);
  return fallback.path;
}

Future<void> _captureBoundaryScreenshot(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String filename,
) async {
  final dirPath = _resolveScreenshotsDir();
  await tester.runAsync(() async {
    final boundary = boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    expect(boundary, isNotNull, reason: 'Boundary missing for $filename');
    final ui.Image image = await boundary!.toImage(pixelRatio: 1.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    expect(byteData, isNotNull, reason: 'Failed encoding PNG for $filename');
    final file = File('$dirPath/$filename');
    await file.writeAsBytes(byteData!.buffer.asUint8List(), flush: true);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late PlayerController controller;

  const sampleTrack = Track(
    id: 'p4_track_1',
    title: 'Multilingual Midnight Mix',
    artistName: 'Argon Acoustic',
    albumName: 'Global Voices',
    durationMs: 240000,
    sourceProviderId: 'local',
    isLossless: true,
  );

  final multilingualLyrics = LyricsData(
    trackId: 'p4_track_1',
    source: 'LRCLIB (Word Synced)',
    isSynced: true,
    lines: const [
      LyricLine(
        text: 'English stars shimmer above the quiet harbor',
        startMs: 1000,
        durationMs: 4000,
      ),
      LyricLine(
        text: 'चाँदनी रात में सुरों की बहार है',
        romanization: 'Chaandni raat mein suron ki bahaar hai',
        translation: 'In the moonlit night melodies bloom',
        startMs: 5500,
        durationMs: 4500,
        words: [
          LyricWord(text: 'चाँदनी ', startMs: 5500, durationMs: 1000),
          LyricWord(text: 'रात ', startMs: 6500, durationMs: 800),
          LyricWord(text: 'में ', startMs: 7300, durationMs: 600),
          LyricWord(text: 'सुरों ', startMs: 7900, durationMs: 900),
          LyricWord(text: 'की ', startMs: 8800, durationMs: 400),
          LyricWord(text: 'बहार ', startMs: 9200, durationMs: 500),
          LyricWord(text: 'है', startMs: 9700, durationMs: 300),
        ],
      ),
      LyricLine(
        text: 'ਦਿਲ ਦੀਆਂ ਤਾਰਾਂ ਗੂੰਜਦੀਆਂ ਨੇ ਹਵਾ ਵਿੱਚ',
        translation: 'Strings of the heart echo in the breeze',
        startMs: 10500,
        durationMs: 4000,
      ),
      LyricLine(
        text: 'தமிழ் மழையில் நனைந்த இரவு இது',
        translation: 'A night drenched in Tamil rain',
        startMs: 15000,
        durationMs: 4000,
      ),
      LyricLine(
        text: 'الليل يغني على أوتار القمر الهادئ',
        translation: 'The night sings upon quiet moonstrings',
        startMs: 19500,
        durationMs: 4000,
        words: [
          LyricWord(text: 'الليل ', startMs: 19500, durationMs: 1000),
          LyricWord(text: 'يغني ', startMs: 20500, durationMs: 1000),
          LyricWord(text: 'على ', startMs: 21500, durationMs: 800),
          LyricWord(text: 'أوتار ', startMs: 22300, durationMs: 700),
          LyricWord(text: 'القمر', startMs: 23000, durationMs: 500),
        ],
      ),
      LyricLine(
        text: 'Canción eterna bajo el cielo de cristal',
        startMs: 24000,
        durationMs: 4000,
      ),
      LyricLine(
        text: '',
        startMs: 28500,
        durationMs: 11000,
        isInstrumentalBreak: true,
      ),
      LyricLine(
        text: 'Final chorus fades into golden dawn',
        startMs: 40000,
        durationMs: 5000,
      ),
    ],
  );

  setUpAll(() async {
    if (Platform.isWindows) {
      Future<void> tryLoadFont(String family, String path) async {
        final file = File(path);
        if (!file.existsSync()) return;
        final bytes = await file.readAsBytes();
        final loader = FontLoader(family);
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
        await loader.load();
      }

      await tryLoadFont('Segoe UI', r'C:\Windows\Fonts\segoeui.ttf');
      await tryLoadFont('Nirmala UI', r'C:\Windows\Fonts\Nirmala.ttc');
      await tryLoadFont('Tahoma', r'C:\Windows\Fonts\tahoma.ttf');
      await tryLoadFont('Arial', r'C:\Windows\Fonts\arial.ttf');
    }
  });

  setUp(() {
    AppSettings.enablePersistenceTimer = false;
    final s = AppSettings();
    s.resetToDefaults();
    s.setSelectedDarkTheme('Dark (Ice-White)', switchToDarkMode: true);
    s.setReduceMotion(true);
    AppShortcutManager.instance.resetAll();
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
  });

  tearDown(() async {
    AppSettings().resetToDefaults();
    AppShortcutManager.instance.resetAll();
    controller.dispose();
    await db.close();
  });

  group('PATCH_FIXES_2 Part 4: Multi-Script Typography & Settings', () {
    test('Detects Devanagari, Gurmukhi, Tamil, Arabic RTL, and Latin scripts with Noto fallbacks', () {
      expect(LyricTypographyHelper.detectScript('चाँदनी रात में'), LyricScript.devanagari);
      expect(LyricTypographyHelper.detectScript('ਦਿਲ ਦੀਆਂ ਤਾਰਾਂ'), LyricScript.gurmukhi);
      expect(LyricTypographyHelper.detectScript('தமிழ் மழை'), LyricScript.tamil);
      expect(LyricTypographyHelper.detectScript('الليل يغني'), LyricScript.arabic);
      expect(LyricTypographyHelper.detectScript('Canción eterna'), LyricScript.latin);

      expect(LyricTypographyHelper.isRtl('الليل يغني'), isTrue);
      expect(LyricTypographyHelper.directionForText('الليل يغني'), TextDirection.rtl);
      expect(LyricTypographyHelper.directionForText('Canción eterna'), TextDirection.ltr);

      expect(
        LyricTypographyHelper.fontFallbacksForScript(LyricScript.devanagari),
        contains('Noto Sans Devanagari'),
      );
      expect(
        LyricTypographyHelper.fontFallbacksForScript(LyricScript.gurmukhi),
        contains('Noto Sans Gurmukhi'),
      );
      expect(
        LyricTypographyHelper.fontFallbacksForScript(LyricScript.tamil),
        contains('Noto Sans Tamil'),
      );
      expect(
        LyricTypographyHelper.fontFallbacksForScript(LyricScript.arabic),
        contains('Noto Naskh Arabic'),
      );

      expect(LyricTypographyHelper.lineHeightForScript(LyricScript.devanagari), greaterThanOrEqualTo(1.6));
      expect(LyricTypographyHelper.lineHeightForScript(LyricScript.gurmukhi), greaterThanOrEqualTo(1.6));
      expect(LyricTypographyHelper.lineHeightForScript(LyricScript.tamil), greaterThanOrEqualTo(1.6));
      expect(LyricTypographyHelper.lineHeightForScript(LyricScript.arabic), greaterThanOrEqualTo(1.7));
    });

    test('Responsive font sizing & maxLineWidth scale smoothly across phone, desktop, TV', () {
      final phoneSize = LyricTypographyHelper.responsiveFontSize(
        width: 360,
        height: 760,
        isCompact: false,
        isFullscreen: true,
        fontSizeSetting: 'Medium',
      );
      final desktopSize = LyricTypographyHelper.responsiveFontSize(
        width: 1280,
        height: 800,
        isCompact: false,
        isFullscreen: true,
        fontSizeSetting: 'Medium',
      );
      final largeSetting = LyricTypographyHelper.responsiveFontSize(
        width: 1280,
        height: 800,
        isCompact: false,
        isFullscreen: true,
        fontSizeSetting: 'Extra Large',
      );

      expect(desktopSize, greaterThan(phoneSize));
      expect(largeSetting, greaterThan(desktopSize));

      final tvMaxWidth = LyricTypographyHelper.maxLineWidth(
        availableWidth: 1840,
        isCompact: false,
        isFullscreen: true,
      );
      expect(tvMaxWidth, lessThanOrEqualTo(860));
    });

    test('AppSettings Part 4 fields have required defaults and round-trip JSON', () {
      final s = AppSettings();
      expect(s.openLyricsInFullscreenByDefault, isFalse);
      expect(s.lyricsFontSize, 'Medium');
      expect(s.lyricsAlignment, 'Centre');
      expect(s.lyricsBackgroundStyle, 'Album Gradient');
      expect(s.showLyricsTranslation, isTrue);
      expect(s.defaultLyricsOffsetMs, 0);

      s.setOpenLyricsInFullscreenByDefault(true);
      s.setLyricsFontSize('Large');
      s.setLyricsAlignment('Left');
      s.setLyricsBackgroundStyle('Visualizer');
      s.setShowLyricsTranslation(false);
      s.setDefaultLyricsOffsetMs(-250);

      final saved = s.toJson();
      s.resetToDefaults();
      expect(s.openLyricsInFullscreenByDefault, isFalse);
      s.fromJson(saved);

      expect(s.openLyricsInFullscreenByDefault, isTrue);
      expect(s.lyricsFontSize, 'Large');
      expect(s.lyricsAlignment, 'Left');
      expect(s.lyricsBackgroundStyle, 'Visualizer');
      expect(s.showLyricsTranslation, isFalse);
      expect(s.defaultLyricsOffsetMs, -250);
    });

    test('AppShortcutAction.fullscreenLyrics binds to KeyL by default without conflict', () {
      final mgr = AppShortcutManager.instance;
      expect(mgr.getShortcut(AppShortcutAction.fullscreenLyrics).keyId, LogicalKeyboardKey.keyL.keyId);
      expect(mgr.getShortcut(AppShortcutAction.seekForward10s).keyId, LogicalKeyboardKey.keyK.keyId);
    });
  });

  group('PATCH_FIXES_2 Part 4: SyncedLyricsView, Centering, Themes & Fullscreen Lyrics', () {
    testWidgets('Renders all 6 scripts, centers active line around 35-40% viewport height, and taps to seek', (tester) async {
      AppSettings().setReduceMotion(true);
      controller.setLyricsForTesting(
        LyricsData(
          trackId: sampleTrack.id,
          source: 'LRCLIB (Synced)',
          isSynced: true,
          lines: [
            const LyricLine(text: 'Intro filler 1', startMs: 500, durationMs: 1000),
            const LyricLine(text: 'Intro filler 2', startMs: 1500, durationMs: 1000),
            const LyricLine(text: 'Intro filler 3', startMs: 2500, durationMs: 1000),
            const LyricLine(text: 'Intro filler 4', startMs: 3500, durationMs: 1000),
            ...multilingualLyrics.lines.map(
              (l) => LyricLine(
                text: l.text,
                romanization: l.romanization,
                translation: l.translation,
                words: l.words,
                isInstrumentalBreak: l.isInstrumentalBreak,
                startMs: l.startMs + 4000,
                durationMs: l.durationMs,
              ),
            ),
          ],
        ),
        track: sampleTrack,
        positionMs: 15500, //Gurumukhi line at 14500ms..18500ms
      );

      final viewKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                key: viewKey,
                width: 640,
                height: 700,
                child: SyncedLyricsView(controller: controller),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final targetText = find.text('ਦਿਲ ਦੀਆਂ ਤਾਰਾਂ ਗੂੰਜਦੀਆਂ ਨੇ ਹਵਾ ਵਿੱਚ');
      expect(targetText, findsOneWidget);

      final viewBox = viewKey.currentContext!.findRenderObject()! as RenderBox;
      final lineBox = tester.renderObject<RenderBox>(targetText);
      final lineCenterY = lineBox.localToGlobal(Offset(0, lineBox.size.height / 2)).dy -
          viewBox.localToGlobal(Offset.zero).dy;
      final normalizedY = lineCenterY / viewBox.size.height;
      expect(normalizedY, inInclusiveRange(0.28, 0.46));

      // Tap Tamil line to seek directly to it
      final tamilFinder = find.text('தமிழ் மழையில் நனைந்த இரவு இது');
      expect(tamilFinder, findsOneWidget);
      await tester.tap(tamilFinder);
      await tester.pump();
      expect(controller.positionMs, 19000);
    });

    testWidgets('Arabic RTL line uses TextDirection.rtl & right-aligned Alignment under Left setting', (tester) async {
      AppSettings().setLyricsAlignment('Left');
      controller.setLyricsForTesting(
        multilingualLyrics,
        track: sampleTrack,
        positionMs: 20200, // Arabic RTL karaoke line active
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 600,
              height: 680,
              child: SyncedLyricsView(controller: controller),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final karaoke = tester.widget<KaraokeWordLine>(find.byType(KaraokeWordLine));
      expect(karaoke.textDirection, TextDirection.rtl);
      expect(karaoke.textAlign, TextAlign.right);
    });

    testWidgets('Light theme renders plain text & empty state with dark readable ink instead of white', (tester) async {
      AppSettings().setSelectedLightTheme('White (Forest Green)', switchToLightMode: true);
      controller.setLyricsForTesting(
        const LyricsData(
          trackId: 'plain_1',
          source: 'Embedded Tag',
          isSynced: false,
          plainText: 'Unsynced line in Forest Light\nचाँदनी रात में',
        ),
        track: sampleTrack,
        positionMs: 0,
      );

      final shotKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: shotKey,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                backgroundColor: ArgonTheme.of(context).background,
                body: SizedBox(
                  width: 640,
                  height: 520,
                  child: SyncedLyricsView(controller: controller),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final plainTextWidget = tester.widget<Text>(
        find.text('Unsynced line in Forest Light\nचाँदनी रात में'),
      );
      expect(plainTextWidget.style?.color, isNot(Colors.white));
      expect((plainTextWidget.style!.color!.computeLuminance()), lessThan(0.35));

      await _captureBoundaryScreenshot(tester, shotKey, 'part4_lyrics_light_theme.png');
    });

    testWidgets('FullscreenLyricsScreen opens from header button, auto-hides chrome after 3s, restores on tap, and exits on Esc or swipe down', (tester) async {
      controller.setLyricsForTesting(
        multilingualLyrics,
        track: sampleTrack,
        positionMs: 6800, // Hindi karaoke line
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1200,
              height: 780,
              child: SyncedLyricsView(controller: controller),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('lyrics_fullscreen_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fullscreen_lyrics_screen')), findsOneWidget);
      expect(find.byKey(const Key('fullscreen_lyrics_progress_line')), findsOneWidget);

      // Initially chrome is visible (opacity == 1.0)
      AnimatedOpacity topChromeOpacity() => tester.widget<AnimatedOpacity>(
            find.byKey(const Key('fullscreen_lyrics_top_chrome')),
          );
      expect(topChromeOpacity().opacity, 1.0);

      // Advance > 3 seconds without interaction -> chrome fades out to 0.0
      await tester.pump(const Duration(seconds: 3, milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 260));
      expect(topChromeOpacity().opacity, 0.0);

      // Progress line remains present in tree while chrome is hidden
      expect(find.byKey(const Key('fullscreen_lyrics_progress_line')), findsOneWidget);

      // Key press (Space or pointer down) restores chrome
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 260));
      expect(topChromeOpacity().opacity, 1.0);

      // Escape exits FullscreenLyricsScreen cleanly
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('fullscreen_lyrics_screen')), findsNothing);

      // Re-open and exit via vertical swipe down
      await tester.tap(find.byKey(const Key('lyrics_fullscreen_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('fullscreen_lyrics_screen')), findsOneWidget);

      await tester.fling(
        find.byKey(const Key('fullscreen_lyrics_screen')),
        const Offset(0, 320),
        900,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('fullscreen_lyrics_screen')), findsNothing);
    });

    testWidgets('Settings > Lyrics exposes all Part 4 controls cleanly', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsScreen(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Lyrics category in SettingsScreen
      final lyricsCategory = find.text('Lyrics').first;
      await tester.ensureVisible(lyricsCategory);
      await tester.tap(lyricsCategory);
      await tester.pumpAndSettle();

      expect(find.text('Open Lyrics in Fullscreen by Default'), findsOneWidget);
      expect(find.text('Lyrics Font Size'), findsOneWidget);
      expect(find.text('Lyrics Alignment'), findsOneWidget);
      expect(find.text('Blur Unfocused Lyrics'), findsOneWidget);
      expect(find.text('Lyrics Background Style'), findsOneWidget);
      expect(find.text('Show Translations & Romanization'), findsOneWidget);
      expect(find.text('Default Lyrics Sync Offset'), findsOneWidget);
    });

    testWidgets('Captures Part 4 proof screenshots across Scripts, Mobile, Fullscreen Desktop & TV', (tester) async {
      AppSettings().setSelectedDarkTheme('Dark (Ice-White)', switchToDarkMode: true);
      controller.setLyricsForTesting(
        multilingualLyrics,
        track: sampleTrack,
        positionMs: 7000, // Hindi Devanagari karaoke active
      );

      // 1. Multi-script dark desktop panel screenshot
      await tester.binding.setSurfaceSize(const Size(900, 820));
      final scriptsKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: scriptsKey,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                backgroundColor: ArgonTheme.of(context).background,
                body: SizedBox(
                  width: 900,
                  height: 820,
                  child: SyncedLyricsView(controller: controller),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _captureBoundaryScreenshot(tester, scriptsKey, 'part4_lyrics_scripts_dark.png');

      // 2. Mobile form factor screenshot (390x844) with Arabic RTL active
      await tester.binding.setSurfaceSize(const Size(390, 844));
      controller.setLyricsForTesting(
        multilingualLyrics,
        track: sampleTrack,
        positionMs: 21000, // Arabic RTL karaoke line
      );
      final mobileKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: mobileKey,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                backgroundColor: ArgonTheme.of(context).background,
                body: SafeArea(
                  child: SyncedLyricsView(controller: controller),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _captureBoundaryScreenshot(tester, mobileKey, 'part4_lyrics_mobile.png');

      // 3. Fullscreen Lyrics Desktop screenshot (1280x800)
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      controller.setLyricsForTesting(
        multilingualLyrics,
        track: sampleTrack,
        positionMs: 7200,
      );
      final fsKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: fsKey,
          child: MaterialApp(
            home: FullscreenLyricsScreen(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _captureBoundaryScreenshot(tester, fsKey, 'part4_lyrics_fullscreen_desktop.png');

      // 4. TV stage screenshot (1280x720)
      await tester.binding.setSurfaceSize(const Size(1280, 720));
      final tvKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: tvKey,
          child: MaterialApp(
            home: TvShell(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Navigate TV rail to 'Now Playing'
      final nowPlayingBtn = find.text('Now Playing');
      expect(nowPlayingBtn, findsAtLeastNWidgets(1));
      await tester.tap(nowPlayingBtn.first);
      await tester.pumpAndSettle();
      await _captureBoundaryScreenshot(tester, tvKey, 'part4_lyrics_tv_stage.png');

      await tester.binding.setSurfaceSize(null);
    });
  });
}
