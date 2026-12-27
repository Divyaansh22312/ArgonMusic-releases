class LyricWord {
  final String text;
  final int startMs;
  final int durationMs;

  const LyricWord({
    required this.text,
    required this.startMs,
    required this.durationMs,
  });

  int get endMs => startMs + durationMs;

  Map<String, dynamic> toJson() => {
        'text': text,
        'startMs': startMs,
        'durationMs': durationMs,
      };

  factory LyricWord.fromJson(Map<String, dynamic> json) => LyricWord(
        text: json['text'] as String,
        startMs: json['startMs'] as int,
        durationMs: json['durationMs'] as int? ?? 0,
      );
}

class LyricLine {
  final int startMs;
  final String text;
  final List<LyricWord> words;
  final int durationMs;
  final bool isInstrumentalBreak;
  final String? translation;
  final String? romanization;

  const LyricLine({
    required this.startMs,
    required this.text,
    this.words = const [],
    this.durationMs = 0,
    this.isInstrumentalBreak = false,
    this.translation,
    this.romanization,
  });

  bool get hasWordSync => words.isNotEmpty;
  int get endMs => startMs + durationMs;

  LyricLine copyWith({
    int? startMs,
    String? text,
    List<LyricWord>? words,
    int? durationMs,
    bool? isInstrumentalBreak,
    String? translation,
    String? romanization,
  }) {
    return LyricLine(
      startMs: startMs ?? this.startMs,
      text: text ?? this.text,
      words: words ?? this.words,
      durationMs: durationMs ?? this.durationMs,
      isInstrumentalBreak: isInstrumentalBreak ?? this.isInstrumentalBreak,
      translation: translation ?? this.translation,
      romanization: romanization ?? this.romanization,
    );
  }

  Map<String, dynamic> toJson() => {
        'startMs': startMs,
        'text': text,
        'words': words.map((w) => w.toJson()).toList(),
        'durationMs': durationMs,
        'isInstrumentalBreak': isInstrumentalBreak,
        'translation': translation,
        'romanization': romanization,
      };

  factory LyricLine.fromJson(Map<String, dynamic> json) => LyricLine(
        startMs: json['startMs'] as int,
        text: json['text'] as String,
        words: (json['words'] as List<dynamic>?)
                ?.map((w) => LyricWord.fromJson(w as Map<String, dynamic>))
                .toList() ??
            const [],
        durationMs: json['durationMs'] as int? ?? 0,
        isInstrumentalBreak: json['isInstrumentalBreak'] as bool? ?? false,
        translation: json['translation'] as String?,
        romanization: json['romanization'] as String?,
      );
}

class LyricsData {
  final String trackId;
  final String source;
  final bool isSynced;
  final bool isWordSynced;
  final bool isInstrumental;
  final List<LyricLine> lines;
  final String? plainText;

  const LyricsData({
    required this.trackId,
    required this.source,
    this.isSynced = false,
    this.isWordSynced = false,
    this.isInstrumental = false,
    this.lines = const [],
    this.plainText,
  });

  static const LyricsData empty = LyricsData(
    trackId: '',
    source: 'None',
    isSynced: false,
    lines: [],
  );

  bool get isEmpty => lines.isEmpty && (plainText == null || plainText!.trim().isEmpty);
  bool get isNotEmpty => !isEmpty;

  /// Fast binary search (O(log N)) to find the currently active lyric line index.
  /// Returns -1 if before the first line, or the index of the line.
  int findActiveLineIndex(int positionMs, {int offsetMs = 0}) {
    if (lines.isEmpty) return -1;
    final adjustedMs = positionMs + offsetMs;

    // If before first line
    if (adjustedMs < lines.first.startMs) return -1;

    // Binary search
    int low = 0;
    int high = lines.length - 1;
    int result = 0;

    while (low <= high) {
      final mid = (low + high) ~/ 2;
      if (lines[mid].startMs <= adjustedMs) {
        result = mid;
        low = mid + 1; // Try to find a later line that also started
      } else {
        high = mid - 1;
      }
    }

    return result;
  }
}
