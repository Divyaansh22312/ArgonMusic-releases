import 'package:flutter/material.dart';
import '../../core/theme/argon_theme.dart';
import '../../core/theme/argon_typography.dart';
import '../../core/widgets/glass_container.dart';
import '../../domain/music_dna/music_dna_models.dart';
import '../../domain/music_dna/music_dna_service.dart';
import '../controllers/player_controller.dart';
import '../widgets/music_dna/music_dna_card.dart';

/// Screen presenting the user's private on-device Music DNA taste fingerprint
class MusicDnaScreen extends StatefulWidget {
  final PlayerController controller;

  const MusicDnaScreen({super.key, required this.controller});

  @override
  State<MusicDnaScreen> createState() => _MusicDnaScreenState();
}

class _MusicDnaScreenState extends State<MusicDnaScreen> {
  final GlobalKey _cardBoundaryKey = GlobalKey();
  final MusicDnaService _dnaService = MusicDnaService.instance;

  MusicDnaProfile? _profile;
  bool _isLoading = true;
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    setState(() => _isLoading = true);
    final p = await _dnaService.computeProfile(widget.controller.db);
    if (mounted) {
      setState(() {
        _profile = p;
        _isLoading = false;
      });
    }
  }

  Future<void> _exportShareCard() async {
    setState(() => _isExporting = true);
    try {
      final bytes = await _dnaService.exportCardToImage(_cardBoundaryKey);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              bytes != null
                  ? 'Music DNA card exported successfully (${(bytes.lengthInBytes / 1024).round()} KB)!'
                  : 'Failed to capture image.',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  void _compareWithFriend() {
    if (_profile == null) return;
    final mySummary = _profile!.toShareableSummary(displayName: 'You');
    // Simulated friend summary for room demo
    final friendSummary = MusicDnaSummary(
      displayName: 'Sam (DJ)',
      topGenres: ['Electronic', 'Synthwave', 'Acoustic'],
      topMood: 'Focus',
      avgEnergy: 0.72,
      avgTempo: 124.0,
      repeatVsDiscovery: '55% Replay / 45% Discovery',
    );

    final comparison = _dnaService.compareSummaries(mySummary, friendSummary);

    showDialog(
      context: context,
      builder: (ctx) => _ComparisonDialog(comparison: comparison, friendName: friendSummary.displayName),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);

    return Scaffold(
      backgroundColor: theme.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          'Music DNA',
          style: TextStyle(
            color: theme.textPrimary,
            fontWeight: FontWeight.bold,
            fontFamily: ArgonTypography.fontFamily,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Recompute from history',
            onPressed: _loadProfile,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              physics: const BouncingScrollPhysics(),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    children: [
                      // DNA Card
                      MusicDnaCard(
                        profile: _profile ?? MusicDnaProfile.empty(),
                        boundaryKey: _cardBoundaryKey,
                      ),
                      const SizedBox(height: 24),

                      // Action Buttons
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: theme.accent,
                                foregroundColor: Colors.black,
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              icon: _isExporting
                                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                                  : const Icon(Icons.share_rounded, size: 18),
                              label: const Text('Export Share Card', style: TextStyle(fontWeight: FontWeight.bold)),
                              onPressed: _isExporting ? null : _exportShareCard,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: theme.textPrimary,
                                side: BorderSide(color: theme.borderSubtle),
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              icon: const Icon(Icons.groups_rounded, size: 18),
                              label: const Text('Compare in Room', style: TextStyle(fontWeight: FontWeight.w600)),
                              onPressed: _compareWithFriend,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Your Music DNA is computed purely from your local database listening events on this device. No private playback data or listening history is ever uploaded.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11, color: theme.textSecondary, height: 1.4),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class _ComparisonDialog extends StatelessWidget {
  final DnaComparisonResult comparison;
  final String friendName;

  const _ComparisonDialog({required this.comparison, required this.friendName});

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: GlassContainer(
          borderRadius: BorderRadius.circular(20),
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(Icons.compare_arrows_rounded, color: theme.accent, size: 22),
                      const SizedBox(width: 8),
                      Text('Room DNA Comparison', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: theme.textPrimary)),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    color: theme.textSecondary,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Alignment Score
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: theme.accent.withValues(alpha: 0.15),
                  border: Border.all(color: theme.accent.withValues(alpha: 0.5), width: 2),
                ),
                child: Text(
                  '${comparison.alignmentPercentage}%',
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: theme.accent),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Acoustic Alignment with $friendName',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: theme.textPrimary),
              ),
              const SizedBox(height: 8),
              Text(
                comparison.summarySentence,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: theme.textSecondary, height: 1.4),
              ),
              if (comparison.sharedGenres.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  children: comparison.sharedGenres.map((g) => Chip(
                    label: Text(g, style: TextStyle(fontSize: 11, color: theme.textPrimary)),
                    backgroundColor: theme.surfaceElevated.withValues(alpha: 0.7),
                    side: BorderSide(color: theme.borderSubtle),
                  )).toList(),
                ),
              ],
              const SizedBox(height: 16),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.accent,
                  foregroundColor: theme.playButtonForeground,
                  minimumSize: const Size(double.infinity, 40),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
