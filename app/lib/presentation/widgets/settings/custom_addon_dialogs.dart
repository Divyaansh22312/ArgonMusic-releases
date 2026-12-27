import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../domain/addons/addons_registry_service.dart';
import '../../../domain/providers/lossless_module_service.dart';

/// Clean dialog for adding custom Lossless JSON/Manifest addons, Subsonic/Navidrome
/// personal FLAC servers, or Music Service/Catalog handoff addons.
/// Owns all TextEditingControllers in State so disposal never races with route close.
class AddCustomAddonDialog extends StatefulWidget {
  final String initialMode;
  final VoidCallback onSaved;

  const AddCustomAddonDialog({
    super.key,
    this.initialMode = 'lossless_json',
    required this.onSaved,
  });

  static Future<void> show(
    BuildContext context, {
    String initialMode = 'lossless_json',
    required VoidCallback onSaved,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => AddCustomAddonDialog(
        initialMode: initialMode,
        onSaved: onSaved,
      ),
    );
  }

  @override
  State<AddCustomAddonDialog> createState() => _AddCustomAddonDialogState();
}

class _AddCustomAddonDialogState extends State<AddCustomAddonDialog> {
  final _nameCtrl = TextEditingController();
  final _urlCtrl = TextEditingController();
  final _apiKeyCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  late String _selectedMode;
  String? _errorMsg;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _selectedMode = widget.initialMode;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _apiKeyCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final rawUrl = _urlCtrl.text.trim();
    if (rawUrl.isEmpty) {
      setState(() => _errorMsg = 'Please enter an addon URL.');
      return;
    }
    final settings = AppSettings();
    final messenger = ScaffoldMessenger.maybeOf(context);

    if (_selectedMode == 'lossless_json') {
      if (!LosslessModuleService.isAllowedEndpointUrl(rawUrl)) {
        setState(
          () => _errorMsg =
              'Enter a valid HTTPS or local LAN URL (e.g. https://... or http://192.168.x.x).',
        );
        return;
      }
      setState(() {
        _busy = true;
        _errorMsg = null;
      });
      final installed = await LosslessModuleService.instance.installFromManifestUrl(
        rawUrl,
        fallbackName: _nameCtrl.text.trim(),
        apiKey: _apiKeyCtrl.text.trim(),
      );
      if (!mounted) return;
      if (installed == null) {
        setState(() {
          _busy = false;
          _errorMsg = 'Could not install addon. Check the URL and try again.';
        });
        return;
      }
      if (!settings.losslessModulesEnabled) {
        settings.setLosslessModulesEnabled(true);
      }
      settings.persistExternalAddons();
      unawaited(LosslessModuleService.instance.checkModuleHealth(installed.id));
      widget.onSaved();
      Navigator.of(context).pop();
      messenger?.showSnackBar(
        SnackBar(content: Text('Installed lossless addon: ${installed.name}')),
      );
      return;
    }

    if (_selectedMode == 'subsonic') {
      if (_userCtrl.text.trim().isEmpty || _passCtrl.text.isEmpty) {
        setState(() => _errorMsg = 'Username and password are required for OpenSubsonic / Subsonic servers.');
        return;
      }
      final added = LosslessModuleService.instance.addSubsonicServer(
        name: _nameCtrl.text.trim(),
        serverUrl: rawUrl,
        username: _userCtrl.text.trim(),
        password: _passCtrl.text,
      );
      if (added == null) {
        setState(() => _errorMsg = 'Enter a valid HTTPS or local LAN server URL.');
        return;
      }
      if (!settings.losslessModulesEnabled) {
        settings.setLosslessModulesEnabled(true);
      }
      settings.persistExternalAddons();
      unawaited(LosslessModuleService.instance.checkModuleHealth(added.id));
      widget.onSaved();
      Navigator.of(context).pop();
      messenger?.showSnackBar(
        SnackBar(content: Text('Connected Subsonic server: ${added.name}')),
      );
      return;
    }

