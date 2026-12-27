import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/widgets/argon_artwork.dart';
import '../../../core/widgets/argon_qr_code.dart';
import '../../../domain/remote/phone_remote_service.dart';
import '../../controllers/player_controller.dart';

/// Interactive Modal for the End-to-End Encrypted Anywhere Phone Remote.
/// - Host Tab: displays camera-scannable ISO-18004 QR code + pairing code + live LAN/Relay status + approval cards.
/// - Control Tab: turns this phone into a live remote (play, skip, seek, volume, like, search, synced lyrics).
class PhoneRemoteSheet extends StatefulWidget {
  final PlayerController controller;
  final bool startInControllerMode;

  const PhoneRemoteSheet({
    super.key,
    required this.controller,
    this.startInControllerMode = false,
  });

  static Future<void> show(
    BuildContext context, {
    required PlayerController controller,
    bool startInControllerMode = false,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PhoneRemoteSheet(
        controller: controller,
        startInControllerMode: startInControllerMode,
      ),
    );
  }

  @override
  State<PhoneRemoteSheet> createState() => _PhoneRemoteSheetState();
}

class _PhoneRemoteSheetState extends State<PhoneRemoteSheet> {
  final _service = PhoneRemoteService.instance;
  final _codeCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  late int _tab; // 0 = Host (Show QR), 1 = Phone Controller
  bool _showLyrics = true;

  @override
  void initState() {
    super.initState();
    _tab = widget.startInControllerMode ? 1 : 0;
    _service.addListener(_onUpdate);
    if (_tab == 0 && !_service.isHostActive) {
      _service.startHost(widget.controller);
    }
  }

