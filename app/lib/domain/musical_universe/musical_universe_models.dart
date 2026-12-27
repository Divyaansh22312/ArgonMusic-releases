import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/music_models.dart';

/// The 5 core connection branches defining a track's musical universe
enum UniverseBranchType {
  emotion,
  atmosphere,
  sound,
  era,
  unexpected;

  String get displayName {
    switch (this) {
      case UniverseBranchType.emotion:
        return 'Same Emotion';
      case UniverseBranchType.atmosphere:
        return 'Same Atmosphere';
      case UniverseBranchType.sound:
        return 'Same Sound';
      case UniverseBranchType.era:
        return 'Same Era';
      case UniverseBranchType.unexpected:
        return 'Unexpected Connection';
    }
  }

  String get description {
    switch (this) {
      case UniverseBranchType.emotion:
        return 'Tracks sharing emotional resonance, lyrical vulnerability, and mood';
      case UniverseBranchType.atmosphere:
        return 'Tracks with matching spatial production, instrumentation, and sonic depth';
      case UniverseBranchType.sound:
        return 'Tracks with identical vocal style, melodic contour, and rhythm';
      case UniverseBranchType.era:
        return 'Tracks from the same musical epoch, decade, and cultural movement';
      case UniverseBranchType.unexpected:
        return 'Cross-genre kinships sharing hidden chord progressions or groove';
    }
  }

  IconData get icon {
    switch (this) {
      case UniverseBranchType.emotion:
        return Icons.favorite_rounded;
      case UniverseBranchType.atmosphere:
        return Icons.cloud_rounded;
      case UniverseBranchType.sound:
        return Icons.graphic_eq_rounded;
      case UniverseBranchType.era:
        return Icons.history_rounded;
      case UniverseBranchType.unexpected:
        return Icons.shuffle_rounded;
    }
  }

  Color get defaultColor {
    switch (this) {
      case UniverseBranchType.emotion:
        return const Color(0xFFFF5252); // Radiant Crimson / Pink
      case UniverseBranchType.atmosphere:
        return const Color(0xFF00E5FF); // Electric Cyan
      case UniverseBranchType.sound:
        return const Color(0xFF76FF03); // Neon Lime
      case UniverseBranchType.era:
        return const Color(0xFFFFD700); // Warm Gold
      case UniverseBranchType.unexpected:
        return const Color(0xFFE040FB); // Vivid Purple / Magenta
    }
  }
}

/// A node within the visual universe graph
@immutable
class UniverseNode {
  final Track track;
  final UniverseBranchType branchType;
  final String connectionReason;
  final double similarityScore; // 0.0 to 1.0
  final bool isObscure; // Flags indie / undiscovered gems
  final String decade; // e.g. "80s", "90s", "00s", "10s", "20s"
  final String mood; // e.g. "Melancholic", "Euphoric", "Chill", "Energetic", "Nostalgic"
  final String genre;
  final double angle; // Polar coordinate angle in radians
  final double distance; // Polar coordinate distance from center
  final double radius; // Radius of node circle in pixels

  const UniverseNode({
    required this.track,
    required this.branchType,
    required this.connectionReason,
    required this.similarityScore,
    this.isObscure = false,
    required this.decade,
    required this.mood,
    required this.genre,
    required this.angle,
    required this.distance,
    this.radius = 28.0,
  });

  /// Computes cartesian offset from polar coordinates
  Offset getOffset(Offset center) {
    return Offset(
      center.dx + distance * math.cos(angle),
      center.dy + distance * math.sin(angle),
    );
  }
}

/// A complete multi-dimensional musical universe for a given seed track
@immutable
class MusicalUniverse {
  final Track centerTrack;
  final List<UniverseNode> nodes;
  final DateTime generatedAt;

  const MusicalUniverse({
    required this.centerTrack,
    required this.nodes,
    required this.generatedAt,
  });

  /// Group nodes by their respective connection branch
  Map<UniverseBranchType, List<UniverseNode>> get branches {
    final map = <UniverseBranchType, List<UniverseNode>>{
      for (final type in UniverseBranchType.values) type: [],
    };
    for (final node in nodes) {
      map[node.branchType]?.add(node);
    }
    return map;
  }

  /// All undiscovered / indie artist nodes
  List<UniverseNode> get obscureNodes => nodes.where((n) => n.isObscure).toList();

  /// Available distinct moods across all connected nodes
  List<String> get availableMoods =>
      nodes.map((n) => n.mood).toSet().toList()..sort();

  /// Available distinct genres across all connected nodes
  List<String> get availableGenres =>
      nodes.map((n) => n.genre).toSet().toList()..sort();

  /// Available distinct decades across all connected nodes
  List<String> get availableDecades =>
      nodes.map((n) => n.decade).toSet().toList()..sort();

  /// Filter nodes by active criteria
  List<UniverseNode> filter({
    String? mood,
    String? genre,
    String? decade,
    bool obscureOnly = false,
  }) {
    return nodes.where((node) {
      if (obscureOnly && !node.isObscure) return false;
      if (mood != null && mood.isNotEmpty && node.mood.toLowerCase() != mood.toLowerCase()) return false;
      if (genre != null && genre.isNotEmpty && node.genre.toLowerCase() != genre.toLowerCase()) return false;
      if (decade != null && decade.isNotEmpty && node.decade.toLowerCase() != decade.toLowerCase()) return false;
      return true;
    }).toList();
  }
}
