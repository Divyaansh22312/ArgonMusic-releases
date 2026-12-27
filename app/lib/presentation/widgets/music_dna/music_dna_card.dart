import 'package:flutter/material.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../domain/music_dna/music_dna_models.dart';

/// Shareable visual taste fingerprint card widget
class MusicDnaCard extends StatelessWidget {
  final MusicDnaProfile profile;
  final GlobalKey boundaryKey;
  final String userName;

  const MusicDnaCard({
    super.key,
    required this.profile,
    required this.boundaryKey,
    this.userName = 'Audiophile Listener',
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      key: boundaryKey,
      child: Container(
        width: 440,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF1E1E28),
              Color(0xFF121218),
              Color(0xFF0A0A0E),
            ],
          ),
          border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 30,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Bar
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: ArgonColors.accentGradient,
                      ),
                      child: const Icon(Icons.fingerprint_rounded, size: 20, color: Colors.black),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          userName,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                            fontFamily: ArgonTypography.fontFamily,
                          ),
                        ),
                        const Text(
                          'ARGON MUSIC DNA • TASTE FINGERPRINT',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.2,
                            color: ArgonColors.accentIce,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: const Text('BIT-PERFECT HI-FI', style: TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const Divider(height: 28, color: Colors.white12),

            // Top Genres Breakdown
            const Text(
              'SONIC GENRE SIGNATURE',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white70, letterSpacing: 0.8),
            ),
            const SizedBox(height: 10),
            ...profile.topGenres.entries.take(4).map((entry) {
              final pct = (entry.value * 100).round();
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(entry.key, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500)),
                        Text('$pct%', style: const TextStyle(color: ArgonColors.accentIce, fontSize: 12, fontWeight: FontWeight.bold)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: entry.value,
                        backgroundColor: Colors.white.withValues(alpha: 0.06),
                        valueColor: const AlwaysStoppedAnimation<Color>(ArgonColors.argonCyan),
                        minHeight: 6,
                      ),
                    ),
                  ],
                ),
              );
            }),

            const SizedBox(height: 16),

            // Acoustic Dynamics (Energy & Tempo)
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('TEMPO RANGE', style: TextStyle(fontSize: 9, color: Colors.white60, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Text(
                          '${profile.avgTempo.round()} BPM',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                        Text(
                          '${profile.minTempo.round()} - ${profile.maxTempo.round()} BPM Range',
                          style: const TextStyle(fontSize: 10, color: Colors.white54),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('ENERGY INDEX', style: TextStyle(fontSize: 9, color: Colors.white60, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Text(
                          '${(profile.avgEnergy * 100).round()}%',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                        Text(
                          profile.avgEnergy > 0.65 ? 'High Dynamic Drive' : 'Introspective & Calm',
                          style: const TextStyle(fontSize: 10, color: Colors.white54),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),

            // Repeat vs Discovery Gauge
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Replay ${(profile.repeatRatio * 100).round()}%', style: const TextStyle(color: Colors.white70, fontSize: 11)),
                    const Text('EXPLORATION PROFILE', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Colors.white60)),
                    Text('Discovery ${(profile.discoveryRatio * 100).round()}%', style: const TextStyle(color: ArgonColors.accentIce, fontSize: 11, fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    height: 8,
                    child: Row(
                      children: [
                        Expanded(
                          flex: (profile.repeatRatio * 100).round(),
                          child: Container(color: Colors.white38),
                        ),
                        Expanded(
                          flex: (profile.discoveryRatio * 100).round(),
                          child: Container(color: ArgonColors.argonPink),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),

            // Time of Day Patterns
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: profile.timeOfDayPatterns.entries.map((entry) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${entry.key}: ', style: const TextStyle(color: Colors.white60, fontSize: 10, fontWeight: FontWeight.bold)),
                      Text(entry.value, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600)),
                    ],
                  ),
                );
              }).toList(),
            ),

            const SizedBox(height: 16),
            const Center(
              child: Text(
                'Calculated entirely on-device • 100% Private • ArgonMusic',
                style: TextStyle(fontSize: 9, color: Colors.white38, letterSpacing: 0.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
