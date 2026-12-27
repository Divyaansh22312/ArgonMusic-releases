import 'package:flutter/material.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_typography.dart';

/// Guitar chord definition holding 6 string fret numbers (-1 = muted/x, 0 = open, 1..n = fret).
class GuitarChordDefinition {
  final String name;
  final List<int> frets; // 6 strings: [E, A, D, G, B, e]
  final int baseFret; // First fret displayed (default 1)
  final List<int>? fingers; // Finger numbers (1=index, 2=middle, 3=ring, 4=pinky)

  const GuitarChordDefinition({
    required this.name,
    required this.frets,
    this.baseFret = 1,
    this.fingers,
  });
}

/// Comprehensive helper for guitar chords, transposition, and fretboard visualization.
class LyricChordsHelper {
  static const List<String> chromaticSharps = [
    'C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'
  ];

  static const List<String> chromaticFlats = [
    'C', 'Db', 'D', 'Eb', 'E', 'F', 'Gb', 'G', 'Ab', 'A', 'Bb', 'B'
  ];

  static const Map<String, GuitarChordDefinition> chordDictionary = {
    // Major
    'C': GuitarChordDefinition(name: 'C', frets: [-1, 3, 2, 0, 1, 0], fingers: [0, 3, 2, 0, 1, 0]),
    'C#': GuitarChordDefinition(name: 'C#', frets: [-1, 4, 6, 6, 6, 4], baseFret: 4),
    'Db': GuitarChordDefinition(name: 'Db', frets: [-1, 4, 6, 6, 6, 4], baseFret: 4),
    'D': GuitarChordDefinition(name: 'D', frets: [-1, -1, 0, 2, 3, 2], fingers: [0, 0, 0, 1, 3, 2]),
    'D#': GuitarChordDefinition(name: 'D#', frets: [-1, 6, 8, 8, 8, 6], baseFret: 6),
    'Eb': GuitarChordDefinition(name: 'Eb', frets: [-1, 6, 8, 8, 8, 6], baseFret: 6),
    'E': GuitarChordDefinition(name: 'E', frets: [0, 2, 2, 1, 0, 0], fingers: [0, 2, 3, 1, 0, 0]),
    'F': GuitarChordDefinition(name: 'F', frets: [1, 3, 3, 2, 1, 1], fingers: [1, 3, 4, 2, 1, 1]),
    'F#': GuitarChordDefinition(name: 'F#', frets: [2, 4, 4, 3, 2, 2], baseFret: 2),
    'Gb': GuitarChordDefinition(name: 'Gb', frets: [2, 4, 4, 3, 2, 2], baseFret: 2),
    'G': GuitarChordDefinition(name: 'G', frets: [3, 2, 0, 0, 0, 3], fingers: [2, 1, 0, 0, 0, 3]),
    'G#': GuitarChordDefinition(name: 'G#', frets: [4, 6, 6, 5, 4, 4], baseFret: 4),
    'Ab': GuitarChordDefinition(name: 'Ab', frets: [4, 6, 6, 5, 4, 4], baseFret: 4),
    'A': GuitarChordDefinition(name: 'A', frets: [-1, 0, 2, 2, 2, 0], fingers: [0, 0, 1, 2, 3, 0]),
    'A#': GuitarChordDefinition(name: 'A#', frets: [-1, 1, 3, 3, 3, 1]),
    'Bb': GuitarChordDefinition(name: 'Bb', frets: [-1, 1, 3, 3, 3, 1]),
    'B': GuitarChordDefinition(name: 'B', frets: [-1, 2, 4, 4, 4, 2], baseFret: 2),

    // Minor
    'Am': GuitarChordDefinition(name: 'Am', frets: [-1, 0, 2, 2, 1, 0], fingers: [0, 0, 2, 3, 1, 0]),
    'A#m': GuitarChordDefinition(name: 'A#m', frets: [-1, 1, 3, 3, 2, 1]),
    'Bbm': GuitarChordDefinition(name: 'Bbm', frets: [-1, 1, 3, 3, 2, 1]),
    'Bm': GuitarChordDefinition(name: 'Bm', frets: [-1, 2, 4, 4, 3, 2], baseFret: 2),
    'Cm': GuitarChordDefinition(name: 'Cm', frets: [-1, 3, 5, 5, 4, 3], baseFret: 3),
    'C#m': GuitarChordDefinition(name: 'C#m', frets: [-1, 4, 6, 6, 5, 4], baseFret: 4),
    'Dbm': GuitarChordDefinition(name: 'Dbm', frets: [-1, 4, 6, 6, 5, 4], baseFret: 4),
    'Dm': GuitarChordDefinition(name: 'Dm', frets: [-1, -1, 0, 2, 3, 1], fingers: [0, 0, 0, 2, 3, 1]),
    'D#m': GuitarChordDefinition(name: 'D#m', frets: [-1, 6, 8, 8, 7, 6], baseFret: 6),
    'Ebm': GuitarChordDefinition(name: 'Ebm', frets: [-1, 6, 8, 8, 7, 6], baseFret: 6),
    'Em': GuitarChordDefinition(name: 'Em', frets: [0, 2, 2, 0, 0, 0], fingers: [0, 1, 2, 0, 0, 0]),
    'Fm': GuitarChordDefinition(name: 'Fm', frets: [1, 3, 3, 1, 1, 1]),
    'F#m': GuitarChordDefinition(name: 'F#m', frets: [2, 4, 4, 2, 2, 2], baseFret: 2),
    'Gbm': GuitarChordDefinition(name: 'Gbm', frets: [2, 4, 4, 2, 2, 2], baseFret: 2),
    'Gm': GuitarChordDefinition(name: 'Gm', frets: [3, 5, 5, 3, 3, 3], baseFret: 3),
    'G#m': GuitarChordDefinition(name: 'G#m', frets: [4, 6, 6, 4, 4, 4], baseFret: 4),
    'Abm': GuitarChordDefinition(name: 'Abm', frets: [4, 6, 6, 4, 4, 4], baseFret: 4),

    // Dominant 7th & Minor 7th
    'C7': GuitarChordDefinition(name: 'C7', frets: [-1, 3, 2, 3, 1, 0]),
    'D7': GuitarChordDefinition(name: 'D7', frets: [-1, -1, 0, 2, 1, 2]),
    'E7': GuitarChordDefinition(name: 'E7', frets: [0, 2, 0, 1, 0, 0]),
    'G7': GuitarChordDefinition(name: 'G7', frets: [3, 2, 0, 0, 0, 1]),
    'A7': GuitarChordDefinition(name: 'A7', frets: [-1, 0, 2, 0, 2, 0]),
    'B7': GuitarChordDefinition(name: 'B7', frets: [-1, 2, 1, 2, 0, 2]),
    'Am7': GuitarChordDefinition(name: 'Am7', frets: [-1, 0, 2, 0, 1, 0]),
    'Em7': GuitarChordDefinition(name: 'Em7', frets: [0, 2, 0, 0, 0, 0]),
    'Dm7': GuitarChordDefinition(name: 'Dm7', frets: [-1, -1, 0, 2, 1, 1]),

    // Major 7th & Suspended
    'Cmaj7': GuitarChordDefinition(name: 'Cmaj7', frets: [-1, 3, 2, 0, 0, 0]),
    'Fmaj7': GuitarChordDefinition(name: 'Fmaj7', frets: [-1, -1, 3, 2, 1, 0]),
    'Gmaj7': GuitarChordDefinition(name: 'Gmaj7', frets: [3, 2, 0, 0, 0, 2]),
    'Asus4': GuitarChordDefinition(name: 'Asus4', frets: [-1, 0, 2, 2, 3, 0]),
    'Dsus4': GuitarChordDefinition(name: 'Dsus4', frets: [-1, -1, 0, 2, 3, 3]),
    'Esus4': GuitarChordDefinition(name: 'Esus4', frets: [0, 2, 2, 2, 0, 0]),
  };

