import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/recommendations/recommendation_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/home_screen.dart';
import 'package:argonmusic/presentation/screens/settings_screen.dart';
import 'package:argonmusic/presentation/widgets/recommendations/prompt_mix_bar.dart';
import 'package:argonmusic/presentation/widgets/recommendations/why_this_song_dialog.dart';
import 'package:argonmusic/presentation/widgets/recommendations/taste_profile_modal.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late PlayerController controller;

  setUp(() {
    HomeScreen.devMockDataEnabled = true;
    db = AppDatabase(NativeDatabase.memory());
    controller = PlayerController(startPolling: false, db: db);
  });

  tearDown(() async {
    HomeScreen.devMockDataEnabled = false;
    controller.sleepTimer.cancel();
    controller.dispose();
  });

  Widget wrapWithMaterial(Widget child) {
    return MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(body: child),
    );
  }

  group('M7 Stage C - Recommendations UI Tests', () {
    testWidgets('PromptMixBar renders input, quick chips, and triggers mix generation', (tester) async {
      RecommendationShelf? generatedShelf;

      await tester.pumpWidget(
        wrapWithMaterial(
          PromptMixBar(
            controller: controller,
            onMixGenerated: (shelf) {
              generatedShelf = shelf;
            },
          ),
        ),
      );

      expect(find.text("AI Natural Language Mix"), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text("Chill Lo-Fi, no vocals"), findsOneWidget);

      // Tap quick chip
      await tester.tap(find.text("Chill Lo-Fi, no vocals"));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(generatedShelf, isNotNull);
      expect(generatedShelf!.title, contains("Lo-Fi"));
    });

    testWidgets('WhyThisSongDialog displays reason bullets and triggers actions', (tester) async {
      const track = Track(
        id: 't_why',
        title: 'Get Lucky',
        artistName: 'Daft Punk',
        albumName: 'Random Access Memories',
        durationMs: 248000,
        sourceProviderId: 'local',
        isLossless: true,
      );

      await tester.pumpWidget(
        wrapWithMaterial(
          Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () {
                showWhyThisSongDialog(
                  context: ctx,
                  track: track,
                  controller: controller,
                  customReason: 'Matches high dwell affinity in Electronic genre.',
                );
              },
              child: const Text("Open Dialog"),
            ),
          ),
        ),
      );

      await tester.tap(find.text("Open Dialog"));
      await tester.pumpAndSettle();

      expect(find.text("Why this song was recommended"), findsOneWidget);
      expect(find.text("Get Lucky"), findsOneWidget);
      expect(find.text("Daft Punk"), findsOneWidget);
      expect(find.text("FLAC"), findsOneWidget);
      expect(find.text("Personalized Signal Match"), findsOneWidget);
      expect(find.text("Matches high dwell affinity in Electronic genre."), findsOneWidget);
      expect(find.text("Start Radio"), findsOneWidget);
      expect(find.text("Not interested"), findsOneWidget);

      // Tap Not Interested
      await tester.tap(find.text("Not interested"));
      await tester.pumpAndSettle();

      expect(find.text("Why this song was recommended"), findsNothing);
      expect(await controller.isTrackDisliked('t_why'), isTrue);
    });

    testWidgets('TasteProfileSheet renders signals and manages genres', (tester) async {
      // Seed initial signals into in-memory db
      await db.logListeningEvent(
        trackId: 't1',
        title: 'Instant Crush',
        artistName: 'Daft Punk',
        albumName: 'RAM',
        sourceProviderId: 'local',
        eventType: 'complete',
      );
      await db.dislikeArtist('Unwanted Band');

      await tester.pumpWidget(
        wrapWithMaterial(
          Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () {
                showTasteProfileModal(context: ctx, controller: controller);
              },
              child: const Text("Open Taste Profile"),
            ),
          ),
        ),
      );

      await tester.tap(find.text("Open Taste Profile"));
      await tester.pumpAndSettle();

      expect(find.text("Your Taste Profile"), findsOneWidget);
      expect(find.text("Top Artists by Historical Signal"), findsOneWidget);
      expect(find.text("Daft Punk"), findsOneWidget);
      expect(find.text("Artist: Unwanted Band"), findsOneWidget);
      expect(find.text("Restore"), findsOneWidget);

      // Tap restore on disliked item
      await tester.tap(find.text("Restore"));
      await tester.pumpAndSettle();

      expect(find.text("Artist: Unwanted Band"), findsNothing);
    });

    testWidgets('HomeScreen integrates PromptMixBar, Taste Profile button and context menu', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 900));

      await tester.pumpWidget(
        wrapWithMaterial(
          HomeScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Top bar Taste Profile button
      expect(find.byTooltip("Your Taste Profile"), findsOneWidget);

      // Mixes card on home feed (PATCH_QUALITY.md Part 7)
      expect(find.text("Mixes"), findsOneWidget);

      // Made for you shelf
      expect(find.text("Made for you"), findsOneWidget);
      expect(find.text("Discovery Mix"), findsOneWidget);

      // Context menu on shelf card
      expect(find.byIcon(Icons.more_vert_rounded), findsWidgets);
      await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
      await tester.pumpAndSettle();

      expect(find.text("Start Smart Radio"), findsOneWidget);
      expect(find.text("Why this song was recommended?"), findsOneWidget);
    });

    testWidgets('SettingsScreen displays AI Recommendations & Discovery section', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 800));

      await tester.pumpWidget(
        wrapWithMaterial(
          SettingsScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Your data'));
      await tester.tap(find.text('Your data'));
      await tester.pumpAndSettle();

      expect(find.text("AI Recommendations & Discovery"), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text("Manage Taste Profile & Dislikes"),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text("Manage Taste Profile & Dislikes"), findsOneWidget);

      await tester.tap(find.text("Manage Taste Profile & Dislikes"));
      await tester.pumpAndSettle();

      expect(find.text("Your Taste Profile"), findsOneWidget);
    });
  });
}
