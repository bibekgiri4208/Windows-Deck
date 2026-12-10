import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../pc/pc_service.dart';

const Color _panelBackground = Color(0xFF0D0F12);
const Color _panelSurface = Color(0xFF16191E);
const Color _panelBorder = Color(0xFF2A2E35);
const Color _panelMuted = Color(0xFF9AA1AC);
const Color _pcGreen = Color(0xFF43DD82);
const Color _pcAmber = Color(0xFFFFB454);
const Color _pcRed = Color(0xFFFF6B6B);

/// Full-screen overlay for discovering, pairing with and controlling the
/// WinDeck Agent running on the PC.
class PcPanel extends StatefulWidget {
  const PcPanel({super.key, required this.service, required this.onClose});

  final PcService service;
  final VoidCallback onClose;

  @override
  State<PcPanel> createState() => _PcPanelState();
}

class _PcPanelState extends State<PcPanel> with SingleTickerProviderStateMixin {
  late final AnimationController _entry;
  late final Animation<double> _fade;
  late final Animation<double> _scale;

  final TextEditingController _pinController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();

  String? _busyAction;
  String? _actionError;

  @override
  void initState() {
    super.initState();
    _entry = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..forward();
    _fade = CurvedAnimation(parent: _entry, curve: Curves.easeOut);
    _scale = Tween<double>(
      begin: 0.95,
      end: 1,
    ).animate(CurvedAnimation(parent: _entry, curve: Curves.easeOutCubic));

    widget.service.setTelemetryEnabled(true);
    widget.service.restoreSaved();
  }

