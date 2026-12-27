import 'package:flutter/material.dart';
import '../models/music_models.dart';

/// Available criteria fields for rule-based Smart Playlists.
enum SmartRuleField {
  playCount,
  durationMs,
  isLossless,
  artist,
  title,
}

/// Comparison operators for smart rules.
enum SmartRuleOperator {
  greaterThan,
  lessThan,
  equals,
  notEquals,
  contains,
}

/// Individual rule evaluating a single condition on a Track.
class SmartRule {
  final SmartRuleField field;
  final SmartRuleOperator operator;
  final dynamic value;

  const SmartRule({
    required this.field,
    required this.operator,
    required this.value,
  });

  bool evaluate(Track track, {int playCount = 0}) {
    switch (field) {
      case SmartRuleField.playCount:
        final num target = (value is num) ? value : num.tryParse(value.toString()) ?? 0;
        return _compareNumbers(playCount, target);

      case SmartRuleField.durationMs:
        final num target = (value is num) ? value : num.tryParse(value.toString()) ?? 0;
        return _compareNumbers(track.durationMs, target);

      case SmartRuleField.isLossless:
        final bool target = value is bool ? value : (value.toString().toLowerCase() == 'true');
        final actual = track.isLossless;
        if (operator == SmartRuleOperator.equals) return actual == target;
        if (operator == SmartRuleOperator.notEquals) return actual != target;
        return actual == target;

      case SmartRuleField.artist:
        final String target = value.toString().toLowerCase();
        final actual = track.artistName.toLowerCase();
        return _compareStrings(actual, target);

      case SmartRuleField.title:
        final String target = value.toString().toLowerCase();
        final actual = track.title.toLowerCase();
        return _compareStrings(actual, target);
    }
  }

  bool _compareNumbers(num actual, num target) {
    switch (operator) {
      case SmartRuleOperator.greaterThan:
        return actual > target;
      case SmartRuleOperator.lessThan:
        return actual < target;
      case SmartRuleOperator.equals:
        return actual == target;
      case SmartRuleOperator.notEquals:
        return actual != target;
      case SmartRuleOperator.contains:
        return actual.toString().contains(target.toString());
    }
  }

  bool _compareStrings(String actual, String target) {
    switch (operator) {
      case SmartRuleOperator.contains:
        return actual.contains(target);
      case SmartRuleOperator.equals:
        return actual == target;
      case SmartRuleOperator.notEquals:
        return actual != target;
      case SmartRuleOperator.greaterThan:
        return actual.compareTo(target) > 0;
      case SmartRuleOperator.lessThan:
        return actual.compareTo(target) < 0;
    }
  }

  Map<String, dynamic> toJson() => {
    'field': field.name,
    'operator': operator.name,
    'value': value,
  };

  factory SmartRule.fromJson(Map<String, dynamic> json) {
    return SmartRule(
      field: SmartRuleField.values.firstWhere(
        (f) => f.name == json['field'],
        orElse: () => SmartRuleField.playCount,
      ),
      operator: SmartRuleOperator.values.firstWhere(
        (o) => o.name == json['operator'],
        orElse: () => SmartRuleOperator.equals,
      ),
      value: json['value'],
    );
  }
}

/// Definition of a Smart Playlist.
class SmartPlaylistDefinition {
  final String id;
  final String title;
  final String description;
  final int iconCode;
  final int colorValue;
  final List<SmartRule> rules;
  final bool matchAll;
  final int limit;
  final String sortBy; // 'playCount', 'durationDesc', 'durationAsc', 'title'

  const SmartPlaylistDefinition({
    required this.id,
    required this.title,
    required this.description,
    required this.iconCode,
    required this.colorValue,
    required this.rules,
    this.matchAll = true,
    this.limit = 50,
    this.sortBy = 'playCount',
  });

