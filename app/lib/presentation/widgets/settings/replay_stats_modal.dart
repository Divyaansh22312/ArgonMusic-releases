import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/glass_container.dart';
import '../../controllers/player_controller.dart';

void showReplayStatsModal(BuildContext context, PlayerController controller) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => ReplayStatsModal(controller: controller),
  );
}

class ReplayStatsModal extends StatefulWidget {
  final PlayerController controller;

  const ReplayStatsModal({super.key, required this.controller});

  @override
  State<ReplayStatsModal> createState() => _ReplayStatsModalState();
}

class _ReplayStatsModalState extends State<ReplayStatsModal> {
  int _chartDays = 7; // 7, 14, or 30 days

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: widget.controller.db.getReplayStatistics(),
      builder: (context, snapshot) {
        final theme = ArgonTheme.of(context);
        final data = snapshot.data ?? {};
        final totalPlays = (data['totalPlays'] as int?) ?? 0;
        final totalDwellSec =
            ((data['totalDwellSec'] as int?) ?? 0) + widget.controller.currentTrackActiveDwellSeconds;
        final totalMinutes = totalDwellSec ~/ 60;
        final formattedTime = totalMinutes >= 60
            ? '${totalMinutes ~/ 60}h ${totalMinutes % 60}m'
            : '$totalMinutes min';
        final topSongs = (data['topSongs'] as List?) ?? [];
        final topArtists = (data['topArtists'] as List?) ?? [];
        final topAlbums = (data['topAlbums'] as List?) ?? [];
        final rawDaily = (data['dailyMinutes'] as Map?) ?? {};
        final peakHour = (data['peakHour'] as int?) ?? 21;

        final now = DateTime.now();
        final todayKey = '${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
        final todayMinutes = ((rawDaily[todayKey] as num?)?.toInt() ?? 0) +
            (widget.controller.currentTrackActiveDwellSeconds ~/ 60);

        // Compute active consecutive-day listening streak
        int streakDays = 0;
        for (int d = 0; d < 60; d++) {
          final dt = now.subtract(Duration(days: d));
          final k = '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
          final mins = (rawDaily[k] as num?)?.toInt() ?? (d == 0 ? todayMinutes : 0);
          if (mins > 0) {
            streakDays++;
          } else if (d > 0) {
            break;
          }
        }

        // Build ordered daily series for the selected window (7 / 14 / 30 days)
        final chartPoints = <({String label, int minutes, bool isToday})>[];
        const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
        for (int i = _chartDays - 1; i >= 0; i--) {
          final dt = now.subtract(Duration(days: i));
          final k = '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
          final mins = i == 0 ? todayMinutes : ((rawDaily[k] as num?)?.toInt() ?? 0);
          final lbl = _chartDays <= 7
              ? weekdays[dt.weekday - 1]
              : '${dt.day}/${dt.month}';
          chartPoints.add((label: lbl, minutes: mins, isToday: i == 0));
        }

        final mostPlayedArtist = topArtists.isNotEmpty
            ? ((topArtists.first as Map)['name']?.toString() ?? '—')
            : '—';
        final mostPlayedArtistPlays = topArtists.isNotEmpty
            ? ((topArtists.first as Map)['count'] as num?)?.toInt() ?? 0
            : 0;

        return GlassContainer(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 30),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.86,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.bar_chart_rounded, color: theme.accent, size: 24),
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text("Daily Charts & Stats", style: ArgonTypography.sectionTitleOf(context)),
                              Text(
                                "On-device listening analytics · Zero telemetry",
                                style: TextStyle(fontSize: 12, color: theme.textSecondary),
                              ),
                            ],
                          ),
                        ],
                      ),
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: theme.textSecondary),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // 4 KPI Metric Tiles
                  Row(
                    children: [
                      Expanded(
                        child: _metricTile(
                          theme,
                          'TOTAL TIME',
                          formattedTime,
                          '$totalMinutes total min',
                          theme.accent,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _metricTile(
                          theme,
                          'TODAY',
                          '$todayMinutes min',
                          '$streakDays-day streak',
                          const Color(0xFF10B981),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _metricTile(
                          theme,
                          'MOST PLAYED ARTIST',
                          mostPlayedArtist,
                          mostPlayedArtistPlays > 0 ? '$mostPlayedArtistPlays plays' : 'Listen to unlock',
                          const Color(0xFF6B85FF),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _metricTile(
                          theme,
                          'TOTAL PLAYS',
                          '$totalPlays',
                          'Peak hour: ${peakHour.toString().padLeft(2, '0')}:00',
                          theme.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Daily Listening Bar Chart Card
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: theme.textPrimary.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: theme.borderSubtle),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Daily Listening (minutes)',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: theme.textPrimary,
                              ),
                            ),
                            Row(
                              children: [7, 14, 30].map((d) {
                                final sel = _chartDays == d;
                                return Padding(
                                  padding: const EdgeInsets.only(left: 4),
                                  child: GestureDetector(
                                    onTap: () => setState(() => _chartDays = d),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: sel ? theme.accent : Colors.transparent,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: sel ? theme.accent : theme.borderSubtle,
                                        ),
                                      ),
                                      child: Text(
                                        '${d}d',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: sel ? theme.playButtonForeground : theme.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          height: 120,
                          child: _DailyListeningBarChart(
                            points: chartPoints,
                            accent: theme.accent,
                            muted: theme.textMuted,
                            textColor: theme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),

                  // Top Songs
                  Text("Top Songs", style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: theme.textPrimary)),
                  const SizedBox(height: 10),
                  if (topSongs.isEmpty)
                    Text("No playback history recorded yet. Start listening to generate Replay stats!",
                        style: TextStyle(fontSize: 12, color: theme.textMuted))
                  else
                    ...topSongs.asMap().entries.map((entry) {
                      final rank = entry.key + 1;
                      final s = entry.value as Map<String, dynamic>;
                      return _buildRankRow(
                        theme: theme,
                        rank: rank,
                        title: s['title'] ?? 'Unknown Song',
                        subtitle: s['artist'] ?? '',
                        count: "${s['count']} plays",
                      );
                    }),
                  const SizedBox(height: 20),

                  // Top Artists
                  Text("Top Artists", style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: theme.textPrimary)),
                  const SizedBox(height: 10),
                  if (topArtists.isEmpty)
                    Text("No artist affinity recorded yet.",
                        style: TextStyle(fontSize: 12, color: theme.textMuted))
                  else
                    ...topArtists.asMap().entries.map((entry) {
                      final rank = entry.key + 1;
                      final a = entry.value as Map<String, dynamic>;
                      return _buildRankRow(
                        theme: theme,
                        rank: rank,
                        title: a['name'] ?? 'Unknown Artist',
                        subtitle: "Favorite Artist",
                        count: "${a['count']} plays",
                      );
                    }),
                  const SizedBox(height: 20),

                  // Top Albums
                  if (topAlbums.isNotEmpty) ...[
                    Text("Top Albums", style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: theme.textPrimary)),
                    const SizedBox(height: 10),
                    ...topAlbums.asMap().entries.map((entry) {
                      final rank = entry.key + 1;
                      final alb = entry.value as Map<String, dynamic>;
                      return _buildRankRow(
                        theme: theme,
                        rank: rank,
                        title: alb['name'] ?? 'Unknown Album',
                        subtitle: "Album Collection",
                        count: "${alb['count']} plays",
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _metricTile(ArgonThemeData theme, String label, String value, String sub, Color valueColor) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: theme.textPrimary.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 9.5,
              letterSpacing: 0.9,
              color: theme.textMuted,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w900,
              color: valueColor,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: theme.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildRankRow({
    required ArgonThemeData theme,
    required int rank,
    required String title,
    required String subtitle,
    required String count,
  }) {
    Color rankColor;
    if (rank == 1) {
      rankColor = const Color(0xFFFFD700);
    } else if (rank == 2) {
      rankColor = const Color(0xFFC0C0C0);
    } else if (rank == 3) {
      rankColor = const Color(0xFFCD7F32);
    } else {
      rankColor = theme.textMuted;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: theme.textPrimary.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.borderSubtle),
      ),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: rankColor.withValues(alpha: 0.2),
            ),
            child: Text(
              "$rank",
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: rankColor),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: theme.textPrimary),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 11, color: theme.textSecondary),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: theme.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              count,
              style: TextStyle(fontSize: 11, color: theme.accent, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}

class _DailyListeningBarChart extends StatelessWidget {
  final List<({String label, int minutes, bool isToday})> points;
  final Color accent;
  final Color muted;
  final Color textColor;

  const _DailyListeningBarChart({
    required this.points,
    required this.accent,
    required this.muted,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    final maxMin = points.fold<int>(10, (m, e) => math.max(m, e.minutes));
    final showEvery = points.length <= 7 ? 1 : (points.length <= 14 ? 2 : 5);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(points.length, (i) {
        final pt = points[i];
        final frac = (pt.minutes / maxMin).clamp(0.06, 1.0);
        final showLabel = i % showEvery == 0 || pt.isToday;
        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (pt.minutes > 0 && points.length <= 14)
                  Text(
                    '${pt.minutes}',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: pt.isToday ? accent : muted,
                    ),
                  ),
                const SizedBox(height: 3),
                Expanded(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: FractionallySizedBox(
                      heightFactor: frac,
                      child: Tooltip(
                        message: '${pt.label}: ${pt.minutes} min',
                        child: Container(
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: pt.isToday
                                ? accent
                                : accent.withValues(alpha: pt.minutes > 0 ? 0.52 : 0.16),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                SizedBox(
                  height: 14,
                  child: showLabel
                      ? Text(
                          pt.isToday ? 'Today' : pt.label,
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: pt.isToday ? FontWeight.w800 : FontWeight.w500,
                            color: pt.isToday ? accent : textColor,
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}