  @override
  void dispose() {
    widget.service.setTelemetryEnabled(false);
    _pinController.dispose();
    _addressController.dispose();
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.service,
      builder: (context, _) {
        return FadeTransition(
          opacity: _fade,
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onClose,
                  child: const ColoredBox(color: Color(0xC2000000)),
                ),
              ),
              Positioned.fill(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = math.min(constraints.maxWidth - 40, 1040.0);
                    final height = math.min(constraints.maxHeight - 28, 600.0);

                    return Center(
                      child: ScaleTransition(
                        scale: _scale,
                        child: _frame(width, height),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _frame(double width, double height) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF171A1F), _panelBackground],
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: _panelBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.55),
            blurRadius: 50,
            offset: const Offset(0, 24),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: Column(
          children: [
            _header(),
            const Divider(height: 1, color: _panelBorder),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                child: widget.service.isConnected
                    ? _connectedBody()
                    : _setupBody(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    final connected = widget.service.isConnected;
    final name = widget.service.device?.name;
    final status = _statusLabel(widget.service.state);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 16, 16),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: _accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _accent.withValues(alpha: 0.32)),
            ),
            child: const Icon(Icons.computer_rounded, color: _accent, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'PC CONNECTION',
                  style: TextStyle(
                    color: _panelMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.8,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  connected
                      ? (name ?? 'Windows PC')
                      : (name == null
                            ? 'Connect to your PC'
                            : 'Connect to $name'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFF3F5F8),
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                  ),
                ),
              ],
            ),
          ),
          _StatusChip(label: status, state: widget.service.state),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Close PC panel',
            onPressed: widget.onClose,
            icon: const Icon(Icons.close_rounded, size: 20),
            color: const Color(0xFFC4C9D2),
          ),
        ],
      ),
    );
  }

  Widget _setupBody() {
    final service = widget.service;
    final discovering = service.state == PcConnectionState.discovering;
    final connecting = service.state == PcConnectionState.connecting;
    final pairing = service.state == PcConnectionState.pairing;
    final saved = service.savedDevice;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Start the WinDeck Agent on your Windows PC, then keep both devices '
          'on the same Wi-Fi network.',
          style: TextStyle(
            color: _panelMuted.withValues(alpha: 0.95),
            fontSize: 13.5,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _PrimaryButton(
              icon: discovering
                  ? Icons.hourglass_top_rounded
                  : Icons.wifi_find_rounded,
              label: discovering ? 'Searching…' : 'Find my PC',
              onPressed: discovering ? null : service.discover,
            ),
            if (saved != null)
              _SecondaryButton(
                icon: Icons.link_rounded,
                label: 'Reconnect to ${saved.name}',
                onPressed: connecting ? null : _reconnect,
              ),
            if (saved != null)
              _GhostButton(label: 'Forget', onPressed: service.forgetSaved),
          ],
        ),
        if (service.devices.isNotEmpty) ...[
          const SizedBox(height: 22),
          const _SectionLabel('Found on your network'),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final device in service.devices)
                _DeviceTile(
                  device: device,
                  onTap: connecting ? null : () => service.connect(device),
                ),
            ],
          ),
        ],
        if (pairing) ...[
          const SizedBox(height: 22),
          _PairingCard(controller: _pinController, onSubmit: _pair),
        ],
        const SizedBox(height: 22),
        const _SectionLabel('Connect by address'),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 42,
                child: TextField(
                  controller: _addressController,
                  onSubmitted: (_) => _connectManual(),
                  style: const TextStyle(fontSize: 14),
                  decoration: _inputDecoration(
                    hint: '192.168.1.25 or 192.168.1.25:47800',
                    icon: Icons.lan_outlined,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              height: 42,
              child: _PrimaryButton(
                icon: Icons.arrow_forward_rounded,
                label: 'Connect',
                onPressed: connecting ? null : _connectManual,
              ),
            ),
          ],
        ),
        if (connecting) ...[
          const SizedBox(height: 18),
          const _WorkingRow(label: 'Opening a secure connection…'),
        ],
        if (service.error != null) ...[
          const SizedBox(height: 16),
          _ErrorText(service.error!),
        ],
      ],
    );
  }

  Widget _connectedBody() {
    final service = widget.service;
    final telemetry = service.telemetry;

    if (telemetry == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _WorkingRow(label: 'Connected. Waiting for telemetry…'),
          if (service.error != null) ...[
            const SizedBox(height: 16),
            _ErrorText(service.error!),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _MetricCard(
              icon: Icons.memory_rounded,
              label: 'CPU',
              value: '${telemetry.cpuPercent.round()}%',
              detail: 'Processor load',
              progress: telemetry.cpuPercent / 100,
            ),
            _MetricCard(
              icon: Icons.developer_board_rounded,
              label: 'Memory',
              value: '${telemetry.memoryPercent.round()}%',
              detail:
                  '${_formatBytes(telemetry.memoryUsedBytes)} of '
                  '${_formatBytes(telemetry.memoryTotalBytes)}',
              progress: telemetry.memoryPercent / 100,
            ),
            _MetricCard(
              icon: Icons.schedule_rounded,
              label: 'Uptime',
              value: _formatUptime(telemetry.uptimeSeconds),
              detail: 'Since the last boot',
            ),
            _MetricCard(
              icon: telemetry.batteryPresent
                  ? Icons.battery_charging_full_rounded
                  : Icons.power_rounded,
              label: 'Power',
              value: telemetry.batteryPresent
                  ? '${telemetry.batteryPercent ?? '--'}%'
                  : 'AC',
              detail: telemetry.batteryPresent
                  ? (telemetry.charging ? 'Charging' : 'On battery')
                  : 'Desktop power',
            ),
          ],
        ),
        if (telemetry.drives.isNotEmpty) ...[
          const SizedBox(height: 22),
          const _SectionLabel('Storage'),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final drive in telemetry.drives) _DriveChip(drive: drive),
            ],
          ),
        ],
        const SizedBox(height: 22),
        Row(
          children: [
            const Expanded(child: _SectionLabel('Controls')),
            Text(
              '${telemetry.machine} · ${_formatClock(telemetry.receivedAt)}',
              style: const TextStyle(color: Color(0xFF6E7683), fontSize: 11.5),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _ActionButton(
              icon: Icons.skip_previous_rounded,
              label: 'Previous',
              busy: _busyAction == 'previous',
              onPressed: () => _run('previous', () => service.media('prev')),
            ),
            _ActionButton(
              icon: Icons.play_arrow_rounded,
              label: 'Play / Pause',
              busy: _busyAction == 'play',
              onPressed: () => _run('play', () => service.media('playpause')),
            ),
            _ActionButton(
              icon: Icons.skip_next_rounded,
              label: 'Next',
              busy: _busyAction == 'next',
              onPressed: () => _run('next', () => service.media('next')),
            ),
            _ActionButton(
              icon: Icons.volume_down_rounded,
              label: 'Volume −',
              busy: _busyAction == 'volumedown',
              onPressed: () =>
                  _run('volumedown', () => service.media('volumedown')),
            ),
            _ActionButton(
              icon: Icons.volume_off_rounded,
              label: 'Mute',
              busy: _busyAction == 'mute',
              onPressed: () => _run('mute', () => service.media('mute')),
            ),
            _ActionButton(
              icon: Icons.volume_up_rounded,
              label: 'Volume +',
              busy: _busyAction == 'volumeup',
              onPressed: () =>
                  _run('volumeup', () => service.media('volumeup')),
            ),
            _ActionButton(
              icon: Icons.folder_open_rounded,
              label: 'Explorer',
              busy: _busyAction == 'explorer',
              onPressed: () =>
                  _run('explorer', () => service.launch('explorer')),
            ),
            _ActionButton(
              icon: Icons.monitor_heart_outlined,
              label: 'Task Manager',
              busy: _busyAction == 'taskmgr',
              onPressed: () => _run('taskmgr', () => service.launch('taskmgr')),
            ),
            _ActionButton(
              icon: Icons.lock_rounded,
              label: 'Lock PC',
              busy: _busyAction == 'lock',
              onPressed: () => _run('lock', service.lockPc),
            ),
            _ActionButton(
              icon: Icons.bedtime_rounded,
              label: 'Sleep',
              busy: _busyAction == 'sleep',
              onPressed: () => _run('sleep', service.sleepPc),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Actions are sent directly to your PC over the local network.',
                style: TextStyle(color: Color(0xFF6E7683), fontSize: 11.5),
              ),
            ),
            _GhostButton(
              label: 'Disconnect',
              onPressed: widget.service.disconnect,
            ),
          ],
        ),
        if (_actionError != null || widget.service.error != null) ...[
          const SizedBox(height: 12),
          _ErrorText(_actionError ?? widget.service.error!),
        ],
      ],
    );
  }

  Future<void> _run(String label, Future<bool> Function() action) async {
    if (_busyAction != null) return;

    setState(() {
      _busyAction = label;
      _actionError = null;
    });

    final success = await action();
    if (!mounted) return;

    setState(() {
      _busyAction = null;
      if (!success) {
        _actionError = widget.service.error ?? 'The PC did not answer.';
      }
    });
  }

  Future<void> _reconnect() async {
    final connected = await widget.service.reconnectSaved();
    if (!mounted || connected) return;
    if (widget.service.state == PcConnectionState.pairing) {
      _pinController.clear();
    }
  }

  Future<void> _pair() async {
    final ok = await widget.service.pair(_pinController.text);
    if (ok && mounted) {
      _pinController.clear();
    }
  }

  void _connectManual() {
    final raw = _addressController.text.trim();
    if (raw.isEmpty) return;

    var value = raw;
    if (value.contains('://')) value = value.split('://').last;
    value = value.split('/').first;

    var host = value;
    var port = PcService.defaultPort;
    final colon = value.lastIndexOf(':');
    if (colon > 0) {
      host = value.substring(0, colon);
      port = int.tryParse(value.substring(colon + 1)) ?? port;
    }

    if (host.isEmpty) return;
    widget.service.connect(PcDevice(name: host, host: host, port: port));
  }
}

