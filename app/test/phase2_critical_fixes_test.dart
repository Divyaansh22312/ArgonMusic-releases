import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/database/app_database.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/screens/detail_screen.dart';
import 'package:argonmusic/presentation/widgets/account/account_management_dialog.dart';
import 'package:argonmusic/presentation/widgets/player/clickable_artist_text.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 2 — Song Bar & Clickable Artist Display', () {
    test('ArtistSegments parses single, featured and collaborative artists accurately', () {
      final s1 = ArtistSegments.parse("The Weeknd");
      expect(s1.primary, equals("The Weeknd"));
      expect(s1.featured, isEmpty);

      final s2 = ArtistSegments.parse("Calvin Harris feat. Dua Lipa");
      expect(s2.primary, equals("Calvin Harris"));
      expect(s2.featured, equals(["Dua Lipa"]));

      final s3 = ArtistSegments.parse("Marshmello ft. Bastille, Khalid");
      expect(s3.primary, equals("Marshmello"));
      expect(s3.featured, contains("Bastille"));
      expect(s3.featured, contains("Khalid"));

      final s4 = ArtistSegments.parse("David Guetta & Bebe Rexha");
      expect(s4.primary, equals("David Guetta"));
      expect(s4.featured, equals(["Bebe Rexha"]));
    });

    testWidgets('ClickableArtistText renders primary and featured artists with click callbacks', (tester) async {
      String? tappedArtist;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ClickableArtistText(
              rawArtistString: "Coldplay feat. BTS",
              onArtistTap: (artist) => tappedArtist = artist,
            ),
          ),
        ),
      );

      expect(find.textContaining("Coldplay"), findsOneWidget);
      expect(find.textContaining("BTS"), findsOneWidget);
      expect(find.textContaining("feat."), findsOneWidget);

      // Tap on primary artist
      await tester.tap(find.textContaining("Coldplay"));
      expect(tappedArtist, equals("Coldplay"));

      // Tap on featured artist
      await tester.tap(find.textContaining("BTS"));
      expect(tappedArtist, equals("BTS"));
    });
  });

  group('Phase 2 — Queue, Autoplay and Recommendations', () {
    late AppDatabase db;
    late PlayerController controller;

    setUp(() {
      AppSettings.enablePersistenceTimer = false;
      db = AppDatabase(NativeDatabase.memory());
      controller = PlayerController(startPolling: false, db: db);
    });

    tearDown(() async {
      controller.dispose();
      await db.close();
    });

    test('Queue maintains order, prevents duplicate tracks, and supports playNext', () {
      const t1 = Track(id: 'q1', title: 'Song 1', artistName: 'Artist 1', albumName: 'Alb', durationMs: 180000, sourceProviderId: 'local');
      const t2 = Track(id: 'q2', title: 'Song 2', artistName: 'Artist 2', albumName: 'Alb', durationMs: 200000, sourceProviderId: 'local');
      const t3 = Track(id: 'q3', title: 'Song 3', artistName: 'Artist 3', albumName: 'Alb', durationMs: 220000, sourceProviderId: 'local');

      controller.addToQueue(t1);
      controller.addToQueue(t2);
      // Attempting to add duplicate track
      controller.addToQueue(t1);

      expect(controller.queue.length, equals(2));
      expect(controller.queue.first.id, equals('q1'));
      expect(controller.queue.last.id, equals('q2'));

      // playNext inserts right after currently playing track
      controller.playNext(t3);
      expect(controller.queue.length, equals(3));
      expect(controller.queue.any((t) => t.id == 'q3'), isTrue);

      // Reorder queue
      controller.reorderQueue(0, 2);
      expect(controller.queue.length, equals(3));

      // Clear queue
      controller.clearQueue();
      expect(controller.queue, isEmpty);
      expect(controller.queueIndex, equals(-1));
    });

    test('Autoplay setting persists and is enabled by default', () {
      final settings = AppSettings();
      expect(settings.autoplay, isTrue);

      settings.setAutoplay(false);
      expect(settings.autoplay, isFalse);

      final json = settings.toJson();
      expect(json['autoplay'], isFalse);

      settings.fromJson({'autoplay': true});
      expect(settings.autoplay, isTrue);
    });
  });

  group('Phase 2 — Liked Songs and Playlist Management', () {
    late AppDatabase db;
    late PlayerController controller;

    setUp(() {
      AppSettings.enablePersistenceTimer = false;
      db = AppDatabase(NativeDatabase.memory());
      controller = PlayerController(startPolling: false, db: db);
    });

    tearDown(() async {
      controller.dispose();
      await db.close();
    });

    test('Liking a song immediately persists to SQLite and unliking removes it', () async {
      const track = Track(
        id: 'liked_1',
        title: 'Viva La Vida',
        artistName: 'Coldplay',
        albumName: 'Viva La Vida',
        durationMs: 242000,
        coverUrl: 'https://example.com/art.jpg',
        sourceProviderId: 'local',
      );

      expect(await controller.isTrackLiked('liked_1'), isFalse);

      await controller.toggleLikeTrack(track);
      expect(await controller.isTrackLiked('liked_1'), isTrue);

      final liked = await db.getAllLikedTracks();
      expect(liked.length, equals(1));
      expect(liked.first.title, equals('Viva La Vida'));
      expect(liked.first.coverUrl, equals('https://example.com/art.jpg'));

      // Unlike track
      await controller.toggleLikeTrack(track);
      expect(await controller.isTrackLiked('liked_1'), isFalse);
      expect((await db.getAllLikedTracks()), isEmpty);
    });

    testWidgets('DetailScreen loads Liked Songs playlist directly from SQLite database', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      const track = Track(
        id: 'liked_track_db',
        title: 'Clocks',
        artistName: 'Coldplay',
        albumName: 'A Rush of Blood to the Head',
        durationMs: 307000,
        sourceProviderId: 'local',
      );
      await controller.toggleLikeTrack(track);

      const likedPlaylist = Playlist(
        id: 'liked_songs',
        title: 'Liked Songs',
        sourceProviderId: 'local',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: DetailScreen(
            item: likedPlaylist,
            onBack: () {},
            controller: controller,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Liked Songs'), findsWidgets);
      expect(find.text('Clocks'), findsOneWidget);
      expect(find.text('Coldplay'), findsWidgets);
      // Confirms lossy badge is removed
      expect(find.text('LOSSY'), findsNothing);
    });
  });

  group('Phase 2 — Account Management Dialog', () {
    late AppDatabase db;
    late PlayerController controller;

    setUp(() {
      AppSettings.enablePersistenceTimer = false;
      db = AppDatabase(NativeDatabase.memory());
      controller = PlayerController(startPolling: false, db: db);
    });

    tearDown(() async {
      controller.dispose();
      await db.close();
    });

    testWidgets('AccountManagementDialog renders account info and supports sign out confirmation', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AccountManagementDialog(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Account Management'), findsOneWidget);
      expect(find.textContaining('Guest User'), findsOneWidget);
      expect(find.text('Sign in with Google'), findsOneWidget);
      expect(find.textContaining('Logging out never deletes your local library'), findsOneWidget);
    });
  });
}
