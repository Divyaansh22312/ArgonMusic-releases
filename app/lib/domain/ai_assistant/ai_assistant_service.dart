import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:drift/drift.dart' as drift;
import 'package:path_provider/path_provider.dart';

import '../../core/database/app_database.dart';
import '../../core/services/gemini_service.dart';
import '../../core/settings/app_settings.dart';
import '../../domain/models/music_models.dart';
import '../../domain/recommendations/prompt_mix_generator.dart';
import '../../presentation/controllers/player_controller.dart';
import 'ai_assistant_models.dart';
import 'local_intent_parser.dart';

/// Service coordinating the Local-First AI Assistant
class AiAssistantService extends ChangeNotifier {
  static final AiAssistantService _instance = AiAssistantService._internal();
  factory AiAssistantService() => _instance;
  static AiAssistantService get instance => _instance;

  AiAssistantService._internal() {
    _loadPreferences();
  }

  final LocalIntentParser _parser = const LocalIntentParser();
  final List<AssistantMessage> _messages = [];
  final List<UserAiPreference> _preferences = [];

  bool _isProcessing = false;
  String? _lastError;

  List<AssistantMessage> get messages => List.unmodifiable(_messages);
  List<UserAiPreference> get preferences => List.unmodifiable(_preferences);
  bool get isProcessing => _isProcessing;
  String? get lastError => _lastError;

  /// Whether the user has configured "skip songs I skipped before"
  bool get autoSkipPreviouslySkipped {
    final pref = _preferences.firstWhere(
      (p) => p.key == 'skip_previously_skipped',
      orElse: () => UserAiPreference(
        id: '',
        key: '',
        label: '',
        value: false,
        createdAt: DateTime.now(),
      ),
    );
    return pref.value == true;
  }

  /// Sends a message into the assistant chat
  Future<AssistantMessage> sendMessage(
    String userText, {
    Track? currentTrack,
  }) async {
    final trimmed = userText.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Message text cannot be empty.');
    }

    // 1. Add user message
    final userMessage = AssistantMessage(
      id: 'msg_${DateTime.now().millisecondsSinceEpoch}_user',
      role: 'user',
      content: trimmed,
      timestamp: DateTime.now(),
      sourceEngine: 'user',
    );
    _messages.add(userMessage);
    _isProcessing = true;
    _lastError = null;
    notifyListeners();