const Color _accent = Color(0xFF2F86FF);

String _statusLabel(PcConnectionState state) {
  switch (state) {
    case PcConnectionState.connected:
      return 'ONLINE';
    case PcConnectionState.discovering:
      return 'SEARCHING';
    case PcConnectionState.connecting:
      return 'CONNECTING';
    case PcConnectionState.pairing:
      return 'PAIRING';
    case PcConnectionState.idle:
      return 'OFFLINE';
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.state});

  final String label;
  final PcConnectionState state;

  @override
  Widget build(BuildContext context) {
    final color = switch (state) {
      PcConnectionState.connected => _pcGreen,
      PcConnectionState.discovering ||
      PcConnectionState.connecting ||
      PcConnectionState.pairing => _pcAmber,
      PcConnectionState.idle => const Color(0xFF7B838F),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label.toUpperCase(),
      style: const TextStyle(
        color: Color(0xFF7E8794),
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.6,
      ),
    );
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({required this.device, required this.onTap});

  final PcDevice device;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _panelSurface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 244,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _panelBorder),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: _accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.desktop_windows_rounded,
                  color: _accent,
                  size: 18,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      device.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFEDF0F4),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      device.address,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF7E8794),
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xFF6E7683),
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PairingCard extends StatelessWidget {
  const _PairingCard({required this.controller, required this.onSubmit});

  final TextEditingController controller;
  final Future<void> Function() onSubmit;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _pcAmber.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _pcAmber.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.key_rounded, color: _pcAmber, size: 18),
              const SizedBox(width: 8),
              const Text(
                'Pair this phone',
                style: TextStyle(
                  color: Color(0xFFF3E5CE),
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Open “Show pairing code” from the WinDeck Agent tray icon and '
            'enter the 6-digit code below.',
            style: TextStyle(
              color: Color(0xFFB9A98E),
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              SizedBox(
                width: 190,
                height: 42,
                child: TextField(
                  controller: controller,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  onSubmitted: (_) => onSubmit(),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 4,
                  ),
                  decoration: _inputDecoration(hint: '000000'),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                height: 42,
                child: _PrimaryButton(
                  icon: Icons.lock_open_rounded,
                  label: 'Pair',
                  onPressed: onSubmit,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.detail,
    this.progress,
  });

  final IconData icon;
  final String label;
  final String value;
  final String detail;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final clamped = progress?.clamp(0.0, 1.0);

    return Container(
      width: 210,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: _panelSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _panelBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: const Color(0xFF8C95A2)),
              const SizedBox(width: 6),
              Text(
                label.toUpperCase(),
                style: const TextStyle(
                  color: Color(0xFF8C95A2),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFFF3F5F8),
              fontSize: 22,
              fontWeight: FontWeight.w600,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Color(0xFF7E8794), fontSize: 11),
          ),
          if (clamped != null) ...[
            const SizedBox(height: 9),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: clamped,
                minHeight: 4,
                backgroundColor: const Color(0xFF242830),
                valueColor: AlwaysStoppedAnimation<Color>(
                  clamped >= 0.88 ? _pcRed : _accent,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DriveChip extends StatelessWidget {
  const _DriveChip({required this.drive});

  final PcDrive drive;

  @override
  Widget build(BuildContext context) {
    final label = drive.label.isEmpty ? 'Local disk' : drive.label;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: _panelSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _panelBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.storage_rounded, size: 16, color: Color(0xFF8C95A2)),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${drive.name}  $label',
                style: const TextStyle(
                  color: Color(0xFFE3E7EC),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                '${_formatBytes(drive.freeBytes)} free of '
                '${_formatBytes(drive.totalBytes)}',
                style: const TextStyle(
                  color: Color(0xFF7E8794),
                  fontSize: 10.5,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _panelSurface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: busy ? null : onPressed,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 124,
          height: 64,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: busy ? _accent.withValues(alpha: 0.4) : _panelBorder,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (busy)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: _accent,
                  ),
                )
              else
                Icon(icon, size: 20, color: const Color(0xFFD7DCE3)),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFFAEB5C0),
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorkingRow extends StatelessWidget {
  const _WorkingRow({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(
          width: 15,
          height: 15,
          child: CircularProgressIndicator(strokeWidth: 2, color: _accent),
        ),
        const SizedBox(width: 10),
        Text(
          label,
          style: const TextStyle(color: Color(0xFFAEB5C0), fontSize: 12.5),
        ),
      ],
    );
  }
}

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.error_outline_rounded, color: _pcRed, size: 16),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: const TextStyle(
              color: Color(0xFFE7A2A2),
              fontSize: 12,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 17),
      label: Text(label),
      style: FilledButton.styleFrom(
        backgroundColor: _accent,
        foregroundColor: Colors.white,
        disabledBackgroundColor: const Color(0xFF242830),
        disabledForegroundColor: const Color(0xFF7E8794),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      ),
    );
  }
}

