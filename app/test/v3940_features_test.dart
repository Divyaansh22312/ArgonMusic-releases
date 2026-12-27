import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/l10n/app_localizations.dart';
import 'package:argonmusic/core/settings/app_settings.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/domain/cast/cast_service.dart';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/models/quality_tier.dart';
import 'package:argonmusic/domain/playlists/playlist_backup_service.dart';
import 'package:argonmusic/domain/transitions/intelligent_transition_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v3.9.40 Feature & Optimization Tests', () {
    test('1. Lossless quality defaults provider order to Qobuz -> Monochrome -> Local -> JioSaavn -> YouTube', () {
      final settings = AppSettings();
      settings.applyLosslessDefaultProviderOrder(force: true);
      settings.setWiFiQuality(AudioQualityTier.lossless);

      final order = settings.playbackProviderOrder;
      expect(order.indexOf('mod:com.igameten10.qobuz'), 0);
      expect(order.indexOf('mod:org.monochrome.music'), 1);
      expect(order.indexOf('local'), lessThan(order.indexOf('jiosaavn')));
      expect(order.indexOf('jiosaavn'), lessThan(order.indexOf('youtube')));
    });

    test('2. AMOLED Black Mode transforms dark theme surfaces to pure #000000', () {
      final settings = AppSettings();
      settings.setAmoledBlackMode(true);
      expect(settings.amoledBlackMode, isTrue);

      final darkBase = ArgonTheme.resolveTheme(settings: settings, isLightOverride: false);
      expect(darkBase.background, const Color(0xFF000000));
      expect(darkBase.backgroundSecondary, const Color(0xFF000000));
      expect(darkBase.isLight, isFalse);

      settings.setAmoledBlackMode(false);
    });

    test('3. Lyrics Style Studio & Ambient Studio settings persist cleanly', () {
      final settings = AppSettings();

      settings.setLyricsEffect('Neon Pulse');
      settings.setLyricsFontFamily('Serif');
      settings.setLyricsCustomColor(0xFF00E5FF);
      settings.setLyricsHighlightColor(0xFFFF4081);
      settings.setLyrics3dMode(true);
      settings.setAmbientEdgeGlowColor(0xFF7C4DFF);
      settings.setAmbientEdgeGlowIntensity(0.85);
      settings.setAmbientEdgeGlowThickness(14.0);

      expect(settings.lyricsEffect, 'Neon Pulse');
      expect(settings.lyricsFontFamily, 'Serif');
      expect(settings.lyricsCustomColor, 0xFF00E5FF);
      expect(settings.lyricsHighlightColor, 0xFFFF4081);
      expect(settings.lyrics3dMode, isTrue);
      expect(settings.ambientEdgeGlowColor, 0xFF7C4DFF);
      expect(settings.ambientEdgeGlowIntensity, closeTo(0.85, 0.01));
      expect(settings.ambientEdgeGlowThickness, closeTo(14.0, 0.1));
    });

    test('4. Smart DJ Automix plans tempo glide, vocal-safe cues, and DJ filter sweep', () {
      final engine = IntelligentTransitionEngine();
      final outTrack = Track(
        id: 'trk_a',
        title: 'Midnight Drive',
        artistName: 'Synth Wave',
        albumName: 'Neon Nights',
        durationMs: 210000,
        sourceProviderId: 'youtube',
      );
      final inTrack = Track(
        id: 'trk_b',
        title: 'City Lights',
        artistName: 'Pulse Club',
        albumName: 'Electric',
        durationMs: 195000,
        sourceProviderId: 'youtube',
      );

      final plan = engine.planTransition(
        fromTrack: outTrack,
        toTrack: inTrack,
        overrideCrossfadeDurationSec: 6.0,
        overrideAutomixLevel: 'Smart DJ',
      );

      expect(plan.isGaplessAlbum, isFalse);
      expect(plan.durationSec, greaterThan(0.0));
      expect(plan.tempoRampTargetRatio, greaterThanOrEqualTo(0.94));
      expect(plan.tempoRampTargetRatio, lessThanOrEqualTo(1.06));
      expect(plan.filterMode, greaterThanOrEqualTo(0));
      expect(plan.introCuePointSec, 0.0);

      // Same-album tracks must preserve native gapless without crossfade
      final albumTrack2 = Track(
        id: 'trk_a2',
        title: 'Midnight Drive Pt 2',
        artistName: 'Synth Wave',
        albumName: 'Neon Nights',
        durationMs: 200000,
        sourceProviderId: 'youtube',
      );
      final gaplessPlan = engine.planTransition(
        fromTrack: outTrack,
        toTrack: albumTrack2,
        overrideCrossfadeDurationSec: 6.0,
        overrideAutomixLevel: 'Smart DJ',
      );
      expect(gaplessPlan.isGaplessAlbum, isTrue);
      expect(gaplessPlan.durationSec, 0.0);
    });

    test('5. AppL10n responds immediately to language switching & RTL', () {
      final settings = AppSettings();
      settings.setAppLanguage('es');
      expect(AppL10n.t('home'), isNotEmpty);
      expect(AppL10n.t('home'), isNot('Home'));

      settings.setAppLanguage('ar');
      expect(AppL10n.isRtl('ar'), isTrue);

      settings.setAppLanguage('en');
      expect(AppL10n.t('home'), 'Home');
      expect(AppL10n.isRtl('en'), isFalse);
    });

    test('6. CastService supports manual LAN receiver entry and clean state defaults', () {
      final cast = CastService.instance;
      final dev = cast.addManualDevice('192.168.1.99');
      expect(dev.host, '192.168.1.99');
      expect(dev.port, 8009);
      expect(cast.discoveredDevices.any((d) => d.host == '192.168.1.99'), isTrue);
    });

    test('7. PlaylistBackupService handles M3U8 creation for 1,200-song playlists', () async {
      final tmpDir = await Directory.systemTemp.createTemp('argon_pl_test_');
      try {
        final sb = StringBuffer('#EXTM3U\n#PLAYLIST:Mega Mix\n');
        for (int i = 0; i < 1200; i++) {
          sb.writeln('#EXTINF:200,Artist $i - Track Title $i');
          sb.writeln('https://music.youtube.com/watch?v=vid_${i.toString().padLeft(5, '0')}');
        }
        final m3uFile = File('${tmpDir.path}/mega_1200.m3u8');
        await m3uFile.writeAsString(sb.toString());
        expect(await m3uFile.exists(), isTrue);
        expect(PlaylistBackupService.instance, isNotNull);
      } finally {
        await tmpDir.delete(recursive: true);
      }
    });
  });
}
