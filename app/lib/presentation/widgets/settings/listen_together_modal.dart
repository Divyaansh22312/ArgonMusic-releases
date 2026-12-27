import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/argon_colors.dart';
import '../../../core/theme/argon_theme.dart';
import '../../../core/theme/argon_typography.dart';
import '../../../core/widgets/glass_container.dart';
import '../../../core/widgets/argon_qr_code.dart';
import '../../controllers/player_controller.dart';
import '../player/music_video_player_widget.dart';
import '../../../domain/listen_together/embedded_relay.dart';
import '../../../domain/listen_together/listen_together_models.dart';
import '../../../domain/listen_together/listen_together_service.dart';

void showListenTogetherModal(BuildContext context, PlayerController controller) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => ListenTogetherModal(controller: controller),
  );
}

class ListenTogetherModal extends StatefulWidget {
  final PlayerController controller;

  const ListenTogetherModal({super.key, required this.controller});

  @override
  State<ListenTogetherModal> createState() => _ListenTogetherModalState();
}

class _ListenTogetherModalState extends State<ListenTogetherModal> {
  final _service = ListenTogetherService();
  final _settings = AppSettings();

  final _joinCodeController = TextEditingController();
  final _usernameController = TextEditingController();
  final _roomNameController = TextEditingController();
  final _chatInputController = TextEditingController();
  final ScrollController _chatScrollController = ScrollController();
  int _lastChatCount = 0;

  bool _isHosting = true;
  bool _showSettings = false;
  bool _showChat = true;
  bool _showRoomCustomizer = false;
  bool _votedToSkip = false;
  List<({String roomCode, String host, int port})> _lanRooms = [];
  bool _scanningLan = false;

  @override
  void initState() {
    super.initState();
    _usernameController.text = _settings.listenTogetherUsername;
    _service.addListener(_onServiceChanged);
  }

  Future<void> _scanLanRooms() async {
    if (_scanningLan) return;
    setState(() => _scanningLan = true);
    final rooms = await EmbeddedListenRelay.discoverLanRooms();
    if (mounted) {
      setState(() {
        _lanRooms = rooms;
        _scanningLan = false;
      });
    }
  }

  @override
  void dispose() {
    _service.removeListener(_onServiceChanged);
    _joinCodeController.dispose();
    _usernameController.dispose();
    _roomNameController.dispose();
    _chatInputController.dispose();
    _chatScrollController.dispose();
    super.dispose();
  }

