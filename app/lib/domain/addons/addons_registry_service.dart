import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/music_models.dart';
import '../providers/lossless_module_service.dart';

enum AddonKind {
  externalHandoff,
  losslessJsonModule,
}

class ArgonAddonDescriptor {
  final String id;
  final String name;
  final String category;
  final String description;
  final AddonKind kind;
  final String endpointOrTemplate;
  final bool enabled;
  final bool isBuiltIn;

  const ArgonAddonDescriptor({
    required this.id,
    required this.name,
    required this.category,
    required this.description,
    required this.kind,
    required this.endpointOrTemplate,
    this.enabled = false,
    this.isBuiltIn = true,
  });

  ArgonAddonDescriptor copyWith({
    String? name,
    String? category,
    String? description,
    AddonKind? kind,
    String? endpointOrTemplate,
    bool? enabled,
  }) =>
      ArgonAddonDescriptor(
        id: id,
        name: name ?? this.name,
        category: category ?? this.category,
        description: description ?? this.description,
        kind: kind ?? this.kind,
        endpointOrTemplate: endpointOrTemplate ?? this.endpointOrTemplate,
        enabled: enabled ?? this.enabled,
        isBuiltIn: isBuiltIn,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'description': description,
        'kind': kind.name,
        'endpointOrTemplate': endpointOrTemplate,
        'enabled': enabled,
        'isBuiltIn': isBuiltIn,
      };

  factory ArgonAddonDescriptor.fromJson(Map<String, dynamic> json) {
    final kindStr = json['kind']?.toString() ?? AddonKind.externalHandoff.name;
    final kind = AddonKind.values.firstWhere(
      (k) => k.name == kindStr,
      orElse: () => AddonKind.externalHandoff,
    );
    return ArgonAddonDescriptor(
      id: json['id']?.toString() ?? 'addon_${DateTime.now().millisecondsSinceEpoch}',
      name: json['name']?.toString() ?? 'Custom Addon',
      category: json['category']?.toString() ?? 'Catalog',
      description: json['description']?.toString() ?? 'Custom music service or catalog addon',
      kind: kind,
      endpointOrTemplate: json['endpointOrTemplate']?.toString() ?? '',
      enabled: json['enabled'] == true,
      isBuiltIn: json['isBuiltIn'] == true,
    );
  }
}

/// Manages modular catalog & music service addons (Amazon Music, Apple Music,
/// Spotify, Tidal, Bandcamp, SoundCloud, plus custom JSON lossless & catalog modules)
/// using official HTTPS handoffs and verified JSON modules without scraping or DRM bypass.
class AddonsRegistryService extends ChangeNotifier {
  static final AddonsRegistryService instance = AddonsRegistryService._internal();
  AddonsRegistryService._internal();

  static const MethodChannel _browserChannel = MethodChannel('com.argonmusic.app/updater');