  @override
  void dispose() {
    _service.removeListener(_onUpdate);
    _codeCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onUpdate() {
    if (mounted) setState(() {});
  }

  Future<void> _showRelayConfigDialog(ArgonThemeData theme) async {
    final ctrl = TextEditingController(text: PhoneRemoteService.configuredRelayUrl);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.surfaceCard,
        title: Text(
          'Internet Relay Server',
          style: TextStyle(color: theme.textPrimary, fontWeight: FontWeight.w800),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Same Wi-Fi LAN works automatically with zero relay. To control across mobile data or different networks, enter your deployed ArgonMusic WebSocket relay URL (wss://.../ws).',
              style: TextStyle(color: theme.textSecondary, fontSize: 12.5, height: 1.4),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              style: TextStyle(color: theme.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                hintText: 'wss://your-argon-relay.onrender.com/ws',
                hintStyle: TextStyle(color: theme.textMuted),
                filled: true,
                fillColor: theme.surfaceElevated,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: theme.accent,
              foregroundColor: theme.onAccent,
            ),
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Save & Reconnect'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved != null && mounted) {
      await _service.updateRelayUrl(saved);
    }
  }

  String _formatMs(int ms) {
    final totalSec = (ms / 1000).floor().clamp(0, 359999);
    final m = totalSec ~/ 60;
    final s = totalSec % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = ArgonTheme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      key: const Key('phone_remote_sheet'),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.88,
      ),
      decoration: BoxDecoration(
        color: theme.surfaceCard,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: theme.accent.withValues(alpha: 0.35)),
      ),
      padding: EdgeInsets.fromLTRB(22, 14, 22, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.borderLight,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: theme.accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.phonelink_rounded, color: theme.accent, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Phone Remote · E2E Encrypted',
                        style: TextStyle(
                          color: theme.textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Scan with your phone camera, allow once · LAN & Relay',
                        style: TextStyle(
                          color: theme.textSecondary,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Configure Relay URL',
                  icon: Icon(Icons.dns_rounded, color: theme.textSecondary, size: 20),
                  onPressed: () => _showRelayConfigDialog(theme),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: theme.textMuted),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Mode Switcher
            Row(
              children: [
                Expanded(
                  child: _buildSegmentBtn(
                    label: 'Control This Device',
                    icon: Icons.qr_code_2_rounded,
                    selected: _tab == 0,
                    onTap: () {
                      setState(() => _tab = 0);
                      if (!_service.isHostActive) {
                        _service.startHost(widget.controller);
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildSegmentBtn(
                    label: 'Use Phone as Remote',
                    icon: Icons.settings_remote_rounded,
                    selected: _tab == 1,
                    onTap: () => setState(() => _tab = 1),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            if (_tab == 0) _buildHostView(theme) else _buildControllerView(theme),
          ],
        ),
      ),
    );
  }

  Widget _buildSegmentBtn({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final theme = ArgonTheme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? theme.accent.withValues(alpha: 0.18) : theme.surfaceElevated,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? theme.accent : theme.borderSubtle,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: selected ? theme.accent : theme.textSecondary),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? theme.textPrimary : theme.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusPill({
    required IconData icon,
    required String text,
    required Color color,
    VoidCallback? onTap,
  }) {
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return child;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: child,
    );
  }

  Widget _buildHostView(ArgonThemeData theme) {
    final pairing = _service.hostPairing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (pairing != null) ...[
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: theme.accent.withValues(alpha: 0.22),
                  blurRadius: 24,
                ),
              ],
            ),
            child: ArgonQrCode(
              data: pairing.toQrString(),
              size: 216,
              foregroundColor: Colors.black,
              backgroundColor: Colors.white,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.lock_rounded, size: 14, color: theme.accent),
              const SizedBox(width: 6),
              Text(
                '256-bit E2E Key · Verify Code: ${_service.hostSasCode}',
                style: TextStyle(
                  color: theme.accent,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildStatusPill(
                icon: _service.isLanActive ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                text: _service.isLanActive
                    ? 'Wi-Fi LAN: ${pairing.lanAddress}'
                    : 'LAN Unavailable',
                color: _service.isLanActive ? const Color(0xFF22C55E) : Colors.amberAccent,
              ),
              _buildStatusPill(
                icon: _service.isRelayConnected
                    ? Icons.cloud_done_rounded
                    : Icons.cloud_off_rounded,
                text: _service.isRelayConnected
                    ? 'Internet Relay Online'
                    : (_service.relayStatusMessage ?? 'Relay Offline (LAN Ready)'),
                color: _service.isRelayConnected
                    ? const Color(0xFF22C55E)
                    : Colors.amberAccent,
                onTap: () => _showRelayConfigDialog(theme),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.copy_rounded, size: 15),
                label: const Text('Copy Pairing Link'),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: pairing.toQrString()));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Encrypted remote pairing link copied!')),
                  );
                },
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.key_rounded, size: 15),
                label: const Text('Copy Short Code'),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: pairing.toCompactCode()));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Compact LAN pairing code copied!')),
                  );
                },
              ),
              TextButton.icon(
                icon: const Icon(Icons.refresh_rounded, size: 15),
                label: const Text('Rotate Key'),
                onPressed: () => _service.startHost(widget.controller),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Connected Remotes: ${_service.approvedDeviceCount} · Point phone camera at QR or paste code on phone',
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.textSecondary, fontSize: 11.5),
          ),
        ] else
          Center(child: CircularProgressIndicator(color: theme.accent)),

        // Pending "Allow Once" device approval cards
        if (_service.pendingApprovals.isNotEmpty) ...[
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'PENDING APPROVAL',
              style: TextStyle(
                color: theme.accent,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
              ),
            ),
          ),
          const SizedBox(height: 8),
          ..._service.pendingApprovals.map((req) => Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.surfaceElevated,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: theme.accent.withValues(alpha: 0.5)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Allow "${req.deviceName}" as Remote?',
                      style: TextStyle(
                        color: theme.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Match verification code ${req.sasCode} before allowing.',
                      style: TextStyle(color: theme.textSecondary, fontSize: 12),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: theme.accent,
                            foregroundColor: theme.onAccent,
                          ),
                          onPressed: () => _service.approvePendingDevice(req.peerId),
                          child: const Text('Allow Once'),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: () => _service.approvePendingDevice(
                            req.peerId,
                            rememberDevice: true,
                          ),
                          child: const Text('Always Trust'),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () => _service.denyPendingDevice(req.peerId),
                          child: const Text('Deny', style: TextStyle(color: Colors.redAccent)),
                        ),
                      ],
                    ),
                  ],
                ),
              )),
        ],
      ],
    );
  }

  Widget _buildControllerView(ArgonThemeData theme) {
    if (!_service.isClientApproved) {
      final isWaiting =
          _service.status == 'awaiting_approval' || _service.status == 'connecting';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.surfaceElevated,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Row(
              children: [
                Icon(Icons.qr_code_scanner_rounded, color: theme.accent, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Tip: Scan the QR code on PC/TV with your phone Camera or Google Lens to open ArgonMusic and connect automatically — or paste the code below.',
                    style: TextStyle(
                      color: theme.textSecondary,
                      fontSize: 11.5,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _codeCtrl,
                  style: TextStyle(color: theme.textPrimary, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'argonremote://v1?... or SID.KEY@IP:PORT',
                    hintStyle: TextStyle(color: theme.textMuted),
                    filled: true,
                    fillColor: theme.surfaceElevated,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Paste from clipboard',
                icon: const Icon(Icons.paste_rounded, size: 19),
                onPressed: () async {
                  final clip = await Clipboard.getData(Clipboard.kTextPlain);
                  final txt = clip?.text?.trim() ?? '';
                  if (txt.isNotEmpty) {
                    _codeCtrl.text = txt;
                    setState(() {});
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_service.status == 'awaiting_approval' && _service.clientSasCode.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: theme.accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: theme.accent.withValues(alpha: 0.5)),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: theme.accent),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Connected via ${_service.activeTransport} · Tap "Allow Once" on Host (Verify Code: ${_service.clientSasCode})',
                      style: TextStyle(
                        color: theme.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _service.stopAll(),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ),
          ],
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: theme.accent,
              foregroundColor: theme.onAccent,
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            icon: Icon(isWaiting ? Icons.hourglass_top_rounded : Icons.link_rounded),
            label: Text(
              _service.status == 'connecting'
                  ? 'Connecting...'
                  : (_service.status == 'awaiting_approval'
                      ? 'Waiting for Host Approval...'
                      : 'Connect Securely'),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            onPressed: isWaiting ? null : () => _service.connectAsRemote(_codeCtrl.text),
          ),
          if (_service.errorMessage != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.redAccent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.redAccent.withValues(alpha: 0.4)),
              ),
              child: Text(
                _service.errorMessage!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 12, height: 1.35),
              ),
            ),
          ],
        ],
      );
    }

    final st = _service.remoteState;
    final durMs = st.durationMs > 0 ? st.durationMs : 1;
    final posMs = st.positionMs.clamp(0, durMs);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Active Connection Banner
        Row(
          children: [
            _buildStatusPill(
              icon: Icons.verified_user_rounded,
              text: 'E2E Connected (${_service.activeTransport})',
              color: const Color(0xFF22C55E),
            ),
            const Spacer(),
            TextButton.icon(
              icon: const Icon(Icons.link_off_rounded, size: 15, color: Colors.redAccent),
              label: const Text('Disconnect', style: TextStyle(color: Colors.redAccent, fontSize: 12)),
              onPressed: () => _service.stopAll(),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Remote Now Playing Header
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.surfaceElevated,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: theme.borderSubtle),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: ArgonArtworkImage(
                      url: st.coverUrl,
                      width: 54,
                      height: 54,
                      targetResolution: 200,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          st.title.isEmpty ? 'Connected to Host' : st.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: theme.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          st.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: theme.textSecondary, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      st.isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                      color: st.isLiked ? theme.accent : theme.textSecondary,
                    ),
                    tooltip: 'Like / Unlike',
                    onPressed: _service.toggleLike,
                  ),
                  IconButton(
                    icon: Icon(
                      _showLyrics ? Icons.lyrics_rounded : Icons.search_rounded,
                      color: theme.accent,
                    ),
                    tooltip: _showLyrics ? 'Switch to Search' : 'Show Live Lyrics',
                    onPressed: () => setState(() => _showLyrics = !_showLyrics),
                  ),
                ],
              ),
              // Seekable Progress Bar
              Row(
                children: [
                  Text(
                    _formatMs(posMs),
                    style: TextStyle(color: theme.textMuted, fontSize: 11),
                  ),
                  Expanded(
                    child: Slider(
                      value: posMs.toDouble(),
                      min: 0,
                      max: durMs.toDouble(),
                      activeColor: theme.accent,
                      onChanged: (v) =>
                          _service.sendRemoteCommand({'cmd': 'seek', 'positionMs': v.round()}),
                    ),
                  ),
                  Text(
                    _formatMs(st.durationMs),
                    style: TextStyle(color: theme.textMuted, fontSize: 11),
                  ),
                ],
              ),
              // Remote Transport Row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    icon: Icon(
                      Icons.shuffle_rounded,
                      color: st.isShuffle ? theme.accent : theme.textSecondary,
                    ),
                    onPressed: () => _service.sendRemoteCommand({'cmd': 'toggle_shuffle'}),
                  ),
                  IconButton(
                    icon: Icon(Icons.skip_previous_rounded, color: theme.textPrimary, size: 28),
                    onPressed: () => _service.sendRemoteCommand({'cmd': 'previous'}),
                  ),
                  FloatingActionButton.small(
                    backgroundColor: theme.accent,
                    foregroundColor: theme.onAccent,
                    onPressed: () => _service.sendRemoteCommand({'cmd': 'play_pause'}),
                    child: Icon(st.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                  ),
                  IconButton(
                    icon: Icon(Icons.skip_next_rounded, color: theme.textPrimary, size: 28),
                    onPressed: () => _service.sendRemoteCommand({'cmd': 'next'}),
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.repeat_rounded,
                      color: st.repeatMode != 'off' ? theme.accent : theme.textSecondary,
                    ),
                    onPressed: () => _service.sendRemoteCommand({'cmd': 'toggle_repeat'}),
                  ),
                ],
              ),
              // Remote Volume Slider
              Row(
                children: [
                  Icon(Icons.volume_up_rounded, size: 18, color: theme.textSecondary),
                  Expanded(
                    child: Slider(
                      value: st.volume.clamp(0.0, 1.0),
                      activeColor: theme.accent,
                      onChanged: (v) =>
                          _service.sendRemoteCommand({'cmd': 'set_volume', 'volume': v}),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Search Bar (always available to search & play on host!)
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                style: TextStyle(color: theme.textPrimary, fontSize: 13),
                onSubmitted: (q) {
                  setState(() => _showLyrics = false);
                  _service.sendRemoteSearch(q);
                },
                decoration: InputDecoration(
                  hintText: 'Search songs to play on host...',
                  hintStyle: TextStyle(color: theme.textMuted),
                  prefixIcon: Icon(Icons.search_rounded, color: theme.textSecondary, size: 18),
                  filled: true,
                  fillColor: theme.surfaceElevated,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              style: IconButton.styleFrom(
                backgroundColor: theme.accent,
                foregroundColor: theme.onAccent,
              ),
              icon: const Icon(Icons.arrow_forward_rounded),
              onPressed: () {
                setState(() => _showLyrics = false);
                _service.sendRemoteSearch(_searchCtrl.text);
              },
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Live Lyrics OR Remote Search Results
        if (_showLyrics)
          Container(
            height: 220,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: theme.surfaceElevated.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: st.lyricLines.isEmpty
                ? Center(
                    child: Text(
                      'Live synced lyrics appear here while playing',
                      style: TextStyle(color: theme.textMuted, fontSize: 12.5),
                    ),
                  )
                : ListView.builder(
                    itemCount: st.lyricLines.length,
                    itemBuilder: (_, idx) {
                      final active = idx == st.activeLyricIndex;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Text(
                          st.lyricLines[idx],
                          style: TextStyle(
                            color: active ? theme.accent : theme.textSecondary,
                            fontSize: active ? 16 : 13.5,
                            fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                          ),
                        ),
                      );
                    },
                  ),
          )
        else if (_service.isRemoteSearching)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: CircularProgressIndicator(color: theme.accent),
            ),
          )
        else
          SizedBox(
            height: 220,
            child: ListView.builder(
              itemCount: _service.remoteSearchResults.length,
              itemBuilder: (_, idx) {
                final tr = _service.remoteSearchResults[idx];
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: ArgonArtworkImage(
                      url: tr.coverUrl,
                      width: 40,
                      height: 40,
                      targetResolution: 160,
                    ),
                  ),
                  title: Text(
                    tr.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  subtitle: Text(
                    tr.artistName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: theme.textSecondary, fontSize: 11.5),
                  ),
                  trailing: IconButton(
                    icon: Icon(Icons.queue_music_rounded, color: theme.accent, size: 19),
                    tooltip: 'Add to host queue',
                    onPressed: () =>
                        _service.sendRemoteCommand({'cmd': 'queue_track', 'track': tr.toJson()}),
                  ),
                  onTap: () =>
                      _service.sendRemoteCommand({'cmd': 'play_track', 'track': tr.toJson()}),
                );
              },
            ),
          ),
      ],
    );
  }
}