  /// Transpose a chord name by [semitones] (-11 to +11).
  static String transpose(String chord, int semitones) {
    if (semitones == 0 || chord.isEmpty) return chord;

    // Separate root note from quality (m, 7, maj7, etc.)
    String root = '';
    String suffix = '';

    if (chord.length >= 2 && (chord[1] == '#' || chord[1] == 'b')) {
      root = chord.substring(0, 2);
      suffix = chord.substring(2);
    } else {
      root = chord.substring(0, 1);
      suffix = chord.substring(1);
    }

    int idx = chromaticSharps.indexOf(root);
    bool useFlats = false;
    if (idx < 0) {
      idx = chromaticFlats.indexOf(root);
      useFlats = true;
    }
    if (idx < 0) return chord; // Unknown root, return as is

    int newIdx = (idx + semitones) % 12;
    if (newIdx < 0) newIdx += 12;

    final newRoot = useFlats ? chromaticFlats[newIdx] : chromaticSharps[newIdx];
    return '$newRoot$suffix';
  }

  /// Get guitar chord definition for a given chord name.
  static GuitarChordDefinition getChord(String name) {
    if (chordDictionary.containsKey(name)) {
      return chordDictionary[name]!;
    }
    // Fallback: try root only
    final root = name.length >= 2 && (name[1] == '#' || name[1] == 'b')
        ? name.substring(0, 2)
        : (name.isNotEmpty ? name.substring(0, 1) : 'C');
    return chordDictionary[root] ?? chordDictionary['C']!;
  }