    try {
      // 2. Check if user configured Gemini API and explicitly enabled cloud LLM
      final geminiService = GeminiService.instance;
      final useCloudLlm = geminiService.isConfigured && AppSettings().geminiAiDjEnabled;

      IntentParseResult parseResult;
      String engineLabel = 'local_rule_engine';

      if (useCloudLlm) {
        try {
          // Attempt local intent first for deterministic actions (e.g. sleep timer, skip pref)
          parseResult = _parser.parse(
            trimmed,
            currentTrackTitle: currentTrack?.title,
            currentTrackArtist: currentTrack?.artistName,
          );
          // If local intent confidence is very high (>=0.95), use it immediately for instant responsiveness
          if (parseResult.confidence < 0.95) {
            // Otherwise enhance with Gemini response
            final cloudResult = await _queryGemini(trimmed, currentTrack);
            if (cloudResult != null) {
              parseResult = cloudResult;
              engineLabel = geminiService.model;
            }
          }
        } catch (_) {
          // Graceful fallback to local intent
          parseResult = _parser.parse(
            trimmed,
            currentTrackTitle: currentTrack?.title,
            currentTrackArtist: currentTrack?.artistName,
          );
          engineLabel = 'local_rule_engine (offline fallback)';
        }
      } else {
        // Offline local intent parser
        parseResult = _parser.parse(
          trimmed,
          currentTrackTitle: currentTrack?.title,
          currentTrackArtist: currentTrack?.artistName,
        );
      }

      // 3. Propose action or return reply
      final assistantMessage = AssistantMessage(
        id: 'msg_${DateTime.now().millisecondsSinceEpoch}_assistant',
        role: 'assistant',
        content: parseResult.replyText,
        proposedAction: parseResult.action,
        timestamp: DateTime.now(),
        sourceEngine: engineLabel,
      );

      _messages.add(assistantMessage);
      _isProcessing = false;
      notifyListeners();
      return assistantMessage;
    } catch (e) {
      _isProcessing = false;
      _lastError = e.toString();
      final errorMsg = AssistantMessage(
        id: 'msg_${DateTime.now().millisecondsSinceEpoch}_err',
        role: 'assistant',
        content: "I encountered an error processing your request: $e",
        timestamp: DateTime.now(),
        sourceEngine: 'error_handler',
      );
      _messages.add(errorMsg);
      notifyListeners();
      return errorMsg;
    }
  }

  /// Executes an action proposed by the assistant
  Future<bool> executeAction(
    AssistantAction action, {
    required PlayerController controller,
    bool confirmed = false,
  }) async {
    // If destructive action is not yet confirmed by user, block execution
    if (action.isDestructive && !confirmed) {
      return false;
    }

    try {
      switch (action.type) {
        case AssistantActionType.sleepTimer:
          final minutes = (action.parameters['durationMinutes'] as num?)?.toInt() ?? 30;
          controller.sleepTimer.startDurationTimer(minutes);
          break;

        case AssistantActionType.preference:
          final key = action.parameters['key'] as String? ?? 'custom_pref';
          final value = action.parameters['value'];
          final label = action.parameters['label'] as String? ?? key;
          await savePreference(key: key, label: label, value: value);
          break;

        case AssistantActionType.playbackControl:
          final cmd = action.parameters['command'] as String? ?? 'pause';
          if (cmd == 'pause') controller.pause();
          if (cmd == 'resume') controller.resume();
          if (cmd == 'next') await controller.next();
          if (cmd == 'shuffle') controller.toggleShuffle();
          break;

        case AssistantActionType.queue:
          final count = (action.parameters['count'] as num?)?.toInt() ?? 5;
          final current = controller.currentTrack;
          if (current != null) {
            // Find similar tracks from candidate pool
            final taste = await controller.getTasteProfile();
            final candidates = await controller.candidatePool.retrieveAndFilter(
              tasteProfile: taste,
              seedTrack: current,
              maxCandidates: count * 3,
            );
            final ranked = controller.ranker.rankCandidates(
              candidates: candidates,
              tasteProfile: taste,
              preferLossless: false,
            );
            final tracks = ranked.take(count).map((c) => c.track).toList();
            for (final t in tracks) {
              controller.addToQueue(t);
            }
          }
          break;

        case AssistantActionType.mix:
          final query = action.parameters['query'] as String? ?? 'chill';
          final clearQueue = action.parameters['clearQueue'] as bool? ?? false;
          final generator = PromptMixGenerator(
            repository: controller.repository,
          );
          final shelf = await generator.generateMixForPrompt(
            prompt: query,
            tasteProfile: await controller.getTasteProfile(),
            limit: 15,
          );
          if (shelf.tracks.isNotEmpty) {
            if (clearQueue) {
              await controller.playQueue(shelf.tracks, startIndex: 0);
            } else {
              for (final t in shelf.tracks) {
                controller.addToQueue(t);
              }
            }
          }
          break;

        case AssistantActionType.playlist:
          final name = action.parameters['name'] as String? ?? 'New Mix';
          final query = action.parameters['query'] as String? ?? name;
          final generator = PromptMixGenerator(
            repository: controller.repository,
          );
          final shelf = await generator.generateMixForPrompt(
            prompt: query,
            tasteProfile: await controller.getTasteProfile(),
            limit: 15,
          );
          // Persist as a local playlist
          final playlistId = 'pl_ai_${DateTime.now().millisecondsSinceEpoch}';
          await controller.db.createPlaylist(
            id: playlistId,
            name: name,
            description: 'Curated by AI Assistant: "$query"',
          );
          // Add tracks if returned
          for (final t in shelf.tracks) {
            await controller.db.addTrackToPlaylist(
              LocalPlaylistTracksCompanion(
                id: drift.Value('${playlistId}_${t.id}'),
                playlistId: drift.Value(playlistId),
                trackId: drift.Value(t.id),
                trackTitle: drift.Value(t.title),
                artistName: drift.Value(t.artistName),
                albumName: drift.Value(t.albumName),
                durationMs: drift.Value(t.durationMs),
                coverUrl: drift.Value(t.coverUrl),
                sourceProviderId: drift.Value(t.sourceProviderId),
                isLossless: drift.Value(t.isLossless),
              ),
            );
          }
          break;

        case AssistantActionType.play:
          final query = action.parameters['query'] as String? ?? '';
          if (query.isNotEmpty) {
            final searchResults = await controller.repository.unifiedSearch(query);
            if (searchResults.tracks.isNotEmpty) {
              await controller.playTrackItem(searchResults.tracks.first);
            }
          }
          break;

        case AssistantActionType.explain:
        case AssistantActionType.search:
        case AssistantActionType.unknown:
          break;
      }

      // Mark action as executed in message list
      for (int i = 0; i < _messages.length; i++) {
        if (_messages[i].proposedAction == action) {
          _messages[i] = _messages[i].copyWith(actionExecuted: true);
          break;
        }
      }
      notifyListeners();
      return true;
    } catch (e) {
      _lastError = 'Action failed: $e';
      notifyListeners();
      return false;
    }
  }

  /// Saves a persistent user AI preference
  Future<void> savePreference({
    required String key,
    required String label,
    required dynamic value,
  }) async {
    _preferences.removeWhere((p) => p.key == key);
    final pref = UserAiPreference(
      id: 'pref_${DateTime.now().millisecondsSinceEpoch}',
      key: key,
      label: label,
      value: value,
      createdAt: DateTime.now(),
    );
    _preferences.add(pref);
    await _persistPreferences();
    notifyListeners();
  }

  /// Deletes a remembered user preference
  Future<void> deletePreference(String key) async {
    _preferences.removeWhere((p) => p.key == key);
    await _persistPreferences();
    notifyListeners();
  }

  /// Clears chat history
  void clearMessages() {
    _messages.clear();
    notifyListeners();
  }

  // --- Internal Persistence ---

  Future<File?> _resolvePrefsFile() async {
    try {
      final dir = await getApplicationSupportDirectory();
      return File('${dir.path}/argon_ai_preferences.json');
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadPreferences() async {
    try {
      final file = await _resolvePrefsFile();
      if (file != null && await file.exists()) {
        final content = await file.readAsString();
        final List<dynamic> list = jsonDecode(content);
        _preferences.clear();
        for (final item in list) {
          _preferences.add(UserAiPreference.fromJson(item as Map<String, dynamic>));
        }
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> _persistPreferences() async {
    try {
      final file = await _resolvePrefsFile();
      if (file != null) {
        final jsonList = _preferences.map((p) => p.toJson()).toList();
        await file.writeAsString(jsonEncode(jsonList));
      }
    } catch (_) {}
  }

  Future<IntentParseResult?> _queryGemini(String input, Track? currentTrack) async {
    final gemini = GeminiService.instance;
    if (!gemini.isConfigured) return null;

    final prompt = """
You are the AI Music Assistant in ArgonMusic, an audiophile music player.
The user asked: "$input"
Current track playing: ${currentTrack != null ? "${currentTrack.title} by ${currentTrack.artistName}" : "None"}

Map this query to one of these actions:
1. "mix" (create/play music mix)
2. "queue" (queue similar songs)
3. "playlist" (create a named playlist)
4. "sleepTimer" (stop playing after duration)
5. "explain" (explain recommendation)
6. "preference" (save taste or behavior preference)
7. "playbackControl" (pause, resume, skip)

Reply ONLY in strict JSON format:
{
  "replyText": "<concise, helpful 1-2 sentence response to the user>",
  "actionType": "<one of the action names above>",
  "actionLabel": "<short button label>",
  "description": "<one sentence description>",
  "isDestructive": false,
  "parameters": {}
}
""";

    try {
      final response = await gemini.promptCustomText(prompt);
      if (response.isNotEmpty) {
        final cleanJson = response.replaceAll('```json', '').replaceAll('```', '').trim();
        final map = jsonDecode(cleanJson);
        final actionTypeStr = map['actionType'] as String? ?? 'mix';
        final replyText = map['replyText'] as String? ?? 'Processing your request.';
        final actionType = AssistantActionType.values.firstWhere(
          (a) => a.name == actionTypeStr,
          orElse: () => AssistantActionType.mix,
        );

        return IntentParseResult(
          replyText: replyText,
          action: AssistantAction(
            type: actionType,
            label: map['actionLabel'] as String? ?? 'Execute Action',
            description: map['description'] as String? ?? '',
            parameters: (map['parameters'] as Map<String, dynamic>?) ?? {},
            isDestructive: map['isDestructive'] as bool? ?? false,
            requiresConfirmation: map['isDestructive'] as bool? ?? false,
          ),
          confidence: 0.96,
        );
      }
    } catch (_) {}
    return null;
  }
}