  void _onServiceChanged() {
    if (!mounted) return;
    final count = _service.chatMessages.length;
    setState(() {});
    if (count > _lastChatCount) {
      _lastChatCount = count;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_chatScrollController.hasClients) {
          _chatScrollController.animateTo(
            _chatScrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  void _showQrCodeDialog(String code) {
    final inviteLink = ListenTogetherService.formatInviteLink(code);
    final theme = ArgonTheme.of(context);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.surfaceElevated,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.qr_code_2_rounded, color: theme.accent),
            const SizedBox(width: 10),
            Text('Room $code QR Code', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: theme.textPrimary)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Scan on phone or tablet to join session immediately:',
              style: TextStyle(fontSize: 13, color: theme.textSecondary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: ArgonQrCode(
                data: inviteLink,
                size: 200,
                foregroundColor: Colors.black,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              inviteLink,
              style: TextStyle(fontSize: 11, color: theme.accent),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Close', style: TextStyle(color: theme.textSecondary)),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: theme.accent,
              foregroundColor: theme.playButtonForeground,
            ),
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('Copy Link'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: inviteLink));
              Navigator.of(ctx).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Invite link copied!')),
              );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final inSession = _service.isSessionActive;
    final viewInsets = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      padding: EdgeInsets.only(bottom: viewInsets),
      child: GlassContainer(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(inSession),
              const SizedBox(height: 16),
              if (_service.errorMessage != null) _buildErrorBanner(_service.errorMessage!),
              if (_service.bufferingStatus != null) _buildBufferingBanner(_service.bufferingStatus!),
              if (!inSession)
                _buildLobbyView()
              else
                _buildActiveSessionView(),
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================
  // HEADER
  // ==========================================
  Widget _buildHeader(bool inSession) {
    final theme = ArgonTheme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: inSession ? ArgonColors.success.withValues(alpha: 0.15) : theme.accent.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  inSession ? Icons.wifi_tethering_rounded : Icons.group_work_rounded,
                  color: inSession ? ArgonColors.success : theme.accent,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('Listen Together', style: ArgonTypography.sectionTitleOf(context)),
                        if (inSession) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: ArgonColors.success.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: ArgonColors.success.withValues(alpha: 0.4)),
                            ),
                            child: Text(
                              '${_service.estimatedRttMs}ms ping',
                              style: const TextStyle(fontSize: 10, color: ArgonColors.success, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      inSession
                          ? 'Room ${_service.roomCode ?? ""} • ${_service.roomState?.peers.length ?? 1} connected'
                          : 'Listen in sync with friends anywhere',
                      style: TextStyle(fontSize: 12, color: theme.textSecondary),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        IconButton(
          icon: Icon(Icons.close_rounded, color: theme.textSecondary),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Widget _buildErrorBanner(String message) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: ArgonColors.error.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ArgonColors.error.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, color: ArgonColors.error, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: const TextStyle(fontSize: 12, color: ArgonColors.error)),
          ),
        ],
      ),
    );
  }

  Widget _buildBufferingBanner(String status) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: ArgonColors.warning.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ArgonColors.warning.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2, color: ArgonColors.warning),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(status, style: const TextStyle(fontSize: 12, color: ArgonColors.warning, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // LOBBY (NOT CONNECTED)
  // ==========================================
  Widget _buildLobbyView() {
    final theme = ArgonTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: ChoiceChip(
                label: const Center(child: Text('Host Session')),
                selected: _isHosting,
                selectedColor: theme.accent,
                backgroundColor: theme.surfaceCard,
                labelStyle: TextStyle(
                  color: _isHosting ? theme.playButtonForeground : theme.textSecondary,
                  fontWeight: FontWeight.bold,
                ),
                onSelected: (val) => setState(() => _isHosting = true),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ChoiceChip(
                label: const Center(child: Text('Join Friend')),
                selected: !_isHosting,
                selectedColor: theme.accent,
                backgroundColor: theme.surfaceCard,
                labelStyle: TextStyle(
                  color: !_isHosting ? theme.playButtonForeground : theme.textSecondary,
                  fontWeight: FontWeight.bold,
                ),
                onSelected: (val) {
                  setState(() => _isHosting = false);
                  _scanLanRooms();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // Display Name input
        TextField(
          controller: _usernameController,
          style: TextStyle(color: theme.textPrimary, fontSize: 14),
          decoration: InputDecoration(
            labelText: 'Your Display Name',
            labelStyle: TextStyle(color: theme.accent),
            prefixIcon: Icon(Icons.person_rounded, color: theme.accent),
            filled: true,
            fillColor: theme.surfaceElevated.withValues(alpha: 0.45),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onChanged: (val) => _settings.setListenTogetherUsername(val),
        ),
        const SizedBox(height: 16),

        if (_isHosting) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: theme.surfaceElevated.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Column(
              children: [
                Text(
                  "SHARE THIS ROOM CODE",
                  style: TextStyle(fontSize: 11, letterSpacing: 1.2, color: theme.textMuted, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                Text(
                  _settings.listenTogetherRoomCode,
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 4,
                    color: theme.accent,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: theme.surfaceElevated,
                        foregroundColor: theme.textPrimary,
                        side: BorderSide(color: theme.borderLight),
                      ),
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text("Copy Code"),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: _settings.listenTogetherRoomCode));
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text("Room code ${_settings.listenTogetherRoomCode} copied to clipboard!")),
                        );
                      },
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: theme.surfaceElevated,
                        foregroundColor: theme.textPrimary,
                        side: BorderSide(color: theme.borderLight),
                      ),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text("New Code"),
                      onPressed: () {
                        setState(() {
                          _settings.regenerateRoomCode();
                        });
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text("Generated new room code: ${_settings.listenTogetherRoomCode}")),
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: theme.accent,
              foregroundColor: theme.playButtonForeground,
              minimumSize: const Size(double.infinity, 46),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _service.isConnecting
                ? null
                : () async {
                    await _service.createRoom(
                      username: _usernameController.text,
                    );
                  },
            child: _service.isConnecting
                ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: theme.playButtonForeground))
                : const Text('Create Listening Room', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          ),
        ] else ...[
          TextField(
            controller: _joinCodeController,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, letterSpacing: 2, color: theme.textPrimary),
            decoration: InputDecoration(
              labelText: 'Enter room code or invite link',
              hintText: 'ARGN-XXXX',
              labelStyle: TextStyle(color: theme.accent),
              prefixIcon: Icon(Icons.vpn_key_rounded, color: theme.accent),
              filled: true,
              fillColor: theme.surfaceElevated.withValues(alpha: 0.45),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 18),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: theme.accent,
              foregroundColor: theme.playButtonForeground,
              minimumSize: const Size(double.infinity, 46),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _service.isConnecting
                ? null
                : () async {
                    await _service.joinRoom(
                      _joinCodeController.text,
                      username: _usernameController.text,
                    );
                  },
            child: _service.isConnecting
                ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: theme.playButtonForeground))
                : const Text('Join Room Session', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          ),
          if (_lanRooms.isNotEmpty || _scanningLan) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.wifi_find_rounded, size: 15, color: theme.accent),
                const SizedBox(width: 6),
                Text(
                  _scanningLan ? 'Scanning local Wi-Fi for nearby rooms...' : 'Nearby Rooms:',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: theme.textSecondary),
                ),
              ],
            ),
            if (_lanRooms.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _lanRooms.map((r) => ActionChip(
                  avatar: Icon(Icons.meeting_room_rounded, size: 15, color: theme.accent),
                  label: Text(r.roomCode),
                  onPressed: () async {
                    await _service.joinRoom(
                      'ws://${r.host}:${r.port}/ws?code=${r.roomCode}',
                      username: _usernameController.text,
                    );
                  },
                )).toList(),
              ),
            ],
          ],
        ],

        const SizedBox(height: 16),
        // Sync Settings Expander
        InkWell(
          onTap: () => setState(() => _showSettings = !_showSettings),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Row(
              children: [
                Icon(_showSettings ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: theme.textSecondary),
                const SizedBox(width: 6),
                Text('Sync Settings', style: TextStyle(fontSize: 12, color: theme.textSecondary, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ),
        if (_showSettings) ...[
          const SizedBox(height: 4),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('Auto-Nudge Playback Speed', style: TextStyle(fontSize: 13, color: theme.textPrimary)),
            subtitle: Text('Smoothly keeps playback in sync without audio skips',
                style: TextStyle(fontSize: 11, color: theme.textSecondary)),
            value: _settings.listenTogetherAutoNudge,
            activeColor: theme.accent,
            onChanged: (val) => _settings.setListenTogetherAutoNudge(val),
          ),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('Show in Discord Rich Presence', style: TextStyle(fontSize: 13, color: theme.textPrimary)),
            subtitle: Text('Displays "Listening together with friends" on your Discord profile',
                style: TextStyle(fontSize: 11, color: theme.textSecondary)),
            value: _settings.listenTogetherDiscordPresence,
            activeColor: theme.accent,
            onChanged: (val) => _settings.setListenTogetherDiscordPresence(val),
          ),
        ],
      ],
    );
  }

  // ==========================================
  // ACTIVE SESSION VIEW
  // ==========================================
  Widget _buildActiveSessionView() {
    final theme = ArgonTheme.of(context);
    final code = _service.roomCode ?? '';
    final room = _service.roomState;
    final isHost = _service.isHost;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Room Code, Quality Badge & Watch Party Header Card
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: theme.surfaceElevated.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _parseHexColor(room?.accentHex, theme.accent).withValues(alpha: 0.45),
            ),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          room?.roomName ?? 'Argon Listening Room',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            color: theme.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Icon(Icons.high_quality_rounded,
                                size: 13,
                                color: _parseHexColor(room?.accentHex, theme.accent)),
                            const SizedBox(width: 4),
                            Text(
                              room?.audioQuality.label ?? 'High Quality (256 kbps Opus)',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: _parseHexColor(room?.accentHex, theme.accent),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: _service.myRole == ListenRole.host ? theme.accent.withValues(alpha: 0.2) : theme.surfaceElevated,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${_service.myRole.displayName}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: _service.myRole == ListenRole.host ? theme.accent : theme.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                code,
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 4,
                  color: _parseHexColor(room?.accentHex, theme.accent),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.surfaceElevated,
                      foregroundColor: theme.textPrimary,
                      side: BorderSide(color: theme.borderLight),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    ),
                    icon: const Icon(Icons.copy_rounded, size: 14),
                    label: const Text('Copy Code', style: TextStyle(fontSize: 12)),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: code));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Room code $code copied!')),
                      );
                    },
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.surfaceElevated,
                      foregroundColor: theme.textPrimary,
                      side: BorderSide(color: theme.borderLight),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    ),
                    icon: const Icon(Icons.qr_code_rounded, size: 14),
                    label: const Text('QR Code', style: TextStyle(fontSize: 12)),
                    onPressed: () => _showQrCodeDialog(code),
                  ),
                  if (isHost) ...[
                    ElevatedButton.icon(
                      key: const Key('listen_together_watch_video_btn'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: (room?.watchVideoMode ?? false)
                            ? _parseHexColor(room?.accentHex, theme.accent)
                            : theme.surfaceElevated,
                        foregroundColor: (room?.watchVideoMode ?? false)
                            ? Colors.black
                            : theme.textPrimary,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      ),
                      icon: const Icon(Icons.ondemand_video_rounded, size: 15),
                      label: Text(
                        (room?.watchVideoMode ?? false) ? 'Video Room ON' : 'Watch MV Together',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      onPressed: () => _service.updateRoomMeta(
                        watchVideoMode: !(room?.watchVideoMode ?? false),
                      ),
                    ),
                    ElevatedButton.icon(
                      key: const Key('listen_together_customize_room_btn'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _showRoomCustomizer
                            ? theme.accent.withValues(alpha: 0.22)
                            : theme.surfaceElevated,
                        foregroundColor: theme.textPrimary,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      ),
                      icon: const Icon(Icons.tune_rounded, size: 15),
                      label: const Text('Customize Room', style: TextStyle(fontSize: 12)),
                      onPressed: () {
                        if (!_showRoomCustomizer) {
                          _roomNameController.text = room?.roomName ?? 'Argon Listening Room';
                        }
                        setState(() => _showRoomCustomizer = !_showRoomCustomizer);
                      },
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Synchronized Music Video Watch-Together Theater Room
        if ((room?.watchVideoMode ?? false) && widget.controller.currentTrack != null) ...[
          Container(
            key: const Key('listen_together_video_theater'),
            height: 210,
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: _parseHexColor(room?.accentHex, theme.accent).withValues(alpha: 0.5),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(17),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MusicVideoPlayerWidget(
                    videoId: widget.controller.currentTrack!.id,
                    title: widget.controller.currentTrack!.title,
                    artist: widget.controller.currentTrack!.artistName,
                    controller: widget.controller,
                  ),
                  Positioned(
                    left: 10,
                    top: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.live_tv_rounded, size: 13, color: _parseHexColor(room?.accentHex, theme.accent)),
                          const SizedBox(width: 6),
                          Text(
                            'WATCHING TOGETHER · ${room?.peers.length ?? 1} IN ROOM',
                            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],

        // Room Customization Drawer (Name, High Audio Quality Tier, Room Accent Theme)
        if (_showRoomCustomizer && isHost && room != null) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: theme.surfaceElevated.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('ROOM CUSTOMISATION & AUDIO QUALITY',
                    style: TextStyle(fontSize: 10.5, letterSpacing: 1.2, fontWeight: FontWeight.w800, color: theme.accent)),
                const SizedBox(height: 10),
                TextField(
                  controller: _roomNameController,
                  style: TextStyle(color: theme.textPrimary, fontSize: 13),
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: 'Room Title',
                    filled: true,
                    fillColor: theme.surfaceCard,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onSubmitted: (v) => _service.updateRoomMeta(roomName: v),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: RoomAudioQuality.values.map((q) {
                    final sel = room.audioQuality == q;
                    return ChoiceChip(
                      label: Text(q.label, style: const TextStyle(fontSize: 11)),
                      selected: sel,
                      selectedColor: theme.accent.withValues(alpha: 0.25),
                      onSelected: (_) => _service.updateRoomMeta(audioQuality: q),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text('Room Accent:', style: TextStyle(fontSize: 11.5, color: theme.textSecondary)),
                    const SizedBox(width: 10),
                    for (final hex in const ['#D4AF37', '#38BDF8', '#EC4899', '#10B981', '#8B5CF6', '#F97316'])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: GestureDetector(
                          onTap: () => _service.updateRoomMeta(accentHex: hex),
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: _parseHexColor(hex, theme.accent),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: room.accentHex == hex ? Colors.white : Colors.white24,
                                width: room.accentHex == hex ? 2.4 : 1,
                              ),
                            ),
                          ),
                        ),
                      ),
                    const Spacer(),
                    TextButton(
                      onPressed: () {
                        _service.updateRoomMeta(roomName: _roomNameController.text);
                        setState(() => _showRoomCustomizer = false);
                      },
                      child: const Text('Save'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],

        // Host Controls (Control Mode, Lock, & RelayProto Join Approvals)
        if (isHost && room != null) ...[
          if (_service.isBinaryRelayMode) ...[
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('Auto-Approve Join Requests', style: TextStyle(fontSize: 12.5, color: theme.textPrimary, fontWeight: FontWeight.w600)),
              value: _service.autoApproveJoins,
              activeColor: theme.accent,
              onChanged: (v) => _service.setAutoApproveJoins(v),
            ),
            if (_service.pendingJoinRequests.isNotEmpty) ...[
              ..._service.pendingJoinRequests.map((req) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: theme.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: theme.accent.withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('${req.username} wants to join', style: TextStyle(fontSize: 12, color: theme.textPrimary, fontWeight: FontWeight.w600)),
                    ),
                    TextButton(
                      onPressed: () => _service.rejectJoinRequest(req.userId),
                      child: const Text('Decline', style: TextStyle(fontSize: 11)),
                    ),
                    FilledButton(
                      onPressed: () => _service.approveJoinRequest(req.userId),
                      child: const Text('Approve', style: TextStyle(fontSize: 11)),
                    ),
                  ],
                ),
              )),
            ],
          ],
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: theme.surfaceElevated.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: theme.borderSubtle),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<ListenControlMode>(
                      value: room.controlMode,
                      dropdownColor: theme.surfaceElevated,
                      style: TextStyle(fontSize: 12, color: theme.textPrimary),
                      items: const [
                        DropdownMenuItem(
                          value: ListenControlMode.hostOnly,
                          child: Text('Playback: Host Only'),
                        ),
                        DropdownMenuItem(
                          value: ListenControlMode.djsAndHost,
                          child: Text('Playback: DJs & Host'),
                        ),
                        DropdownMenuItem(
                          value: ListenControlMode.anyone,
                          child: Text('Playback: Anyone in Room'),
                        ),
                      ],
                      onChanged: (mode) {
                        if (mode != null) _service.setControlMode(mode);
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              FilterChip(
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(room.isLocked ? Icons.lock_rounded : Icons.lock_open_rounded, size: 14, color: room.isLocked ? ArgonColors.warning : theme.textSecondary),
                    const SizedBox(width: 4),
                    Text(room.isLocked ? 'Locked' : 'Lock Room', style: TextStyle(fontSize: 12, color: room.isLocked ? ArgonColors.warning : theme.textPrimary)),
                  ],
                ),
                selected: room.isLocked,
                selectedColor: ArgonColors.warning.withValues(alpha: 0.2),
                backgroundColor: theme.surfaceElevated,
                onSelected: (val) => _service.lockRoom(val),
              ),
            ],
          ),
          const SizedBox(height: 14),
        ],

        // Vote to Skip Row
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: theme.surfaceElevated.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.borderSubtle),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(Icons.skip_next_rounded, size: 18, color: theme.accent),
                  const SizedBox(width: 8),
                  Text(
                    'Vote to Skip: ${room?.skipVotesCount ?? 0} / ${((room?.skipVotesTotal ?? 1) + 1) ~/ 2} needed',
                    style: TextStyle(fontSize: 12, color: theme.textPrimary, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _votedToSkip ? ArgonColors.warning : theme.surfaceElevated,
                  foregroundColor: _votedToSkip ? Colors.black : theme.textPrimary,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                ),
                onPressed: () {
                  setState(() => _votedToSkip = !_votedToSkip);
                  _service.voteToSkip(_votedToSkip);
                },
                child: Text(_votedToSkip ? 'Voted' : 'Vote Skip', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Live Floating Emoji Reaction Bar
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: ['❤️', '🔥', '👏', '🎵', '🕺', '🎉', '😴'].map((emoji) {
            return InkWell(
              onTap: () => _service.sendReaction(emoji),
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.all(8),
                child: Text(emoji, style: const TextStyle(fontSize: 22)),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),

        // Participant Roster
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Participants (${room?.peers.length ?? 1})', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: theme.textPrimary)),
            TextButton.icon(
              icon: Icon(_showChat ? Icons.people_rounded : Icons.chat_rounded, size: 14, color: theme.accent),
              label: Text(_showChat ? 'Show Peers' : 'Live Chat (${_service.chatMessages.length})', style: TextStyle(fontSize: 11, color: theme.accent)),
              onPressed: () => setState(() => _showChat = !_showChat),
            ),
          ],
        ),
        const SizedBox(height: 8),

        if (!_showChat)
          Container(
            constraints: const BoxConstraints(maxHeight: 180),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: room?.peers.length ?? 0,
              itemBuilder: (ctx, idx) {
                final peer = room!.peers[idx];
                final isSelf = peer.id == _service.myPeerId;

                return Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isSelf ? theme.accent.withValues(alpha: 0.08) : theme.surfaceElevated.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 12,
                        backgroundColor: peer.role == ListenRole.host ? Colors.amber : (peer.role == ListenRole.dj ? Colors.purpleAccent : Colors.blueGrey),
                        child: Text(peer.username.isNotEmpty ? peer.username[0].toUpperCase() : '?', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.black)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Row(
                          children: [
                            Text(
                              '${peer.username}${isSelf ? " (You)" : ""}',
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: theme.textPrimary),
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(
                                color: theme.surfaceElevated,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(peer.role.displayName, style: TextStyle(fontSize: 9, color: theme.textSecondary)),
                            ),
                          ],
                        ),
                      ),
                      if (isHost && !isSelf) ...[
                        IconButton(
                          icon: Icon(peer.role == ListenRole.dj ? Icons.headphones_rounded : Icons.headphones_outlined, size: 16, color: peer.role == ListenRole.dj ? theme.accent : theme.textMuted),
                          tooltip: peer.role == ListenRole.dj ? 'Demote from DJ' : 'Promote to DJ',
                          onPressed: () {
                            _service.setPeerRole(peer.id, peer.role == ListenRole.dj ? ListenRole.listener : ListenRole.dj);
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.remove_circle_outline_rounded, size: 16, color: ArgonColors.error),
                          tooltip: 'Kick from room',
                          onPressed: () => _service.kickPeer(peer.id),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          )
        else
          _buildChatSection(),

        const SizedBox(height: 18),
        // Leave / End Session Button
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: ArgonColors.error.withValues(alpha: 0.2),
            foregroundColor: ArgonColors.error,
            side: BorderSide(color: ArgonColors.error.withValues(alpha: 0.4)),
            minimumSize: const Size(double.infinity, 44),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          icon: const Icon(Icons.exit_to_app_rounded, size: 18),
          label: Text(isHost ? 'End Session for Everyone' : 'Leave Listening Room', style: const TextStyle(fontWeight: FontWeight.bold)),
          onPressed: () async {
            await _service.leaveRoom();
          },
        ),
      ],
    );
  }

  Color _parseHexColor(String? hex, Color fallback) {
    if (hex == null || !hex.startsWith('#')) return fallback;
    final clean = hex.substring(1);
    final val = int.tryParse(clean.length == 6 ? 'FF$clean' : clean, radix: 16);
    return val != null ? Color(val) : fallback;
  }

  String _formatChatTime(int tsMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(tsMs);
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  // ==========================================
  // PROPER LIVE CHAT SECTION (v3.9.37)
  // ==========================================
  Widget _buildChatSection() {
    final theme = ArgonTheme.of(context);
    final roomAccent = _parseHexColor(_service.roomState?.accentHex, theme.accent);
    final currTrack = widget.controller.currentTrack;

    return Column(
      children: [
        Container(
          height: 210,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: theme.surfaceElevated.withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.borderSubtle),
          ),
          child: _service.chatMessages.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.forum_outlined, color: theme.textMuted, size: 24),
                      const SizedBox(height: 6),
                      Text(
                        'No messages yet. Say hello or drop a vibe!',
                        style: TextStyle(fontSize: 11.5, color: theme.textMuted),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  controller: _chatScrollController,
                  itemCount: _service.chatMessages.length,
                  itemBuilder: (ctx, idx) {
                    final msg = _service.chatMessages[idx];
                    final isMine = msg.fromPeerId == _service.myPeerId || msg.fromPeerId == 'local';
                    final initial = msg.username.isNotEmpty ? msg.username[0].toUpperCase() : '?';
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: isMine ? MainAxisAlignment.end : MainAxisAlignment.start,
                        children: [
                          if (!isMine) ...[
                            CircleAvatar(
                              radius: 12,
                              backgroundColor: roomAccent.withValues(alpha: 0.28),
                              child: Text(
                                initial,
                                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: roomAccent),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                              decoration: BoxDecoration(
                                color: isMine
                                    ? roomAccent.withValues(alpha: 0.22)
                                    : theme.surfaceCard.withValues(alpha: 0.9),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isMine
                                      ? roomAccent.withValues(alpha: 0.42)
                                      : theme.borderSubtle,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        msg.username,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          color: roomAccent,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        _formatChatTime(msg.timestampMs),
                                        style: TextStyle(fontSize: 9.5, color: theme.textMuted),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    msg.text,
                                    style: TextStyle(fontSize: 12.5, color: theme.textPrimary),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            if (currTrack != null)
              Tooltip(
                message: 'Share current track to chat',
                child: IconButton(
                  icon: Icon(Icons.music_note_rounded, color: roomAccent, size: 19),
                  onPressed: () {
                    _service.sendChatMessage('🎵 Now vibing to "${currTrack.title}" — ${currTrack.artistName}');
                  },
                ),
              ),
            Expanded(
              child: TextField(
                controller: _chatInputController,
                style: TextStyle(fontSize: 12.5, color: theme.textPrimary),
                decoration: InputDecoration(
                  hintText: 'Message the listening room...',
                  hintStyle: TextStyle(fontSize: 12, color: theme.textMuted),
                  filled: true,
                  fillColor: theme.surfaceElevated.withValues(alpha: 0.45),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onSubmitted: (val) {
                  if (val.trim().isNotEmpty) {
                    _service.sendChatMessage(val);
                    _chatInputController.clear();
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              style: IconButton.styleFrom(backgroundColor: roomAccent, foregroundColor: Colors.black),
              icon: const Icon(Icons.send_rounded, size: 18),
              onPressed: () {
                final txt = _chatInputController.text.trim();
                if (txt.isNotEmpty) {
                  _service.sendChatMessage(txt);
                  _chatInputController.clear();
                }
              },
            ),
          ],
        ),
      ],
    );
  }
}
