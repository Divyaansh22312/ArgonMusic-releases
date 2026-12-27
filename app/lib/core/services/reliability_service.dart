import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';

class ReliabilityService {
  static final ReliabilityService _instance = ReliabilityService._internal();
  factory ReliabilityService() => _instance;
  ReliabilityService._internal();

  final ValueNotifier<bool> isOnlineNotifier = ValueNotifier<bool>(true);
  bool get isOnline => isOnlineNotifier.value;

  Timer? _connectivityPollTimer;
  bool _isChecking = false;

  void startMonitoring({Duration interval = const Duration(seconds: 10)}) {
    _connectivityPollTimer?.cancel();
    _checkConnectivity();
    _connectivityPollTimer = Timer.periodic(interval, (_) => _checkConnectivity());
  }

  void stopMonitoring() {
    _connectivityPollTimer?.cancel();
    _connectivityPollTimer = null;
  }

  Future<bool> _checkConnectivity() async {
    if (_isChecking) return isOnline;
    _isChecking = true;

    try {
      final res = await InternetAddress.lookup('dns.google')
          .timeout(const Duration(seconds: 3));
      final online = res.isNotEmpty && res[0].rawAddress.isNotEmpty;
      if (isOnlineNotifier.value != online) {
        isOnlineNotifier.value = online;
        debugPrint('[ReliabilityService] Network status changed: isOnline=$online');
      }
      return online;
    } catch (_) {
      if (isOnlineNotifier.value != false) {
        isOnlineNotifier.value = false;
        debugPrint('[ReliabilityService] Network status changed: isOnline=false');
      }
      return false;
    } finally {
      _isChecking = false;
    }
  }

  void setOnlineForTesting(bool online) {
    isOnlineNotifier.value = online;
  }
}