  final List<ArgonAddonDescriptor> _addons = [
    const ArgonAddonDescriptor(
      id: 'amazon_music',
      name: 'Amazon Music',
      category: 'Music Service',
      description: 'Official HTTPS track & artist handoff to Amazon Music app or web player.',
      kind: AddonKind.externalHandoff,
      endpointOrTemplate: 'https://music.amazon.com/search/{query}',
      enabled: false,
      isBuiltIn: true,
    ),
    const ArgonAddonDescriptor(
      id: 'apple_music',
      name: 'Apple Music',
      category: 'Music Service',
      description: 'Official HTTPS track & album handoff to Apple Music.',
      kind: AddonKind.externalHandoff,
      endpointOrTemplate: 'https://music.apple.com/search?term={query}',
      enabled: false,
      isBuiltIn: true,
    ),
    const ArgonAddonDescriptor(
      id: 'spotify_handoff',
      name: 'Spotify',
      category: 'Music Service',
      description: 'Official HTTPS track & playlist handoff to Spotify.',
      kind: AddonKind.externalHandoff,
      endpointOrTemplate: 'https://open.spotify.com/search/{query}',
      enabled: false,
      isBuiltIn: true,
    ),
    const ArgonAddonDescriptor(
      id: 'tidal_handoff',
      name: 'Tidal HiFi',
      category: 'Music Service',
      description: 'Official HTTPS track & artist handoff to Tidal.',
      kind: AddonKind.externalHandoff,
      endpointOrTemplate: 'https://listen.tidal.com/search?q={query}',
      enabled: false,
      isBuiltIn: true,
    ),
    const ArgonAddonDescriptor(
      id: 'bandcamp_catalog',
      name: 'Bandcamp',
      category: 'Indie Catalog',
      description: 'Discover & support independent artists directly on Bandcamp.',
      kind: AddonKind.externalHandoff,
      endpointOrTemplate: 'https://bandcamp.com/search?q={query}',
      enabled: false,
      isBuiltIn: true,
    ),
    const ArgonAddonDescriptor(
      id: 'soundcloud_catalog',
      name: 'SoundCloud',
      category: 'Creator Catalog',
      description: 'Open remixes, DJ sets & creator tracks directly on SoundCloud.',
      kind: AddonKind.externalHandoff,
      endpointOrTemplate: 'https://soundcloud.com/search?q={query}',
      enabled: false,
      isBuiltIn: true,
    ),
    const ArgonAddonDescriptor(
      id: 'qobuz_handoff',
      name: 'Qobuz Hi-Res',
      category: 'Music Service',
      description: 'Official HTTPS search handoff to Qobuz Hi-Res catalog.',
      kind: AddonKind.externalHandoff,
      endpointOrTemplate: 'https://www.qobuz.com/us-en/search?q={query}',
      enabled: false,
      isBuiltIn: true,
    ),
  ];

  List<ArgonAddonDescriptor> get addons => List.unmodifiable(_addons);

  List<ArgonAddonDescriptor> get enabledHandoffAddons => _addons
      .where((a) => a.enabled && a.kind == AddonKind.externalHandoff && isSafeHttpsTemplate(a.endpointOrTemplate))
      .toList();

  static bool isPrivateLanHost(String host) {
    final h = host.toLowerCase();
    if (h == '127.0.0.1' || h == 'localhost' || h == '::1' || h.endsWith('.local')) {
      return true;
    }
    if (h.startsWith('10.') || h.startsWith('192.168.')) return true;
    final m = RegExp(r'^172\.(\d+)\.').firstMatch(h);
    if (m != null) {
      final second = int.tryParse(m.group(1) ?? '') ?? -1;
      if (second >= 16 && second <= 31) return true;
    }
    return false;
  }

  /// Normalizes user-typed addon URLs by auto-prepending https:// (or http:// for
  /// loopback / private LAN hosts) when the scheme was omitted.
  static String normalizeUserUrl(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (!trimmed.contains('://')) {
      final candidateHost = trimmed.split('/').first.split(':').first;
      final scheme = isPrivateLanHost(candidateHost) ? 'http' : 'https';
      trimmed = '$scheme://$trimmed';
    }
    return trimmed;
  }

  static bool isSafeHttpsTemplate(String raw) {
    final normalized = normalizeUserUrl(raw);
    if (normalized.isEmpty) return false;
    final clean = normalized.replaceAll('{query}', 'test');
    final uri = Uri.tryParse(clean);
    if (uri == null || uri.host.isEmpty) return false;
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    if (host == '169.254.169.254' || host.startsWith('169.254.')) return false;
    if (scheme == 'https') return true;
    if (scheme == 'http') {
      return isPrivateLanHost(host);
    }
    return false;
  }