  Playlist toPlaylist({int trackCount = 0}) {
    return Playlist(
      id: 'smart_$id',
      title: title,
      description: description,
      trackCount: trackCount,
      sourceProviderId: 'smart',
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'iconCode': iconCode,
    'colorValue': colorValue,
    'rules': rules.map((r) => r.toJson()).toList(),
    'matchAll': matchAll,
    'limit': limit,
    'sortBy': sortBy,
  };

  factory SmartPlaylistDefinition.fromJson(Map<String, dynamic> json) {
    return SmartPlaylistDefinition(
      id: json['id'] as String,
      title: json['title'] as String,
      description: json['description'] as String? ?? '',
      iconCode: json['iconCode'] as int? ?? Icons.auto_awesome_rounded.codePoint,
      colorValue: json['colorValue'] as int? ?? 0xFF00E5FF,
      rules: (json['rules'] as List<dynamic>?)
              ?.map((r) => SmartRule.fromJson(r as Map<String, dynamic>))
              .toList() ??
          [],
      matchAll: json['matchAll'] as bool? ?? true,
      limit: json['limit'] as int? ?? 50,
      sortBy: json['sortBy'] as String? ?? 'playCount',
    );
  }

  // Built-in Smart Playlists
  static const SmartPlaylistDefinition heavyRotation = SmartPlaylistDefinition(
    id: 'heavy_rotation',
    title: 'Heavy Rotation',
    description: 'Your top 25 most played tracks calculated automatically by listen history',
    iconCode: 0xe51f, // Icons.repeat_rounded
    colorValue: 0xFFFF0055,
    rules: [
      SmartRule(field: SmartRuleField.playCount, operator: SmartRuleOperator.greaterThan, value: 0),
    ],
    sortBy: 'playCount',
    limit: 25,
  );

  static const SmartPlaylistDefinition losslessSanctuary = SmartPlaylistDefinition(
    id: 'lossless_sanctuary',
    title: 'Lossless Sanctuary',
    description: 'Audiophile tracks verified bit-perfect FLAC or studio lossless',
    iconCode: 0xe30a, // Icons.high_quality_rounded
    colorValue: 0xFF00F0FF,
    rules: [
      SmartRule(field: SmartRuleField.isLossless, operator: SmartRuleOperator.equals, value: true),
    ],
    sortBy: 'playCount',
    limit: 50,
  );

  static const SmartPlaylistDefinition longJams = SmartPlaylistDefinition(
    id: 'long_jams',
    title: 'Long Jams & Live Cuts',
    description: 'Extended tracks and concert recordings over 5 minutes in duration',
    iconCode: 0xe62e, // Icons.timer_rounded
    colorValue: 0xFF7928CA,
    rules: [
      SmartRule(field: SmartRuleField.durationMs, operator: SmartRuleOperator.greaterThan, value: 300000),
    ],
    sortBy: 'durationDesc',
    limit: 40,
  );

  static const SmartPlaylistDefinition quickBangers = SmartPlaylistDefinition(
    id: 'quick_bangers',
    title: 'Quick Bangers',
    description: 'High-energy short tracks under 3 minutes for rapid transitions',
    iconCode: 0xe113, // Icons.bolt_rounded
    colorValue: 0xFFFCEE09,
    rules: [
      SmartRule(field: SmartRuleField.durationMs, operator: SmartRuleOperator.lessThan, value: 180000),
    ],
    sortBy: 'playCount',
    limit: 40,
  );

  static const List<SmartPlaylistDefinition> builtInDefinitions = [
    heavyRotation,
    losslessSanctuary,
    longJams,
    quickBangers,
  ];
}

/// Evaluation engine for filtering and ranking tracks dynamically.
class SmartPlaylistEngine {
  static List<Track> evaluate({
    required List<Track> tracks,
    required SmartPlaylistDefinition definition,
    Map<String, int> playCounts = const {},
  }) {
    if (tracks.isEmpty) return [];

    final filtered = tracks.where((track) {
      if (definition.rules.isEmpty) return true;
      final count = playCounts[track.id] ?? 0;

      if (definition.matchAll) {
        return definition.rules.every((r) => r.evaluate(track, playCount: count));
      } else {
        return definition.rules.any((r) => r.evaluate(track, playCount: count));
      }
    }).toList();

    // Sort
    switch (definition.sortBy) {
      case 'playCount':
        filtered.sort((a, b) {
          final countA = playCounts[a.id] ?? 0;
          final countB = playCounts[b.id] ?? 0;
          return countB.compareTo(countA);
        });
        break;
      case 'durationDesc':
        filtered.sort((a, b) => b.durationMs.compareTo(a.durationMs));
        break;
      case 'durationAsc':
        filtered.sort((a, b) => a.durationMs.compareTo(b.durationMs));
        break;
      case 'title':
        filtered.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        break;
    }

    if (filtered.length > definition.limit) {
      return filtered.sublist(0, definition.limit);
    }
    return filtered;
  }
}
