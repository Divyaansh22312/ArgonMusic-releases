import 'dart:convert';

/// Immutable star node representing a genre, mood, or language in the Genre Universe Map.
class GenreUniverseNode {
  final String id;
  final String title;
  final String family;
  final int familyColorValue;
  final double x;
  final double y;
  final double popularity; // 0.2 .. 1.0
  final double userAffinity; // 0.0 .. 1.0
  final bool isTrending;
  final bool hasSongs;
  final bool hasAlbums;
  final bool hasPlaylists;
  final bool hasArtists;
  final String browseParams;
  final String? thumbnailUrl;

  const GenreUniverseNode({
    required this.id,
    required this.title,
    required this.family,
    required this.familyColorValue,
    required this.x,
    required this.y,
    this.popularity = 0.5,
    this.userAffinity = 0.0,
    this.isTrending = false,
    this.hasSongs = true,
    this.hasAlbums = true,
    this.hasPlaylists = true,
    this.hasArtists = true,
    this.browseParams = '',
    this.thumbnailUrl,
  });

  GenreUniverseNode copyWith({
    double? x,
    double? y,
    double? popularity,
    double? userAffinity,
    bool? isTrending,
    bool? hasSongs,
    bool? hasAlbums,
    bool? hasPlaylists,
    bool? hasArtists,
    String? browseParams,
    String? thumbnailUrl,
  }) {
    return GenreUniverseNode(
      id: id,
      title: title,
      family: family,
      familyColorValue: familyColorValue,
      x: x ?? this.x,
      y: y ?? this.y,
      popularity: popularity ?? this.popularity,
      userAffinity: userAffinity ?? this.userAffinity,
      isTrending: isTrending ?? this.isTrending,
      hasSongs: hasSongs ?? this.hasSongs,
      hasAlbums: hasAlbums ?? this.hasAlbums,
      hasPlaylists: hasPlaylists ?? this.hasPlaylists,
      hasArtists: hasArtists ?? this.hasArtists,
      browseParams: browseParams ?? this.browseParams,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'family': family,
        'familyColorValue': familyColorValue,
        'x': x,
        'y': y,
        'popularity': popularity,
        'userAffinity': userAffinity,
        'isTrending': isTrending,
        'hasSongs': hasSongs,
        'hasAlbums': hasAlbums,
        'hasPlaylists': hasPlaylists,
        'hasArtists': hasArtists,
        'browseParams': browseParams,
        'thumbnailUrl': thumbnailUrl,
      };

  factory GenreUniverseNode.fromJson(Map<String, dynamic> json) {
    return GenreUniverseNode(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      family: json['family']?.toString() ?? 'Pop',
      familyColorValue:
          (json['familyColorValue'] as num?)?.toInt() ?? 0xFFEC4899,
      x: (json['x'] as num?)?.toDouble() ?? 0.0,
      y: (json['y'] as num?)?.toDouble() ?? 0.0,
      popularity: (json['popularity'] as num?)?.toDouble() ?? 0.5,
      userAffinity: (json['userAffinity'] as num?)?.toDouble() ?? 0.0,
      isTrending: json['isTrending'] == true,
      hasSongs: json['hasSongs'] != false,
      hasAlbums: json['hasAlbums'] != false,
      hasPlaylists: json['hasPlaylists'] != false,
      hasArtists: json['hasArtists'] != false,
      browseParams: json['browseParams']?.toString() ?? '',
      thumbnailUrl: json['thumbnailUrl']?.toString(),
    );
  }
}

/// Constellation link between two sourced genres.
class GenreUniverseEdge {
  final String fromId;
  final String toId;
  final double weight;
  final String reason; // 'family' | 'related' | 'cooccurrence'

  const GenreUniverseEdge({
    required this.fromId,
    required this.toId,
    this.weight = 0.6,
    this.reason = 'related',
  });

  Map<String, dynamic> toJson() => {
        'fromId': fromId,
        'toId': toId,
        'weight': weight,
        'reason': reason,
      };

  factory GenreUniverseEdge.fromJson(Map<String, dynamic> json) {
    return GenreUniverseEdge(
      fromId: json['fromId']?.toString() ?? '',
      toId: json['toId']?.toString() ?? '',
      weight: (json['weight'] as num?)?.toDouble() ?? 0.6,
      reason: json['reason']?.toString() ?? 'related',
    );
  }
}

/// Complete genre constellation graph with precomputed coordinates.
class GenreUniverseGraph {
  final List<GenreUniverseNode> nodes;
  final List<GenreUniverseEdge> edges;
  final int generatedAtMs;
  final Map<String, GenreUniverseNode> nodeMap;

  GenreUniverseGraph({
    required this.nodes,
    required this.edges,
    required this.generatedAtMs,
  }) : nodeMap = {for (final n in nodes) n.id: n};

  String toJsonString() => jsonEncode({
        'generatedAtMs': generatedAtMs,
        'nodes': nodes.map((n) => n.toJson()).toList(),
        'edges': edges.map((e) => e.toJson()).toList(),
      });

  factory GenreUniverseGraph.fromJsonString(String raw) {
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final nodeList = (map['nodes'] as List? ?? const [])
        .whereType<Map>()
        .map((m) => GenreUniverseNode.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    final edgeList = (map['edges'] as List? ?? const [])
        .whereType<Map>()
        .map((m) => GenreUniverseEdge.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    return GenreUniverseGraph(
      nodes: nodeList,
      edges: edgeList,
      generatedAtMs: (map['generatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}
