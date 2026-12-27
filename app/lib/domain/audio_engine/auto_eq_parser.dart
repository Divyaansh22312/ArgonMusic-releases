import 'auto_eq_models.dart';

/// Offline parser for AutoEQ profiles from Parametric text, GraphicEQ text, and CSV files.
class AutoEqParser {
  /// Parses EqualizerAPO / Peace parametric EQ export text.
  /// Example:
  /// Preamp: -6.2 dB
  /// Filter 1: ON PK Fc 32 Hz Gain 4.5 dB Q 1.41
  /// Filter 2: ON LSC Fc 105 Hz Gain 5.5 dB Q 0.71
  /// Filter 3: ON HSC Fc 10000 Hz Gain -2.0 dB Q 0.71
  static AutoEqProfile parseParametricText(
    String text, {
    String headphoneModel = 'Custom Headphone',
    String brand = 'Custom',
    AutoEqTargetCurve targetCurve = AutoEqTargetCurve.harmanOverEar2019,
  }) {
    double preampDb = 0.0;
    final bands = <ParametricBand>[];

    final lines = text.split(RegExp(r'\r?\n'));
    final preampRegex = RegExp(r'Preamp:\s*([+-]?\d+(?:\.\d+)?)\s*dB', caseSensitive: false);
    final filterRegex = RegExp(
      r'Filter\s+\d+:\s*(ON|OFF)\s+([A-Za-z]+)\s+Fc\s+(\d+(?:\.\d+)?)\s*Hz\s+Gain\s+([+-]?\d+(?:\.\d+)?)\s*dB\s+Q\s+(\d+(?:\.\d+)?)',
      caseSensitive: false,
    );

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;

      final preampMatch = preampRegex.firstMatch(line);
      if (preampMatch != null) {
        preampDb = double.tryParse(preampMatch.group(1) ?? '0.0') ?? 0.0;
        continue;
      }

      final filterMatch = filterRegex.firstMatch(line);
      if (filterMatch != null) {
        final isOn = (filterMatch.group(1) ?? 'ON').toUpperCase() == 'ON';
        final typeStr = filterMatch.group(2) ?? 'PK';
        final freq = double.tryParse(filterMatch.group(3) ?? '1000') ?? 1000.0;
        final gain = double.tryParse(filterMatch.group(4) ?? '0') ?? 0.0;
        final q = double.tryParse(filterMatch.group(5) ?? '1.41') ?? 1.41;

        bands.add(ParametricBand(
          frequency: freq,
          gainDb: gain,
          q: q,
          type: EqFilterType.fromCode(typeStr),
          isEnabled: isOn,
        ));
      }
    }

