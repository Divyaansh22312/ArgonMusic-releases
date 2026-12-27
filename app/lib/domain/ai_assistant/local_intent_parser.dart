import 'ai_assistant_models.dart';

/// Output from local intent parsing containing reply text and proposed action
class IntentParseResult {
  final String replyText;
  final AssistantAction? action;
  final double confidence;

  const IntentParseResult({
    required this.replyText,
    this.action,
    this.confidence = 1.0,
  });
}

/// Offline, privacy-first natural language intent parser
/// Handles common music commands deterministically without network calls
class LocalIntentParser {
  const LocalIntentParser();

  IntentParseResult parse(String rawInput, {String? currentTrackTitle, String? currentTrackArtist}) {
    final text = rawInput.trim();
    if (text.isEmpty) {
      return const IntentParseResult(
        replyText: "How can I help you with your music today? Try asking to 'play something calm for studying' or 'queue 5 songs like this'.",
      );
    }

    final lower = text.toLowerCase();

    // 1. Sleep Timer Intents
    // e.g. "turn on the sleep timer for 30 minutes", "set sleep timer to 45 mins", "sleep in 15m"
    final sleepMatch = RegExp(r'(?:sleep(?:\s*timer)?(?:\s*in)?|turn on (?:the )?sleep timer|stop playing in|set sleep timer (?:for|to))\s*(\d+)\s*(?:m|min|mins|minutes|h|hr|hours)?', caseSensitive: false).firstMatch(lower);
    if (sleepMatch != null || lower.contains('sleep timer') || lower.contains('turn off after') || lower.contains('sleep in')) {
      int minutes = 30;
      if (sleepMatch != null && sleepMatch.group(1) != null) {
        minutes = int.tryParse(sleepMatch.group(1)!) ?? 30;
        // Check if hours was specified
        if (lower.contains('hour') || lower.contains('hr')) {
          minutes = minutes * 60;
        }
      } else {
        // Look for digit
        final digitMatch = RegExp(r'(\d+)\s*(?:min|m|minute)?').firstMatch(lower);
        if (digitMatch != null) {
          minutes = int.tryParse(digitMatch.group(1)!) ?? 30;
        }
      }

      return IntentParseResult(
        replyText: "I'll configure the sleep timer to gracefully fade out and stop playback in $minutes minutes.",
        action: AssistantAction(
          type: AssistantActionType.sleepTimer,
          label: "Start Sleep Timer ($minutes min)",
          description: "Sleep timer will stop playback after $minutes minutes.",
          parameters: {'durationMinutes': minutes},
          isDestructive: false,
          requiresConfirmation: false,
        ),
        confidence: 0.95,
      );
    }

    // 2. Explanation Intents
    // e.g. "why did you recommend this?", "why is this song playing?", "why this track?"
    if (lower.contains('why did you recommend') ||
        lower.contains('why is this playing') ||
        lower.contains('why this song') ||
        lower.contains('why this track') ||
        lower.contains('how did you pick this')) {
      final trackDesc = currentTrackTitle != null
          ? "\"$currentTrackTitle\"${currentTrackArtist != null ? " by $currentTrackArtist" : ""}"
          : "the current track";
      return IntentParseResult(
        replyText: "Here is the sonic breakdown and recommendation context for $trackDesc.",
        action: AssistantAction(
          type: AssistantActionType.explain,
          label: "Explain Recommendation",
          description: "View algorithmic and sonic insights for $trackDesc.",
          parameters: {
            'trackTitle': currentTrackTitle ?? '',
            'trackArtist': currentTrackArtist ?? '',
          },
          isDestructive: false,
          requiresConfirmation: false,
        ),
        confidence: 0.98,
      );
    }

    // 3. Skip Previous Songs Preference Intents
    // e.g. "skip songs I skipped before", "never play songs I skipped", "don't play tracks I skipped"
    if (lower.contains('skip songs i skipped') ||
        lower.contains('skip tracks i skipped') ||
        lower.contains('never play songs i skipped') ||
        lower.contains('avoid songs i skipped') ||
        lower.contains('filter out skipped songs')) {
      return const IntentParseResult(
        replyText: "Understood. I will remember this preference locally and automatically skip any tracks in your queue that you previously skipped.",
        action: AssistantAction(
          type: AssistantActionType.preference,
          label: "Auto-skip Previously Skipped Tracks",
          description: "Tracks in your listening history marked as skipped will be bypassed.",
          parameters: {
            'key': 'skip_previously_skipped',
            'value': true,
            'label': 'Auto-skip previously skipped tracks',
          },
          isDestructive: false,
          requiresConfirmation: false,
        ),
        confidence: 0.99,
      );
    }

    // 4. Dislike / Blacklist Artist Preference
    // e.g. "never play Drake", "don't play country", "block artist [X]"
    final neverPlayArtistMatch = RegExp(r"(?:never play|don't play|stop playing|block artist|blacklist)\s+([a-zA-Z0-9\s]+)", caseSensitive: false).firstMatch(text);
    if (neverPlayArtistMatch != null && !lower.contains('skipped')) {
      final target = neverPlayArtistMatch.group(1)!.trim();
      if (target.isNotEmpty && target.length > 1) {
        return IntentParseResult(
          replyText: "I'll remember to exclude \"$target\" from future mixes and recommendations.",
          action: AssistantAction(
            type: AssistantActionType.preference,
            label: "Avoid \"$target\"",
            description: "Excludes \"$target\" from your recommendation pool.",
            parameters: {
              'key': 'disliked_artist_${target.toLowerCase().replaceAll(' ', '_')}',
              'value': target,
              'label': 'Avoid artist: $target',
            },
            isDestructive: false,
            requiresConfirmation: false,
          ),
          confidence: 0.90,
        );
      }
    }

    // 5. Queue N Songs Like This Intents
    // e.g. "queue 5 songs like this", "queue 10 similar tracks", "queue more like this", "add 5 songs like current"
    final queueCountMatch = RegExp(r'(?:queue|add)\s+(\d+)\s+(?:songs?|tracks?)\s+(?:like|similar)', caseSensitive: false).firstMatch(lower);
    if (queueCountMatch != null || (lower.contains('queue') && (lower.contains('like this') || lower.contains('similar')))) {
      int count = 5;
      if (queueCountMatch != null && queueCountMatch.group(1) != null) {
        count = int.tryParse(queueCountMatch.group(1)!) ?? 5;
      }
      count = count.clamp(1, 25);

      final trackDesc = currentTrackTitle != null
          ? "\"$currentTrackTitle\""
          : "the current song";

      return IntentParseResult(
        replyText: "I will find and queue $count songs with harmonic, tempo, and energy profiles matching $trackDesc.",
        action: AssistantAction(
          type: AssistantActionType.queue,
          label: "Queue $count Similar Songs",
          description: "Appends $count sonically matching tracks to the active queue.",
          parameters: {
            'count': count,
            'matchSeed': 'current',
          },
          isDestructive: false,
          requiresConfirmation: false,
        ),
        confidence: 0.95,
      );
    }

    // 6. Playlist Generation Intents
    // e.g. "make a gym playlist", "create a workout playlist", "make a chill playlist", "create playlist study beats"
    final makePlaylistMatch = RegExp(r'(?:make|create|generate)(?:\s+(?:me\s+)?a)?\s+([a-zA-Z0-9\s]+?)\s+playlist', caseSensitive: false).firstMatch(text);
    if (makePlaylistMatch != null || lower.startsWith('create playlist') || lower.startsWith('make playlist')) {
      String playlistName = 'Custom Mix';
      String query = 'chill vibes';
      if (makePlaylistMatch != null && makePlaylistMatch.group(1) != null) {
        final theme = makePlaylistMatch.group(1)!.trim();
        playlistName = '${theme[0].toUpperCase()}${theme.substring(1)} Playlist';
        query = theme;
      } else {
        query = text.replaceAll(RegExp(r'^(?:create|make)\s+playlist\s*', caseSensitive: false), '').trim();
        if (query.isNotEmpty) {
          playlistName = '${query[0].toUpperCase()}${query.substring(1)} Mix';
        }
      }

      return IntentParseResult(
        replyText: "I'll assemble a fresh \"$playlistName\" playlist containing 15 curated tracks matched to \"$query\".",
        action: AssistantAction(
          type: AssistantActionType.playlist,
          label: "Create \"$playlistName\"",
          description: "Creates a new local playlist titled \"$playlistName\" with 15 tracks.",
          parameters: {
            'name': playlistName,
            'query': query,
            'count': 15,
          },
          isDestructive: false,
          requiresConfirmation: false,
        ),
        confidence: 0.92,
      );
    }

    // 7. Clear Queue / Replace Destructive Intents Check
    // e.g. "clear the queue and play jazz", "replace queue with ...", "delete queue"
    if (RegExp(r'(?:clear|replace|wipe)(?:\s+the)?\s+queue', caseSensitive: false).hasMatch(lower)) {
      final afterClear = lower.replaceAll(RegExp(r'(?:clear|replace|wipe)(?:\s+the)?\s+queue(?:\s+and\s+)?'), '').trim();
      final query = afterClear.isNotEmpty ? afterClear : 'relaxing music';

      return IntentParseResult(
        replyText: "Warning: This will discard your current playback queue and start a new session with \"$query\".",
        action: AssistantAction(
          type: AssistantActionType.mix,
          label: "Clear Queue & Play \"$query\"",
          description: "Discards all active queue tracks and initiates a new mix.",
          parameters: {
            'query': query,
            'clearQueue': true,
          },
          isDestructive: true,
          requiresConfirmation: true,
        ),
        confidence: 0.90,
      );
    }

    // 8. Mood / Study / Vibe Mix Intent
    // e.g. "play something calm for studying", "put on high energy workout music", "play jazz for focus"
    if (lower.startsWith('play something') ||
        lower.startsWith('play some') ||
        lower.startsWith('put on') ||
        lower.contains('for studying') ||
        lower.contains('for reading') ||
        lower.contains('for workout') ||
        lower.contains('calm music') ||
        lower.contains('study music')) {
      var query = text;
      for (final prefix in ['play something ', 'play some ', 'put on ', 'play ']) {
        if (lower.startsWith(prefix)) {
          query = text.substring(prefix.length).trim();
          break;
        }
      }

      return IntentParseResult(
        replyText: "Crafting a personalized mix based on \"$query\" tailored for you.",
        action: AssistantAction(
          type: AssistantActionType.mix,
          label: "Play Mix: \"$query\"",
          description: "Generates an intelligent shelf of tracks for \"$query\".",
          parameters: {
            'query': query,
            'clearQueue': false,
          },
          isDestructive: false,
          requiresConfirmation: false,
        ),
        confidence: 0.94,
      );
    }

    // 9. Playback Transport Commands
    if (lower == 'pause' || lower == 'stop' || lower == 'hold on') {
      return const IntentParseResult(
        replyText: "Pausing playback.",
        action: AssistantAction(
          type: AssistantActionType.playbackControl,
          label: "Pause Playback",
          description: "Pauses active audio playback.",
          parameters: {'command': 'pause'},
        ),
        confidence: 0.99,
      );
    }
    if (lower == 'resume' || lower == 'continue' || lower == 'unpause') {
      return const IntentParseResult(
        replyText: "Resuming playback.",
        action: AssistantAction(
          type: AssistantActionType.playbackControl,
          label: "Resume Playback",
          description: "Resumes audio playback.",
          parameters: {'command': 'resume'},
        ),
        confidence: 0.99,
      );
    }
    if (lower == 'next' || lower == 'skip' || lower == 'next song' || lower == 'skip song') {
      return const IntentParseResult(
        replyText: "Skipping to the next track in queue.",
        action: AssistantAction(
          type: AssistantActionType.playbackControl,
          label: "Skip to Next Track",
          description: "Advances queue to next song.",
          parameters: {'command': 'next'},
        ),
        confidence: 0.99,
      );
    }
    if (lower == 'shuffle' || lower == 'shuffle queue' || lower == 'shuffle songs') {
      return const IntentParseResult(
        replyText: "Shuffling the queue.",
        action: AssistantAction(
          type: AssistantActionType.playbackControl,
          label: "Shuffle Queue",
          description: "Randomizes remaining queue order.",
          parameters: {'command': 'shuffle'},
        ),
        confidence: 0.99,
      );
    }

    // 10. Specific Song / Artist Play Intent
    // e.g. "play Bohemian Rhapsody", "play Hotel California by Eagles"
    if (lower.startsWith('play ')) {
      final songQuery = text.substring(5).trim();
      return IntentParseResult(
        replyText: "Searching for \"$songQuery\" and queuing it up.",
        action: AssistantAction(
          type: AssistantActionType.play,
          label: "Play \"$songQuery\"",
          description: "Searches unified library and plays \"$songQuery\".",
          parameters: {'query': songQuery},
          isDestructive: false,
          requiresConfirmation: false,
        ),
        confidence: 0.90,
      );
    }

    // 11. Fallback for unclassified queries
    return IntentParseResult(
      replyText: "I found this musical vibe: \"$text\". Would you like me to generate a personalized mix or search for this query?",
      action: AssistantAction(
        type: AssistantActionType.mix,
        label: "Search & Mix \"$text\"",
        description: "Creates an intelligent playlist matching \"$text\".",
        parameters: {'query': text},
        isDestructive: false,
        requiresConfirmation: false,
      ),
      confidence: 0.70,
    );
  }
}
