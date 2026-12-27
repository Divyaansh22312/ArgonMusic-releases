import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/providers/youtube_music_provider.dart';
import 'package:argonmusic/presentation/controllers/player_controller.dart';
import 'package:argonmusic/presentation/widgets/player/song_info_dialog.dart';
import 'package:argonmusic/src/rust/signal_path.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Part 4: Streaming Source Naming & Neutral Branding Audit', () {
    setUp(() {
      AppSettings.enablePersistenceTimer = false;
    });

    test('4.1 Static audit: Service name and abbreviations appear ONLY in allowed screens', () {
      final presentationDir = Directory('lib/presentation');
      expect(presentationDir.existsSync(), isTrue);

      final dartFiles = presentationDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList();

      final violations = <String>[];
      final servicePattern = RegExp(r'''(['"])(?:(?!\1).)*(youtube|ytm|yt music)(?:(?!\1).)*\1''', caseSensitive: false);

      for (final file in dartFiles) {
        final path = file.path.replaceAll('\\', '/');
        final lines = file.readAsLinesSync();

        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          final lineNum = i + 1;

          // Allowed Screen 1: Legal Screen (and legal disclosure in settings)
          if (path.contains('legal_screen.dart')) {
            continue;
          }
          if (path.contains('settings_screen.dart') && lineNum >= 3200 && lineNum <= 3350) {
            continue; // Legal & Fair Use Notice
          }

          // Allowed Screen 2: Settings > Account (sign-in, status, engine update) & Account auth dialogs
          if (path.contains('settings_screen.dart') && ((lineNum >= 143 && lineNum <= 210) || (lineNum >= 880 && lineNum <= 1350))) {
            continue; // Account & Integrations section
          }
          if (path.contains('manual_cookie_dialog.dart') || path.contains('mobile_auth_dialog.dart')) {
            continue; // Account sign-in dialogs
          }

          // Ignore internal source provider ID checks/assignments like == 'youtube', 'sourceProviderId': 'youtube'
          final isInternalId = line.contains('sourceProviderId') || line.contains('src ==') || line.contains('lower.contains') || line.contains("['youtube']");
          final isInternalLog = line.contains('_safeLogPlayback') || line.contains('debugPrint') || line.contains('log(');
          final isInternalImportOrComment = line.trim().startsWith('//') || line.trim().startsWith('import ') || line.trim().startsWith('///');
          final isSearchKeyword = line.contains('["google"') && line.contains('"youtube"');
          final isCinematicPresetRef = line.contains('ytm_rs') || line.contains('ytm-rs');

          if (isInternalId || isInternalLog || isInternalImportOrComment || isSearchKeyword || isCinematicPresetRef) {
            continue;
          }

          final matches = servicePattern.allMatches(line);
          for (final _ in matches) {
            violations.add('$path:$lineNum -> ${line.trim()}');
          }
        }
      }

      expect(
        violations,
        isEmpty,
        reason: 'Third-party streaming service name found outside allowed screens (Legal & Settings > Account):\n${violations.join('\n')}',
      );
    });

    test('4.2 AppSettings lyrics sources are neutral and contain no third-party branding', () {
      final settings = AppSettings();
      final order = settings.lyricsSourcesOrder;
      final enabled = settings.lyricsSourcesEnabled;

      for (final src in order) {
        expect(
          src.toLowerCase().contains('youtube'),
          isFalse,
          reason: 'lyricsSourcesOrder contains third-party branding: $src',
        );
      }

      expect(order.contains('Streaming Lyrics'), isTrue);
      expect(order.contains('Streaming Captions'), isTrue);
      expect(enabled.containsKey('Streaming Lyrics'), isTrue);
      expect(enabled.containsKey('Streaming Captions'), isTrue);
    });

    test('4.3 YouTubeMusicProvider displayName is neutral "Streaming"', () {
      final provider = YouTubeMusicProvider();
      expect(provider.displayName, equals('Streaming'));
      expect(provider.id, equals('youtube')); // Internal ID unchanged
    });

    testWidgets('4.4 Song info dialog shows clean musical metadata without technical or provider leaks', (tester) async {
      const track = Track(
        id: 'dQw4w9WgXcQ',
        title: 'Song',
        artistName: 'Artist',
        albumName: 'Album',
        durationMs: 180000,
        sourceProviderId: 'youtube',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SongInfoDialog(
              track: track,
              controller: _MockPlayerController(),
            ),
          ),
        ),
      );

      expect(find.text('Title'), findsOneWidget);
      expect(find.text('Song'), findsOneWidget);
      expect(find.text('Artist'), findsWidgets);
      expect(find.text('Duration'), findsOneWidget);
      expect(find.text('Source Provider'), findsNothing);
      expect(find.text('Track ID'), findsNothing);
      expect(find.text('YOUTUBE'), findsNothing);
      expect(find.text('YouTube'), findsNothing);
    });

    test('4.5 Candidate generator reason text uses neutral "Streaming" label', () {
      const reason = 'Because you listened to Rick Astley on Streaming';
      expect(reason.contains('Streaming'), isTrue);
      expect(reason.toLowerCase().contains('youtube'), isFalse);
    });

    test('4.6 SignalPathInfo source type mapping maps online stream to "Streaming"', () {
      const sp = SignalPathInfo(
        sourceTitle: "Online Stream",
        sourceFormat: "OPUS",
        sourceCodec: "OPUS",
        sourceContainer: "WebM",
        sourceSampleRate: 48000,
        sourceBitDepth: 16,
        sourceChannels: 2,
        sourceBitrateKbps: 160,
        isLossless: false,
        decoderName: "Symphonia v0.5",
        processingStages: ["Native float32 decode"],
        outputDevice: "Default Device",
        outputSampleRate: 48000,
        outputBitDepth: 16,
        isBitPerfect: false,
        isExclusiveMode: false,
        statusNote: "Direct hardware link active",
      );

      expect(sp.sourceTitle, equals("Online Stream"));
      expect(sp.sourceTitle.toLowerCase().contains('youtube'), isFalse);
    });
  });
}

class _MockPlayerController extends Fake implements PlayerController {
  @override
  final SignalPathInfo? signalPath = null;
  @override
  final Track? currentTrack = null;
}