    final ok = AddonsRegistryService.instance.addCustomAddon(
      name: _nameCtrl.text,
      endpointOrTemplate: rawUrl,
      kind: AddonKind.externalHandoff,
    );
    if (!ok) {
      setState(() => _errorMsg = 'Enter a valid HTTPS or local LAN URL.');
      return;
    }
    settings.persistExternalAddons();
    widget.onSaved();
    Navigator.of(context).pop();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          'Added catalog addon: ${_nameCtrl.text.trim().isEmpty ? rawUrl : _nameCtrl.text.trim()}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    return AlertDialog(
      backgroundColor: theme.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: ArgonRadii.radiusLg,
        side: BorderSide(color: theme.borderLight),
      ),
      title: Text(
        'Add Custom Addon',
        style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.bold),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Install a Lossless JSON / manifest.json addon (/search + /stream/{id}), connect your own OpenSubsonic / Subsonic FLAC server, or add an HTTPS catalog addon.',
              style: TextStyle(color: theme.textSecondary, fontSize: 12),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: const Key('custom_addon_type_dropdown'),
              initialValue: _selectedMode,
              dropdownColor: theme.surfaceElevated,
              style: TextStyle(color: theme.textPrimary, fontSize: 13),
              decoration: const InputDecoration(labelText: 'Addon Type'),
              items: const [
                DropdownMenuItem(
                  value: 'lossless_json',
                  child: Text('Lossless JSON / Manifest Addon'),
                ),
                DropdownMenuItem(
                  value: 'subsonic',
                  child: Text('OpenSubsonic / Subsonic FLAC Server'),
                ),
                DropdownMenuItem(
                  value: 'handoff',
                  child: Text('Music Service / Catalog Handoff'),
                ),
              ],
              onChanged: _busy
                  ? null
                  : (v) {
                      if (v != null) {
                        setState(() {
                          _selectedMode = v;
                          _errorMsg = null;
                        });
                      }
                    },
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('custom_addon_name_field'),
              controller: _nameCtrl,
              enabled: !_busy,
              style: TextStyle(color: theme.textPrimary, fontSize: 13.5),
              decoration: InputDecoration(
                labelText: 'Addon Name (optional)',
                hintText: _selectedMode == 'subsonic'
                    ? 'e.g., Home FLAC Server'
                    : 'e.g., My Lossless FLAC Addon',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('custom_addon_url_field'),
              controller: _urlCtrl,
              enabled: !_busy,
              style: TextStyle(color: theme.textPrimary, fontSize: 13.5),
              decoration: InputDecoration(
                labelText: _selectedMode == 'lossless_json'
                    ? 'Manifest .json or Base URL'
                    : (_selectedMode == 'subsonic'
                        ? 'Server URL (HTTPS or LAN HTTP)'
                        : 'Search URL Template'),
                hintText: _selectedMode == 'lossless_json'
                    ? 'https://your-addon.example.com/manifest.json'
                    : (_selectedMode == 'subsonic'
                        ? 'http://192.168.1.50:4533'
                        : 'https://example.com/search/{query}'),
              ),
            ),
            if (_selectedMode == 'lossless_json') ...[
              const SizedBox(height: 10),
              TextField(
                key: const Key('custom_addon_apikey_field'),
                controller: _apiKeyCtrl,
                enabled: !_busy,
                style: TextStyle(color: theme.textPrimary, fontSize: 13.5),
                decoration: const InputDecoration(
                  labelText: 'API Key / Bearer Token (optional)',
                  hintText: 'Leave empty if addon does not require a key',
                ),
              ),
            ],
            if (_selectedMode == 'subsonic') ...[
              const SizedBox(height: 10),
              TextField(
                key: const Key('custom_addon_user_field'),
                controller: _userCtrl,
                enabled: !_busy,
                style: TextStyle(color: theme.textPrimary, fontSize: 13.5),
                decoration: const InputDecoration(labelText: 'Username'),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('custom_addon_pass_field'),
                controller: _passCtrl,
                enabled: !_busy,
                obscureText: true,
                style: TextStyle(color: theme.textPrimary, fontSize: 13.5),
                decoration: const InputDecoration(labelText: 'Password'),
              ),
            ],
            if (_errorMsg != null) ...[
              const SizedBox(height: 8),
              Text(_errorMsg!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text('Cancel', style: TextStyle(color: theme.textSecondary)),
        ),
        FilledButton(
          key: const Key('custom_addon_submit_btn'),
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? 'Installing...' : 'Add Addon'),
        ),
      ],
    );
  }
}

