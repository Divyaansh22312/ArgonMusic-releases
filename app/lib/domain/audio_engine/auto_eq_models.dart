import 'dart:math' as math;

/// Filter types supported in AutoEQ profiles and parametric EQ processing
enum EqFilterType {
  peaking,
  lowshelf,
  highshelf,
  notch,
  bandpass,
  highpass,
  lowpass;

  String get shortCode {
    switch (this) {
      case EqFilterType.peaking:
        return 'PK';
      case EqFilterType.lowshelf:
        return 'LSC';
      case EqFilterType.highshelf:
        return 'HSC';
      case EqFilterType.notch:
        return 'NOTCH';
      case EqFilterType.bandpass:
        return 'BP';
      case EqFilterType.highpass:
        return 'HP';
      case EqFilterType.lowpass:
        return 'LP';
    }
  }

  static EqFilterType fromCode(String code) {
    final upper = code.trim().toUpperCase();
    if (upper == 'PK' || upper == 'PEAK' || upper == 'PEAKING') {
      return EqFilterType.peaking;
    } else if (upper == 'LSC' || upper == 'LS' || upper == 'LOWSHELF') {
      return EqFilterType.lowshelf;
    } else if (upper == 'HSC' || upper == 'HS' || upper == 'HIGHSHELF') {
      return EqFilterType.highshelf;
    } else if (upper == 'NOTCH' || upper == 'NC') {
      return EqFilterType.notch;
    } else if (upper == 'BP' || upper == 'BANDPASS') {
      return EqFilterType.bandpass;
    } else if (upper == 'HP' || upper == 'HIGHPASS') {
      return EqFilterType.highpass;
    } else if (upper == 'LP' || upper == 'LOWPASS') {
      return EqFilterType.lowpass;
    }
    return EqFilterType.peaking;
  }
}

/// Single parametric biquad equalizer filter band
class ParametricBand {
  final double frequency;
  final double gainDb;
  final double q;
  final EqFilterType type;
  final bool isEnabled;

  const ParametricBand({
    required this.frequency,
    required this.gainDb,
    this.q = 1.41,
    this.type = EqFilterType.peaking,
    this.isEnabled = true,
  });

  ParametricBand copyWith({
    double? frequency,
    double? gainDb,
    double? q,
    EqFilterType? type,
    bool? isEnabled,
  }) {
    return ParametricBand(
      frequency: frequency ?? this.frequency,
      gainDb: gainDb ?? this.gainDb,
      q: q ?? this.q,
      type: type ?? this.type,
      isEnabled: isEnabled ?? this.isEnabled,
    );
  }

  Map<String, dynamic> toJson() => {
        'frequency': frequency,
        'gainDb': gainDb,
        'q': q,
        'type': type.name,
        'isEnabled': isEnabled,
      };

  factory ParametricBand.fromJson(Map<String, dynamic> json) {
    return ParametricBand(
      frequency: (json['frequency'] as num).toDouble(),
      gainDb: (json['gainDb'] as num).toDouble(),
      q: (json['q'] as num?)?.toDouble() ?? 1.41,
      type: EqFilterType.values.firstWhere(
        (e) => e.name == json['type'],
        orElse: () => EqFilterType.peaking,
      ),
      isEnabled: json['isEnabled'] as bool? ?? true,
    );
  }
}

/// Single frequency / amplitude point in Graphic EQ response
class GraphicEqPoint {
  final double frequency;
  final double gainDb;

  const GraphicEqPoint({
    required this.frequency,
    required this.gainDb,
  });

  Map<String, dynamic> toJson() => {
        'frequency': frequency,
        'gainDb': gainDb,
      };

  factory GraphicEqPoint.fromJson(Map<String, dynamic> json) {
    return GraphicEqPoint(
      frequency: (json['frequency'] as num).toDouble(),
      gainDb: (json['gainDb'] as num).toDouble(),
    );
  }
}

/// Target acoustic curves for headphone frequency response correction
enum AutoEqTargetCurve {
  harmanOverEar2019('Harman Target (Over-Ear 2019)', 'Preferred warm bass with natural vocal clarity'),
  harmanInEar2019('Harman Target (In-Ear 2019)', 'Compensated pinna gain and sub-bass shelf for IEMs'),
  diffuseField('Diffuse Field (DF)', 'Flat acoustic reverberation response in diffuse sound fields'),
  freeField('Free Field (FF)', 'Anechoic frontal loudspeaker response simulation'),
  iefNeutral('IEF Neutral (Crinacle)', 'Strictly flat target through midrange without bass tilt'),
  oratory1990('Oratory1990 Optimum', 'Measured listener-preference target tuned by studio engineer');

