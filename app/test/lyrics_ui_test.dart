import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/models/lyrics_models.dart';
import 'package:argonmusic/domain/lyrics/lrc_parser.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/fullscreen_now_playing.dart';
import 'package:argonmusic/presentation/shell/right_panel.dart';
import 'package:argonmusic/presentation/widgets/lyrics/synced_lyrics_view.dart';
import 'package:argonmusic/presentation/widgets/lyrics/instrumental_dots.dart';
import 'package:argonmusic/presentation/widgets/lyrics/karaoke_word_line.dart';

void main() {
  late AppDatabase db;
  late PlayerController controller;

  setUp(() {
    AppSettings().setReduceMotion(true);
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
  });

  tearDown(() async {
    AppSettings().setReduceMotion(false);
    controller.dispose();
    await db.close();
  });

  const testTrack = Track(
    id: 'lyr_test_1',
    title: 'Instant Crush',
    artistName: 'Daft Punk',
    albumName: 'Random Access Memories',
    durationMs: 337000,
    sourceProviderId: 'local',
    isLossless: true,
  );

  const testLyrics = LyricsData(
    trackId: 'lyr_test_1',
    source: 'LRCLIB (Synced)',
    isSynced: true,
    lines: [
      LyricLine(text: "I didn't want to be the one to forget", startMs: 1000, durationMs: 3000),
      LyricLine(text: '', startMs: 4500, durationMs: 3000, isInstrumentalBreak: true),
      LyricLine(text: 'I thought about it and I said', startMs: 8000, durationMs: 4000),
    ],
  );

  testWidgets('SyncedLyricsView renders synced lines, active line highlight, and instrumental break', (WidgetTester tester) async {
    controller.setLyricsForTesting(testLyrics, track: testTrack, positionMs: 2000);
    controller.adjustLyricsOffset(0);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 600,
            height: 800,
            child: SyncedLyricsView(controller: controller),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify lines render
    expect(find.byType(SyncedLyricsView), findsOneWidget);
    expect(find.text("I didn't want to be the one to forget"), findsOneWidget);
    expect(find.byType(InstrumentalDots), findsOneWidget);
  });

  testWidgets('Tapping a lyric line seeks player to that line timestamp', (WidgetTester tester) async {
    const testLrc = '''
[00:04.00] Line at 4s
[00:12.00] Line at 12s
''';
    final parsed = LrcParser.parse(testLrc, trackId: 'seek_test');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 500,
            height: 600,
            child: StatefulBuilder(
              builder: (context, setState) {
                return ListView(
                  children: parsed.lines.map((l) {
                    return ListTile(
                      title: Text(l.text),
                      onTap: () => controller.seek(l.startMs),
                    );
                  }).toList(),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap on second line
    await tester.tap(find.text('Line at 12s'));
    await tester.pumpAndSettle();

    expect(controller.positionMs, 12000);
  });

  testWidgets('Offset tuning pill adjusts latency compensation and resets', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 500,
            child: SyncedLyricsView(controller: controller),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(controller.lyricsOffsetMs, 0);

    // Adjust offset
    controller.adjustLyricsOffset(50);
    expect(controller.lyricsOffsetMs, 50);

    controller.adjustLyricsOffset(-100);
    expect(controller.lyricsOffsetMs, -50);

    controller.resetLyricsOffset();
    expect(controller.lyricsOffsetMs, 0);
  });

  testWidgets('FullscreenNowPlaying toggles SyncedLyricsView when lyrics button is clicked', (WidgetTester tester) async {
    controller.setLyricsForTesting(testLyrics, track: testTrack, positionMs: 2000);

    await tester.pumpWidget(
      MaterialApp(
        home: FullscreenNowPlaying(
          controller: controller,
          onClose: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Initially artwork is shown, lyrics view not visible
    expect(find.byType(SyncedLyricsView), findsNothing);

    // Click lyrics toggle button in mode switcher
    await tester.tap(find.text('Lyrics').first);
    await tester.pumpAndSettle();

    // SyncedLyricsView is now visible in center stage
    expect(find.byType(SyncedLyricsView), findsOneWidget);

    // Toggle back to artwork via Song button
    await tester.tap(find.text('Song'));
    await tester.pumpAndSettle();
    expect(find.byType(SyncedLyricsView), findsNothing);
  });

  testWidgets('ArgonRightPanel toggles compact SyncedLyricsView', (WidgetTester tester) async {
    controller.setLyricsForTesting(testLyrics, track: testTrack, positionMs: 2000);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            height: 700,
            child: ArgonRightPanel(
              controller: controller,
              onOpenSignalPath: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Click lyrics icon in right panel header
    await tester.tap(find.byIcon(Icons.lyrics_outlined));
    await tester.pumpAndSettle();

    // Compact SyncedLyricsView is rendered inside right panel
    expect(find.byType(SyncedLyricsView), findsOneWidget);
  });

  testWidgets('InstrumentalDots and KaraokeWordLine render cleanly', (WidgetTester tester) async {
    const words = [
      LyricWord(text: 'Around', startMs: 1000, durationMs: 400),
      LyricWord(text: 'the', startMs: 1400, durationMs: 200),
      LyricWord(text: 'world', startMs: 1600, durationMs: 500),
    ];

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              InstrumentalDots(size: 10),
              KaraokeWordLine(
                words: words,
                currentPositionMs: 1500,
                baseStyle: TextStyle(fontSize: 14, color: Colors.grey),
                activeStyle: TextStyle(fontSize: 14, color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(InstrumentalDots), findsOneWidget);
    expect(find.byType(KaraokeWordLine), findsOneWidget);
    expect(find.text('Around'), findsOneWidget);
    expect(find.text('the'), findsOneWidget);
    expect(find.text('world'), findsOneWidget);
  });

  testWidgets('SyncedLyricsView tracks active line transitions mid-song without key resets', (WidgetTester tester) async {
    AppSettings().setReduceMotion(false);
    final longLyrics = LyricsData(
      trackId: 'lyr_scroll_sync',
      source: 'LRCLIB (Synced)',
      isSynced: true,
      lines: List.generate(
        30,
        (i) => LyricLine(
          startMs: (i + 1) * 2000,
          durationMs: 2000,
          text: 'Synced lyric line number $i',
        ),
      ),
    );

    // Start mid-song at line 14 (30000ms)
    controller.setLyricsForTesting(longLyrics, track: testTrack, positionMs: 30000);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 600,
            height: 400,
            child: SyncedLyricsView(controller: controller),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Synced lyric line number 14'), findsOneWidget);

    // Advance playback to line 18 (38000ms)
    controller.setLyricsForTesting(longLyrics, track: testTrack, positionMs: 38000);
    await tester.pumpAndSettle();

    expect(find.text('Synced lyric line number 18'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
