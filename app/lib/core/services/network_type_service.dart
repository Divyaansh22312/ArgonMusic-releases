import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../settings/app_settings.dart';
import '../../domain/models/quality_tier.dart';

enum NetworkType {
  wifi,
  cellular,
  ethernet,
  unknown,
}

class NetworkTypeService {
  static final NetworkTypeService _instance = NetworkTypeService._internal();
  factory NetworkTypeService() => _instance;
  NetworkTypeService._internal();

  NetworkType _currentType = NetworkType.wifi;
  NetworkType get currentNetworkType => _currentType;

  /// Optional test hook to override network type detection in unit/widget tests
  NetworkType Function()? mockNetworkTypeChecker;

  /// Determines whether the active connection is Wi-Fi, Ethernet, or unmetered broadband.
  bool get isWifiOrBroadband =>
      _currentType == NetworkType.wifi || _currentType == NetworkType.ethernet;

  /// Detects the current network interface type with evidence logging.
  Future<NetworkType> detectNetworkType() async {
    if (mockNetworkTypeChecker != null) {
      _currentType = mockNetworkTypeChecker!();
      return _currentType;
    }

    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      _currentType = NetworkType.wifi;
      return _currentType;
    }

    try {
      final interfaces = await NetworkInterface.list();
      if (interfaces.isEmpty) {
        // Fallback: assume Wi-Fi / unmetered to avoid falsely downgrading user
        _currentType = NetworkType.wifi;
        return _currentType;
      }

      bool hasWifiOrEth = false;
      bool hasCellular = false;
      final names = <String>[];

      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        names.add(name);
        if (name.contains('wlan') ||
            name.contains('wi-fi') ||
            name.contains('wifi') ||
            name.contains('eth') ||
            name.contains('ethernet')) {
          hasWifiOrEth = true;
        } else if (name.contains('rmnet') ||
            name.contains('ccmni') ||
            name.contains('pdp') ||
            name.contains('cellular') ||
            name.contains('mobile')) {
          hasCellular = true;
        }
      }

      if (hasWifiOrEth) {
        _currentType = NetworkType.wifi;
      } else if (hasCellular) {
        _currentType = NetworkType.cellular;
      } else {
        // Default to Wi-Fi if interfaces cannot be determined
        _currentType = NetworkType.wifi;
      }

      debugPrint('[NetworkTypeService] Detected interfaces: ${names.join(", ")}, resolved=$_currentType');
      return _currentType;
    } catch (e) {
      debugPrint('[NetworkTypeService] Error detecting network interfaces: $e (defaulting to Wi-Fi)');
      _currentType = NetworkType.wifi;
      return _currentType;
    }
  }

  /// Returns the effective streaming audio quality tier based on current network and user preferences.
  /// User preferences ALWAYS win:
  /// - On Wi-Fi / broadband: AppSettings.wiFiQuality (default: High/Lossless)
  /// - On Mobile Data: AppSettings.cellularQuality (default: High)
  Future<AudioQualityTier> getEffectiveStreamingQuality({AppSettings? settings}) async {
    final s = settings ?? AppSettings();
    final netType = await detectNetworkType();

    if (netType == NetworkType.cellular) {
      return s.cellularQuality;
    }
    return s.wiFiQuality;
  }
}
