import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/musical_universe/musical_universe_models.dart';
import 'package:argonmusic/domain/musical_universe/musical_universe_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Musical Universe Engine Tests', () {
    const seedTrack = Track(
      id: 'test_seed_1',
      title: 'Midnight Reverie',
      artistName: 'Solar Waves',
      albumName: 'Dusk Dimensions',
      durationMs: 215000,
      sourceProviderId: 'local',
      coverUrl: 'https://example.com/cover.jpg',
    );

    test('1. Generates complete universe across all 5 connection branches', () async {
      final universe = await MusicalUniverseService.instance.generateUniverse(seedTrack);

      expect(universe.centerTrack.id, equals(seedTrack.id));
      expect(universe.nodes.length, greaterThanOrEqualTo(15));

      final branches = universe.branches;
      expect(branches.containsKey(UniverseBranchType.emotion), isTrue);
      expect(branches.containsKey(UniverseBranchType.atmosphere), isTrue);
      expect(branches.containsKey(UniverseBranchType.sound), isTrue);
      expect(branches.containsKey(UniverseBranchType.era), isTrue);
      expect(branches.containsKey(UniverseBranchType.unexpected), isTrue);

      for (final type in UniverseBranchType.values) {
        expect(branches[type]!.isNotEmpty, isTrue, reason: 'Branch $type should have nodes');
      }
    });

    test('2. Each connected node has valid musicological reasoning and coordinates', () async {
      final universe = await MusicalUniverseService.instance.generateUniverse(seedTrack);

      for (final node in universe.nodes) {
        expect(node.connectionReason.isNotEmpty, isTrue);
        expect(node.similarityScore, inInclusiveRange(0.0, 1.0));
        expect(node.distance, greaterThan(0));
        expect(node.angle, isNotNull);
        expect(node.decade.isNotEmpty, isTrue);
        expect(node.mood.isNotEmpty, isTrue);
        expect(node.genre.isNotEmpty, isTrue);
      }
    });

    test('3. Filtering by mood, decade, and obscure works accurately', () async {
      final universe = await MusicalUniverseService.instance.generateUniverse(seedTrack);

      final obscureNodes = universe.filter(obscureOnly: true);
      for (final n in obscureNodes) {
        expect(n.isObscure, isTrue);
      }

      if (universe.availableMoods.isNotEmpty) {
        final targetMood = universe.availableMoods.first;
        final filteredByMood = universe.filter(mood: targetMood);
        for (final n in filteredByMood) {
          expect(n.mood.toLowerCase(), equals(targetMood.toLowerCase()));
        }
      }

      if (universe.availableDecades.isNotEmpty) {
        final targetDecade = universe.availableDecades.first;
        final filteredByDecade = universe.filter(decade: targetDecade);
        for (final n in filteredByDecade) {
          expect(n.decade.toLowerCase(), equals(targetDecade.toLowerCase()));
        }
      }
    });

    test('4. Universe caching provides fast space travel without recomputing', () async {
      final universe1 = await MusicalUniverseService.instance.generateUniverse(seedTrack);
      final universe2 = await MusicalUniverseService.instance.generateUniverse(seedTrack);

      expect(identical(universe1, universe2), isTrue);
    });

    test('5. Dynamic node cartesian coordinates and drag displacement calculations', () async {
      final universe = await MusicalUniverseService.instance.generateUniverse(seedTrack);
      const origin = Offset(200, 200);

      for (final node in universe.nodes.take(5)) {
        final naturalOffset = node.getOffset(origin);
        expect(naturalOffset.dx, isNot(equals(origin.dx)));
        expect(naturalOffset.dy, isNot(equals(origin.dy)));

        // Simulated drag offset displacement
        const dragDelta = Offset(15.5, -20.0);
        final draggedOffset = naturalOffset + dragDelta;
        expect(draggedOffset.dx, closeTo(naturalOffset.dx + 15.5, 0.001));
        expect(draggedOffset.dy, closeTo(naturalOffset.dy - 20.0, 0.001));
      }
    });
  });
}