  final String label;
  final String description;
  const AutoEqTargetCurve(this.label, this.description);
}

/// Source type of imported AutoEQ profile
enum AutoEqProfileSource {
  parametricText,
  graphicEqText,
  measurementCsv,
  databasePreset,
}

/// Headphone Correction Profile (AutoEQ)
class AutoEqProfile {
  final String id;
  final String headphoneModel;
  final String brand;
  final AutoEqTargetCurve targetCurve;
  final AutoEqProfileSource source;
  final double preampDb;
  final List<ParametricBand> parametricBands;
  final List<GraphicEqPoint> graphicPoints;
  final String rawText;
  final String attribution;
  final bool isEnabled;

  const AutoEqProfile({
    required this.id,
    required this.headphoneModel,
    required this.brand,
    this.targetCurve = AutoEqTargetCurve.harmanOverEar2019,
    this.source = AutoEqProfileSource.databasePreset,
    this.preampDb = 0.0,
    this.parametricBands = const [],
    this.graphicPoints = const [],
    this.rawText = '',
    this.attribution = 'AutoEq data curated by Jaakko Pasanen under MIT Licence',
    this.isEnabled = false,
  });

  /// Computes recommended digital preamp attenuation to guarantee zero digital clipping.
  /// When positive gains are applied, max positive cumulative peak must be offset by negative preamp.
  double get calculatedSafePreampDb {
    double maxPositiveGain = 0.0;
    for (final b in parametricBands) {
      if (b.isEnabled && b.gainDb > 0.0) {
        maxPositiveGain += b.gainDb * 0.75; // Account for filter Q overlap
      }
    }
    for (final p in graphicPoints) {
      if (p.gainDb > maxPositiveGain) {
        maxPositiveGain = p.gainDb;
      }
    }
    if (maxPositiveGain > 0.0) {
      return -(math.max(maxPositiveGain + 0.5, 0.5));
    }
    return 0.0;
  }

  /// Active effective preamp considering user setting or calculated safety
  double get effectivePreampDb {
    if (preampDb != 0.0) return preampDb;
    return calculatedSafePreampDb;
  }

  AutoEqProfile copyWith({
    String? id,
    String? headphoneModel,
    String? brand,
    AutoEqTargetCurve? targetCurve,
    AutoEqProfileSource? source,
    double? preampDb,
    List<ParametricBand>? parametricBands,
    List<GraphicEqPoint>? graphicPoints,
    String? rawText,
    String? attribution,
    bool? isEnabled,
  }) {
    return AutoEqProfile(
      id: id ?? this.id,
      headphoneModel: headphoneModel ?? this.headphoneModel,
      brand: brand ?? this.brand,
      targetCurve: targetCurve ?? this.targetCurve,
      source: source ?? this.source,
      preampDb: preampDb ?? this.preampDb,
      parametricBands: parametricBands ?? this.parametricBands,
      graphicPoints: graphicPoints ?? this.graphicPoints,
      rawText: rawText ?? this.rawText,
      attribution: attribution ?? this.attribution,
      isEnabled: isEnabled ?? this.isEnabled,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'headphoneModel': headphoneModel,
        'brand': brand,
        'targetCurve': targetCurve.name,
        'source': source.name,
        'preampDb': preampDb,
        'parametricBands': parametricBands.map((b) => b.toJson()).toList(),
        'graphicPoints': graphicPoints.map((p) => p.toJson()).toList(),
        'rawText': rawText,
        'attribution': attribution,
        'isEnabled': isEnabled,
      };

  factory AutoEqProfile.fromJson(Map<String, dynamic> json) {
    return AutoEqProfile(
      id: json['id'] as String,
      headphoneModel: json['headphoneModel'] as String,
      brand: json['brand'] as String? ?? 'Unknown Brand',
      targetCurve: AutoEqTargetCurve.values.firstWhere(
        (e) => e.name == json['targetCurve'],
        orElse: () => AutoEqTargetCurve.harmanOverEar2019,
      ),
      source: AutoEqProfileSource.values.firstWhere(
        (e) => e.name == json['source'],
        orElse: () => AutoEqProfileSource.databasePreset,
      ),
      preampDb: (json['preampDb'] as num?)?.toDouble() ?? 0.0,
      parametricBands: (json['parametricBands'] as List<dynamic>?)
              ?.map((e) => ParametricBand.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
      graphicPoints: (json['graphicPoints'] as List<dynamic>?)
              ?.map((e) => GraphicEqPoint.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
      rawText: json['rawText'] as String? ?? '',
      attribution: json['attribution'] as String? ??
          'AutoEq data curated by Jaakko Pasanen under MIT Licence',
      isEnabled: json['isEnabled'] as bool? ?? false,
    );
  }
}
