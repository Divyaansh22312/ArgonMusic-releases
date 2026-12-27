import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:argonmusic/core/theme/argon_colors.dart';
import 'package:argonmusic/core/theme/argon_theme.dart';
import 'package:argonmusic/core/theme/argon_typography.dart';
import 'package:argonmusic/core/widgets/glass_container.dart';

Widget buildMockDownloadsView({required bool isMobile}) {
  return Scaffold(
    backgroundColor: const Color(0xFF0D0E15),
    appBar: AppBar(
      backgroundColor: const Color(0xFF13141F),
      elevation: 0,
      title: const Text('Downloads', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.white)),
      actions: [
        IconButton(
          icon: const Icon(Icons.settings_outlined, color: Colors.white70),
          onPressed: () {},
        ),
      ],
    ),
    body: SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: isMobile ? 16 : 28, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Storage Bar & Smart Downloads Card
          GlassContainer(
            padding: const EdgeInsets.all(16),
            margin: const EdgeInsets.only(bottom: 20),
            borderRadius: BorderRadius.circular(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text("Offline Storage", style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 13), overflow: TextOverflow.ellipsis),
                    ),
                    SizedBox(width: 8),
                    Text("48.6 MB", style: TextStyle(color: ArgonColors.argonCyan, fontWeight: FontWeight.bold, fontSize: 12)),
                  ],
                ),
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: 0.047,
                  backgroundColor: ArgonColors.surfaceElevated,
                  valueColor: const AlwaysStoppedAnimation<Color>(ArgonColors.argonCyan),
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                ),
                const Divider(color: ArgonColors.borderSubtle, height: 24),
                const Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text("Smart Downloads for Liked Songs", style: TextStyle(fontWeight: FontWeight.w600, color: Colors.white, fontSize: 13)),
                          SizedBox(height: 2),
                          Text("Automatically save liked tracks for offline playback", style: TextStyle(color: ArgonColors.textSecondary, fontSize: 11)),
                        ],
                      ),
                    ),
                    Icon(Icons.toggle_on_rounded, color: ArgonColors.argonCyan, size: 36),
                  ],
                ),
              ],
            ),
          ),

          // Active Downloads Queue
          const Text("Download Queue (1)", style: ArgonTypography.sectionTitle),
          const SizedBox(height: 12),
          GlassContainer(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            borderRadius: BorderRadius.circular(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.downloading_rounded, color: ArgonColors.argonCyan, size: 20),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text("Get Lucky", style: TextStyle(fontWeight: FontWeight.w600, color: Colors.white, fontSize: 13)),
                          Text(
                            "Daft Punk ft. Pharrell Williams • 3.2 MB / 5.0 MB (65%) • 1.4 MB/s",
                            style: TextStyle(color: ArgonColors.textSecondary, fontSize: 11),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.pause_rounded, size: 18, color: Colors.white70),
                      onPressed: () {},
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18, color: ArgonColors.textMuted),
                      onPressed: () {},
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const LinearProgressIndicator(
                  value: 0.65,
                  backgroundColor: ArgonColors.surfaceElevated,
                  valueColor: AlwaysStoppedAnimation<Color>(ArgonColors.argonCyan),
                  minHeight: 3,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Completed Downloads List
          const Text("Downloaded Tracks (2)", style: ArgonTypography.sectionTitle),
          const SizedBox(height: 12),

          GlassContainer(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            borderRadius: BorderRadius.circular(12),
            child: Row(
              children: [
                const Icon(Icons.download_done_rounded, color: ArgonColors.argonCyan, size: 20),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("Instant Crush", style: TextStyle(fontWeight: FontWeight.w600, color: Colors.white), maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text("Daft Punk ft. Julian Casablancas • 5.2 MB", style: TextStyle(fontSize: 12, color: ArgonColors.textSecondary)),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.more_vert_rounded, size: 18, color: ArgonColors.textMuted),
                  onPressed: () {},
                ),
                IconButton(
                  icon: const Icon(Icons.play_arrow_rounded, color: Colors.white),
                  onPressed: () {},
                ),
              ],
            ),
          ),

          GlassContainer(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            borderRadius: BorderRadius.circular(12),
            child: Row(
              children: [
                const Icon(Icons.download_done_rounded, color: ArgonColors.argonCyan, size: 20),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("Starboy", style: TextStyle(fontWeight: FontWeight.w600, color: Colors.white), maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text("The Weeknd ft. Daft Punk • 6.8 MB", style: TextStyle(fontSize: 12, color: ArgonColors.textSecondary)),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.more_vert_rounded, size: 18, color: ArgonColors.textMuted),
                  onPressed: () {},
                ),
                IconButton(
                  icon: const Icon(Icons.play_arrow_rounded, color: Colors.white),
                  onPressed: () {},
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

void main() {
  testWidgets('Capture Downloads screen screenshots (Desktop and Mobile)', (tester) async {
    final dir = Directory('D:/ArgonMusic/docs/screenshots');
    if (!dir.existsSync()) dir.createSync(recursive: true);

    // 1. Desktop Screenshot (1280x800)
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    final desktopKey = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: ArgonTheme(
          theme: ArgonThemeData.dark(),
          child: RepaintBoundary(
            key: desktopKey,
            child: buildMockDownloadsView(isMobile: false),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.runAsync(() async {
      final boundary = desktopKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('D:/ArgonMusic/docs/screenshots/part3_downloads_desktop.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
    });
    expect(File('D:/ArgonMusic/docs/screenshots/part3_downloads_desktop.png').existsSync(), isTrue);

    // 2. Mobile Screenshot (360x640)
    await tester.binding.setSurfaceSize(const Size(360, 640));
    final mobileKey = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: ArgonTheme(
          theme: ArgonThemeData.dark(),
          child: RepaintBoundary(
            key: mobileKey,
            child: buildMockDownloadsView(isMobile: true),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.runAsync(() async {
      final boundary = mobileKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('D:/ArgonMusic/docs/screenshots/part3_downloads_mobile.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
    });
    expect(File('D:/ArgonMusic/docs/screenshots/part3_downloads_mobile.png').existsSync(), isTrue);

    await tester.binding.setSurfaceSize(null);
  });
}