  /// Extracts or deterministically generates chords for a lyric line.
  static List<String> getChordsForLine(String lineText, int lineIndex, {int transposeDelta = 0}) {
    // 1. Check for bracketed chords in the text like [Am], [C], [G]
    final regex = RegExp(r'\[([A-G][b#]?[a-zA-Z0-9]*)\]');
    final matches = regex.allMatches(lineText);
    if (matches.isNotEmpty) {
      return matches
          .map((m) => transpose(m.group(1)!, transposeDelta))
          .toList();
    }

    // 2. Deterministic chord progressions based on line index
    // Standard pop/rock harmonic cycles (I - V - vi - IV, etc.)
    const progressions = [
      ['Am', 'F'],
      ['C', 'G'],
      ['Em', 'D'],
      ['F', 'G'],
      ['C', 'Am'],
      ['Dm', 'G7'],
      ['G', 'C'],
      ['Am', 'Em'],
    ];

    final cycle = progressions[lineIndex % progressions.length];
    return cycle.map((ch) => transpose(ch, transposeDelta)).toList();
  }
}

/// Custom painter rendering a clean, legible 6-string guitar fretboard diagram.
class GuitarFretboardPainter extends CustomPainter {
  final GuitarChordDefinition chord;
  final Color primaryColor;
  final Color fretboardColor;
  final Color stringColor;

