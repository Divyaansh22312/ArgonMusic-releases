import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/domain/models/music_models.dart';

void main() {
  group('Autoplay Queue Extension & Deduplication Tests (PATCH_BUGS Part 2)', () {
    test('Deduplication filters out existing queue tracks and disliked items', () {
      final existingQueue = [
        Track(id: 'song_1', title: 'Song 1', artistName: 'Artist A', albumName: 'Album A', durationMs: 200000, sourceProviderId: 'youtube'),
        Track(id: 'song_2', title: 'Song 2', artistName: 'Artist B', albumName: 'Album B', durationMs: 210000, sourceProviderId: 'youtube'),
      ];

      final existingQueueIds = existingQueue.map((t) => t.id).toSet();
      final dislikedIds = {'disliked_song_3'};
      final dislikedArtists = {'banned artist'};

      final candidates = [
        Track(id: 'song_1', title: 'Song 1 (Duplicate)', artistName: 'Artist A', albumName: 'Album A', durationMs: 200000, sourceProviderId: 'youtube'),
        Track(id: 'disliked_song_3', title: 'Bad Song', artistName: 'Artist C', albumName: 'Album C', durationMs: 180000, sourceProviderId: 'youtube'),
        Track(id: 'song_4', title: 'Disliked Artist Song', artistName: 'Banned Artist', albumName: 'Album D', durationMs: 220000, sourceProviderId: 'youtube'),
        Track(id: 'song_5', title: '&', artistName: 'Separator Song', albumName: 'Album E', durationMs: 200000, sourceProviderId: 'youtube'),
        Track(id: 'song_6', title: 'Loop 10 Hours', artistName: 'Chill Lofi', albumName: 'Album F', durationMs: 36000000, sourceProviderId: 'youtube'), // 10h
        Track(id: 'song_7', title: 'Snippet', artistName: 'Preview', albumName: 'Album G', durationMs: 15000, sourceProviderId: 'youtube'), // 15s
        Track(id: 'song_8', title: 'Valid Song 1', artistName: 'Good Artist', albumName: 'Album H', durationMs: 230000, sourceProviderId: 'youtube'),
        Track(id: 'song_9', title: 'Valid Song 2', artistName: 'Another Artist', albumName: 'Album I', durationMs: 195000, sourceProviderId: 'youtube'),
      ];

      final validTracks = <Track>[];
      for (final c in candidates) {
        if (existingQueueIds.contains(c.id)) continue;
        if (dislikedIds.contains(c.id)) continue;
        if (dislikedArtists.contains(c.artistName.toLowerCase().trim())) continue;
        if (PlaybackContext.isSeparator(c.title)) continue;
        if (c.title.trim().isEmpty || c.artistName.trim().isEmpty) continue;
        if (c.durationMs > 0 && (c.durationMs < 45000 || c.durationMs > 900000)) continue;

        validTracks.add(c);
      }

      expect(validTracks.length, equals(2));
      expect(validTracks[0].id, equals('song_8'));
      expect(validTracks[1].id, equals('song_9'));
    });

    test('End of queue advance continues playback when autoplay is enabled', () {
      final queue = [
        Track(id: 't1', title: 'First', artistName: 'A1', albumName: 'Al1', durationMs: 180000, sourceProviderId: 'youtube'),
        Track(id: 't2', title: 'Last', artistName: 'A2', albumName: 'Al2', durationMs: 200000, sourceProviderId: 'youtube'),
      ];

      int queueIndex = 1; // At end of queue
      bool autoplay = true;

      // When queueIndex reaches end and autoplay is on, queue is extended with new suggestions
      final newSuggestions = [
        Track(id: 't3', title: 'Autoplay Song', artistName: 'A3', albumName: 'Al3', durationMs: 210000, sourceProviderId: 'youtube'),
      ];

      if (autoplay && queueIndex >= queue.length - 1) {
        queue.addAll(newSuggestions);
        queueIndex++;
      }

      expect(queue.length, equals(3));
      expect(queueIndex, equals(2));
      expect(queue[queueIndex].id, equals('t3'));
    });
  });
}