/// Dialog for editing a Lossless module's API key, URL, or Subsonic credentials.
class EditLosslessModuleDialog extends StatefulWidget {
  final LosslessModuleSource module;
  final VoidCallback onSaved;

  const EditLosslessModuleDialog({
    super.key,
    required this.module,
    required this.onSaved,
  });

  static Future<void> show(
    BuildContext context, {
    required LosslessModuleSource module,
    required VoidCallback onSaved,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => EditLosslessModuleDialog(
        module: module,
        onSaved: onSaved,
      ),
    );
  }

  @override
  State<EditLosslessModuleDialog> createState() => _EditLosslessModuleDialogState();
}

class _EditLosslessModuleDialogState extends State<EditLosslessModuleDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _urlCtrl;
  late final TextEditingController _apiKeyCtrl;
  late final TextEditingController _userCtrl;
  final _passCtrl = TextEditingController();
  String? _err;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.module.name);
    _urlCtrl = TextEditingController(text: widget.module.baseUrl);
    _apiKeyCtrl = TextEditingController(text: widget.module.apiKey ?? '');
    _userCtrl = TextEditingController(text: widget.module.username ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _apiKeyCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final mod = widget.module;
    return AlertDialog(
      backgroundColor: theme.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: ArgonRadii.radiusLg,
        side: BorderSide(color: theme.borderLight),
      ),
      title: Text(
        'Configure ${mod.name}',
        style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.bold, fontSize: 16),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!mod.isBuiltIn) ...[
              TextField(
                controller: _nameCtrl,
                style: TextStyle(color: theme.textPrimary, fontSize: 13.5),
                decoration: const InputDecoration(labelText: 'Addon Name'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _urlCtrl,
                style: TextStyle(color: theme.textPrimary, fontSize: 13.5),
                decoration: const InputDecoration(labelText: 'Server / Base URL'),
              ),
              const SizedBox(height: 10),
            ],
            if (mod.isSubsonic) ...[
              TextField(
                controller: _userCtrl,
                style: TextStyle(color: theme.textPrimary, fontSize: 13.5),
                decoration: const InputDecoration(labelText: 'Username'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _passCtrl,
                obscureText: true,
                style: TextStyle(color: theme.textPrimary, fontSize: 13.5),
                decoration: const InputDecoration(
                  labelText: 'New Password (leave blank to keep current)',
                ),
              ),
            ] else ...[
              TextField(
                controller: _apiKeyCtrl,
                style: TextStyle(color: theme.textPrimary, fontSize: 13.5),
                decoration: const InputDecoration(
                  labelText: 'API Key / Bearer Token (optional)',
                  hintText: 'Sent via X-API-Key & Authorization header',
                ),
              ),
            ],
            if (_err != null) ...[
              const SizedBox(height: 8),
              Text(_err!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('Cancel', style: TextStyle(color: theme.textSecondary)),
        ),
        FilledButton(
          onPressed: () {
            if (!mod.isBuiltIn && !LosslessModuleService.isAllowedEndpointUrl(_urlCtrl.text)) {
              setState(() => _err = 'Please enter a valid HTTPS or local LAN URL.');
              return;
            }
            LosslessModuleService.instance.updateModuleConfig(
              mod.id,
              name: mod.isBuiltIn ? null : _nameCtrl.text,
              baseUrl: mod.isBuiltIn ? null : _urlCtrl.text,
              apiKey: mod.isSubsonic ? null : _apiKeyCtrl.text,
              username: mod.isSubsonic ? _userCtrl.text : null,
              password: mod.isSubsonic && _passCtrl.text.isNotEmpty ? _passCtrl.text : null,
            );
            AppSettings().persistExternalAddons();
            unawaited(LosslessModuleService.instance.checkModuleHealth(mod.id));
            widget.onSaved();
            final messenger = ScaffoldMessenger.maybeOf(context);
            Navigator.of(context).pop();
            messenger?.showSnackBar(SnackBar(content: Text('Updated ${mod.name}')));
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