class _SecondaryButton extends StatelessWidget {
  const _SecondaryButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 17),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFFD7DCE3),
        side: const BorderSide(color: _panelBorder),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      ),
    );
  }
}

class _GhostButton extends StatelessWidget {
  const _GhostButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: const Color(0xFFAEB5C0),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
      ),
      child: Text(label),
    );
  }
}

InputDecoration _inputDecoration({required String hint, IconData? icon}) {
  return InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: Color(0xFF626A76), fontSize: 13),
    prefixIcon: icon == null
        ? null
        : Icon(icon, size: 17, color: const Color(0xFF7E8794)),
    isDense: true,
    filled: true,
    fillColor: const Color(0xFF121418),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(11),
      borderSide: const BorderSide(color: _panelBorder),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(11),
      borderSide: const BorderSide(color: _accent),
    ),
  );
}

String _formatBytes(int bytes) {
  if (bytes <= 0) return '0 GB';

  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }

  final decimals = value >= 100 || unit <= 1 ? 0 : 1;
  return '${value.toStringAsFixed(decimals)} ${units[unit]}';
}

String _formatUptime(int seconds) {
  if (seconds <= 0) return '—';

  final days = seconds ~/ 86400;
  final hours = (seconds % 86400) ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;

  if (days > 0) return '${days}d ${hours}h';
  if (hours > 0) return '${hours}h ${minutes}m';
  return '${minutes}m';
}

String _formatClock(DateTime time) {
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  final minute = time.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${time.hour < 12 ? 'AM' : 'PM'}';
}