  GuitarFretboardPainter({
    required this.chord,
    this.primaryColor = ArgonColors.accentIce,
    this.fretboardColor = const Color(0xFF24242A),
    this.stringColor = const Color(0xFF888899),
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    const numStrings = 6;
    const numFrets = 4;

    final topPadding = h * 0.18;
    final bottomPadding = h * 0.12;
    final sidePadding = w * 0.14;

    final gridW = w - (sidePadding * 2);
    final gridH = h - topPadding - bottomPadding;
    final stringSpacing = gridW / (numStrings - 1);
    final fretSpacing = gridH / numFrets;

    // Fretboard backing
    final fretboardRect = Rect.fromLTWH(sidePadding, topPadding, gridW, gridH);
    final bgPaint = Paint()
      ..color = fretboardColor
      ..style = PaintingStyle.fill;
    canvas.drawRRect(RRect.fromRectAndRadius(fretboardRect, const Radius.circular(4)), bgPaint);

    // Nut (if baseFret == 1, draw thick white/gold bar at top)
    final nutPaint = Paint()
      ..color = chord.baseFret == 1 ? Colors.white : Colors.white24
      ..strokeWidth = chord.baseFret == 1 ? 4.0 : 1.5;
    canvas.drawLine(
      Offset(sidePadding, topPadding),
      Offset(sidePadding + gridW, topPadding),
      nutPaint,
    );

    // Horizontal Frets
    final fretPaint = Paint()
      ..color = Colors.white24
      ..strokeWidth = 1.2;
    for (int i = 1; i <= numFrets; i++) {
      final y = topPadding + (i * fretSpacing);
      canvas.drawLine(Offset(sidePadding, y), Offset(sidePadding + gridW, y), fretPaint);
    }

    // Vertical Strings
    for (int i = 0; i < numStrings; i++) {
      final x = sidePadding + (i * stringSpacing);
      final sPaint = Paint()
        ..color = stringColor
        ..strokeWidth = 1.0 + (5 - i) * 0.35; // Thicker low strings
      canvas.drawLine(Offset(x, topPadding), Offset(x, topPadding + gridH), sPaint);
    }

    // Base Fret Label (if > 1)
    if (chord.baseFret > 1) {
      final tp = TextPainter(
        text: TextSpan(
          text: '${chord.baseFret}fr',
          style: const TextStyle(fontSize: 10, color: ArgonColors.accentIce, fontWeight: FontWeight.bold),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(4, topPadding + (fretSpacing * 0.3)));
    }

    // Finger Dots & Muted/Open indicators
    final dotPaint = Paint()
      ..color = primaryColor
      ..style = PaintingStyle.fill;
    final glowPaint = Paint()
      ..color = primaryColor.withValues(alpha: 0.35)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);

    for (int s = 0; s < numStrings; s++) {
      final fret = chord.frets[s];
      final x = sidePadding + (s * stringSpacing);

      if (fret == -1) {
        // Muted string (X)
        final tp = TextPainter(
          text: const TextSpan(
            text: '×',
            style: TextStyle(fontSize: 13, color: Colors.white54, fontWeight: FontWeight.bold),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x - tp.width / 2, topPadding - 18));
      } else if (fret == 0) {
        // Open string (O)
        final tp = TextPainter(
          text: const TextSpan(
            text: '○',
            style: TextStyle(fontSize: 11, color: ArgonColors.accentIce, fontWeight: FontWeight.bold),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x - tp.width / 2, topPadding - 18));
      } else {
        // Fretted note
        final relativeFret = fret - chord.baseFret + 1;
        if (relativeFret >= 1 && relativeFret <= numFrets) {
          final y = topPadding + (relativeFret * fretSpacing) - (fretSpacing * 0.5);
          canvas.drawCircle(Offset(x, y), 7.0, glowPaint);
          canvas.drawCircle(Offset(x, y), 5.5, dotPaint);

          // Finger number inside dot if available
          if (chord.fingers != null && chord.fingers![s] > 0) {
            final tp = TextPainter(
              text: TextSpan(
                text: '${chord.fingers![s]}',
                style: const TextStyle(fontSize: 8, color: Colors.black, fontWeight: FontWeight.bold),
              ),
              textDirection: TextDirection.ltr,
            )..layout();
            tp.paint(canvas, Offset(x - tp.width / 2, y - tp.height / 2));
          }
        }
      }
    }

    // String Names at bottom (E A D G B e)
    const stringNames = ['E', 'A', 'D', 'G', 'B', 'e'];
    for (int i = 0; i < numStrings; i++) {
      final x = sidePadding + (i * stringSpacing);
      final tp = TextPainter(
        text: TextSpan(
          text: stringNames[i],
          style: const TextStyle(fontSize: 9, color: Colors.white38, fontWeight: FontWeight.w600),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x - tp.width / 2, topPadding + gridH + 4));
    }
  }

  @override
  bool shouldRepaint(covariant GuitarFretboardPainter oldDelegate) {
    return oldDelegate.chord != chord || oldDelegate.primaryColor != primaryColor;
  }
}

/// Guitar chord popup dialog showing the fingering chart and transposition details.
void showGuitarChordDialog(BuildContext context, String chordName) {
  final chord = LyricChordsHelper.getChord(chordName);

  showDialog(
    context: context,
    builder: (dialogContext) {
      return Dialog(
        backgroundColor: const Color(0xFF16161B),
        shape: RoundedRectangleBorder(
          borderRadius: ArgonRadii.radiusLg,
          side: const BorderSide(color: Color(0xFF2E2E38)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.music_note_rounded, color: ArgonColors.accentIce, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        chordName,
                        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white54, size: 20),
                    onPressed: () => Navigator.of(dialogContext).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: 160,
                height: 190,
                child: CustomPaint(
                  painter: GuitarFretboardPainter(chord: chord),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  "Guitar Tuning: Standard (E A D G B e)",
                  style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.6)),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