    return AutoEqProfile(
      id: 'param_${DateTime.now().millisecondsSinceEpoch}',
      headphoneModel: headphoneModel,
      brand: brand,
      targetCurve: targetCurve,
      source: AutoEqProfileSource.parametricText,
      preampDb: preampDb,
      parametricBands: bands,
      rawText: text,
      isEnabled: true,
    );
  }

  /// Parses GraphicEQ format (e.g. EqualizerAPO GraphicEQ: 20 0.5; 25 1.2; ...).
  static AutoEqProfile parseGraphicEqText(
    String text, {
    String headphoneModel = 'Custom GraphicEQ',
    String brand = 'Custom',
    AutoEqTargetCurve targetCurve = AutoEqTargetCurve.harmanOverEar2019,
  }) {
    final points = <GraphicEqPoint>[];
    String cleanText = text;
    if (cleanText.toUpperCase().contains('GRAPHICEQ:')) {
      final idx = cleanText.toUpperCase().indexOf('GRAPHICEQ:');
      cleanText = cleanText.substring(idx + 10);
    }

    final pairs = cleanText.split(RegExp(r'[;\n]'));
    for (final pair in pairs) {
      final trimmed = pair.trim();
      if (trimmed.isEmpty) continue;
      final parts = trimmed.split(RegExp(r'\s+'));
      if (parts.length >= 2) {
        final freq = double.tryParse(parts[0]);
        final gain = double.tryParse(parts[1]);
        if (freq != null && gain != null) {
          points.add(GraphicEqPoint(frequency: freq, gainDb: gain));
        }
      }
    }

    return AutoEqProfile(
      id: 'graphic_${DateTime.now().millisecondsSinceEpoch}',
      headphoneModel: headphoneModel,
      brand: brand,
      targetCurve: targetCurve,
      source: AutoEqProfileSource.graphicEqText,
      graphicPoints: points,
      rawText: text,
      isEnabled: true,
    );
  }

  /// Parses frequency response measurement CSV (e.g. frequency,raw,error,target,deviation).
  static AutoEqProfile parseMeasurementCsv(
    String csvContent, {
    String headphoneModel = 'Measured CSV',
    String brand = 'Custom',
    AutoEqTargetCurve targetCurve = AutoEqTargetCurve.harmanOverEar2019,
  }) {
    final points = <GraphicEqPoint>[];
    final lines = csvContent.split(RegExp(r'\r?\n'));
    if (lines.isEmpty) {
      return AutoEqProfile(
        id: 'csv_${DateTime.now().millisecondsSinceEpoch}',
        headphoneModel: headphoneModel,
        brand: brand,
      );
    }

    int freqCol = 0;
    int gainCol = 1;
    bool headerFound = false;

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final tokens = line.split(',');

      if (!headerFound) {
        final lowerTokens = tokens.map((t) => t.trim().toLowerCase()).toList();
        for (int c = 0; c < lowerTokens.length; c++) {
          if (lowerTokens[c].contains('freq')) freqCol = c;
          if (lowerTokens[c].contains('dev') ||
              lowerTokens[c].contains('error') ||
              lowerTokens[c].contains('gain') ||
              lowerTokens[c].contains('spl') ||
              lowerTokens[c].contains('target')) {
            gainCol = c;
          }
        }
        headerFound = true;
        continue;
      }

      if (tokens.length > freqCol && tokens.length > gainCol) {
        final f = double.tryParse(tokens[freqCol].trim());
        final g = double.tryParse(tokens[gainCol].trim());
        if (f != null && g != null) {
          points.add(GraphicEqPoint(frequency: f, gainDb: g));
        }
      }
    }

    return AutoEqProfile(
      id: 'csv_${DateTime.now().millisecondsSinceEpoch}',
      headphoneModel: headphoneModel,
      brand: brand,
      targetCurve: targetCurve,
      source: AutoEqProfileSource.measurementCsv,
      graphicPoints: points,
      rawText: csvContent,
      isEnabled: true,
    );
  }

  /// Automatically identifies format and parses into AutoEqProfile.
  static AutoEqProfile parseAuto(
    String content, {
    String headphoneModel = 'Imported Profile',
    String brand = 'Custom',
    AutoEqTargetCurve targetCurve = AutoEqTargetCurve.harmanOverEar2019,
  }) {
    final upper = content.toUpperCase();
    if (upper.contains('GRAPHICEQ:')) {
      return parseGraphicEqText(content,
          headphoneModel: headphoneModel, brand: brand, targetCurve: targetCurve);
    } else if (upper.contains('FILTER') || upper.contains('PREAMP:')) {
      return parseParametricText(content,
          headphoneModel: headphoneModel, brand: brand, targetCurve: targetCurve);
    } else if (content.contains(',') &&
        (upper.contains('FREQ') || RegExp(r'\d+\.?\d*,\s*-?\d+').hasMatch(content))) {
      return parseMeasurementCsv(content,
          headphoneModel: headphoneModel, brand: brand, targetCurve: targetCurve);
    }

    // Default fallback to parametric parser
    return parseParametricText(content,
        headphoneModel: headphoneModel, brand: brand, targetCurve: targetCurve);
  }
}