  void loadFromJsonList(List<Map<String, dynamic>> raw) {
    if (raw.isEmpty) return;
    final incomingById = <String, ArgonAddonDescriptor>{};
    for (final map in raw) {
      final parsed = ArgonAddonDescriptor.fromJson(map);
      if (isSafeHttpsTemplate(parsed.endpointOrTemplate)) {
        incomingById[parsed.id] = parsed;
      }
    }

    // Merge built-in state + append user custom addons
    for (int i = 0; i < _addons.length; i++) {
      final saved = incomingById.remove(_addons[i].id);
      if (saved != null) {
        _addons[i] = _addons[i].copyWith(enabled: saved.enabled);
      }
    }
    _addons.removeWhere((a) => !a.isBuiltIn);
    _addons.addAll(incomingById.values.where((a) => !a.isBuiltIn));
    notifyListeners();
  }

  List<Map<String, dynamic>> toJsonList() => _addons.map((a) => a.toJson()).toList();

  void setAddonEnabled(String id, bool enabled) {
    for (int i = 0; i < _addons.length; i++) {
      if (_addons[i].id == id) {
        _addons[i] = _addons[i].copyWith(enabled: enabled);
        notifyListeners();
        return;
      }
    }
  }

  bool addCustomAddon({
    required String name,
    required String endpointOrTemplate,
    required AddonKind kind,
    String category = 'Custom Addon',
    String description = '',
    String? apiKey,
  }) {
    final trimmedUrl = normalizeUserUrl(endpointOrTemplate);
    if (!isSafeHttpsTemplate(trimmedUrl)) return false;

    final cleanName = name.trim().isEmpty
        ? (Uri.tryParse(trimmedUrl.replaceAll('{query}', 'test'))?.host ?? 'Custom Addon')
        : name.trim();

    if (kind == AddonKind.losslessJsonModule) {
      LosslessModuleService.instance.addModule(
        name: cleanName,
        baseUrl: trimmedUrl,
        apiKey: apiKey,
      );
      return true;
    }

    final template = trimmedUrl.contains('{query}')
        ? trimmedUrl
        : (trimmedUrl.contains('?') ? '$trimmedUrl&q={query}' : '$trimmedUrl?q={query}');

    // Avoid duplicate handoff addon for the same URL template
    final existingIdx = _addons.indexWhere(
      (a) => !a.isBuiltIn && a.endpointOrTemplate.toLowerCase() == template.toLowerCase(),
    );
    if (existingIdx != -1) {
      _addons[existingIdx] = _addons[existingIdx].copyWith(
        name: cleanName,
        category: category,
        description: description.trim().isEmpty ? _addons[existingIdx].description : description.trim(),
        enabled: true,
      );
      notifyListeners();
      return true;
    }

    _addons.add(
      ArgonAddonDescriptor(
        id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
        name: cleanName,
        category: category,
        description: description.trim().isEmpty ? 'Custom catalog handoff addon' : description.trim(),
        kind: AddonKind.externalHandoff,
        endpointOrTemplate: template,
        enabled: true,
        isBuiltIn: false,
      ),
    );
    notifyListeners();
    return true;
  }

  void removeCustomAddon(String id) {
    _addons.removeWhere((a) => a.id == id && !a.isBuiltIn);
    notifyListeners();
  }

  String buildSearchUrl(ArgonAddonDescriptor addon, Track track) {
    final query = Uri.encodeComponent('${track.title} ${track.artistName}'.trim());
    return addon.endpointOrTemplate.replaceAll('{query}', query);
  }

  Future<bool> openExternalHttpsUrl(String url) async {
    if (!isSafeHttpsTemplate(url)) return false;
    try {
      if (!kIsWeb && Platform.isWindows) {
        await Process.run('explorer.exe', [url]);
        return true;
      } else if (!kIsWeb && Platform.isAndroid) {
        await _browserChannel.invokeMethod('openBrowser', {'url': url});
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<bool> openTrackInAddon(ArgonAddonDescriptor addon, Track track) async {
    final url = buildSearchUrl(addon, track);
    return openExternalHttpsUrl(url);
  }
}
