import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../pc/pc_service.dart';

const Color _panelBackground = Color(0xFF0D0F12);
const Color _panelSurface = Color(0xFF16191E);
const Color _panelBorder = Color(0xFF2A2E35);
const Color _panelMuted = Color(0xFF9AA1AC);
const Color _accent = Color(0xFF2F86FF);
const Color _green = Color(0xFF43DD82);
const Color _amber = Color(0xFFFFB454);
const Color _red = Color(0xFFFF6B6B);

/// Full-screen overlay with the live PC telemetry: CPU, memory, uptime,
/// power, network and storage. Opened from the status button in the top bar.
class PcStatsPanel extends StatefulWidget {
  const PcStatsPanel({
    super.key,
    required this.service,
    required this.onClose,
    required this.onConnect,
    this.keyboardInset = 0,
  });

  final PcService service;
  final VoidCallback onClose;
  final VoidCallback onConnect;
  final double keyboardInset;

  @override
  State<PcStatsPanel> createState() => _PcStatsPanelState();
}

class _PcStatsPanelState extends State<PcStatsPanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entry;
  late final Animation<double> _fade;
  late final Animation<double> _scale;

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
                    final available = math.max(
                      0.0,
                      constraints.maxHeight - widget.keyboardInset,
                    );
                    final width = math.max(
                      240.0,
                      math.min(constraints.maxWidth - 40, 1040.0),
                    );
                    final height = available < 160
                        ? available
                        : math.min(available - 28, 600.0);
                    final compact = height < 320;

                    return Padding(
                      padding: EdgeInsets.only(bottom: widget.keyboardInset),
                      child: Center(
                        child: ScaleTransition(
                          scale: _scale,
                          child: _frame(width, height, compact),
                        ),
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

  Widget _frame(double width, double height, bool compact) {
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
            _header(compact),
            const Divider(height: 1, color: _panelBorder),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  compact ? 16 : 24,
                  compact ? 12 : 20,
                  compact ? 16 : 24,
                  compact ? 14 : 20,
                ),
                child: _body(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(bool compact) {
    final service = widget.service;
    final telemetry = service.telemetry;
    final connected = service.isConnected;
    final title = telemetry?.machine ?? service.device?.name ?? 'Windows PC';

    return Padding(
      padding: compact
          ? const EdgeInsets.fromLTRB(16, 8, 8, 8)
          : const EdgeInsets.fromLTRB(24, 18, 16, 16),
      child: Row(
        children: [
          Container(
            width: compact ? 36 : 44,
            height: compact ? 36 : 44,
            decoration: BoxDecoration(
              color: _accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(compact ? 11 : 14),
              border: Border.all(color: _accent.withValues(alpha: 0.32)),
            ),
            child: Icon(
              Icons.monitor_heart_outlined,
              color: _accent,
              size: compact ? 18 : 22,
            ),
          ),
          SizedBox(width: compact ? 10 : 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!compact) ...[
                  const Text(
                    'PC STATUS',
                    style: TextStyle(
                      color: _panelMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.8,
                    ),
                  ),
                  const SizedBox(height: 3),
                ],
                Text(
                  connected ? title : 'PC not connected',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: const Color(0xFFF3F5F8),
                    fontSize: compact ? 15 : 19,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                  ),
                ),
              ],
            ),
          ),
          _LiveChip(connected: connected),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Close PC status',
            onPressed: widget.onClose,
            icon: const Icon(Icons.close_rounded, size: 20),
            color: const Color(0xFFC4C9D2),
            visualDensity: compact ? VisualDensity.compact : null,
          ),
        ],
      ),
    );
  }

  Widget _body() {
    final service = widget.service;
    final telemetry = service.telemetry;

    if (!service.isConnected) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionLabel('Live telemetry'),
          const SizedBox(height: 10),
          Text(
            'Connect to your PC to see live CPU, memory, power, network and '
            'storage information here.',
            style: TextStyle(
              color: _panelMuted.withValues(alpha: 0.95),
              fontSize: 13.5,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: widget.onConnect,
            icon: const Icon(Icons.link_rounded, size: 17),
            label: const Text('Open PC connection'),
            style: FilledButton.styleFrom(
              backgroundColor: _accent,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              textStyle: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
            ),
          ),
          if (service.error != null) ...[
            const SizedBox(height: 16),
            _ErrorText(service.error!),
          ],
        ],
      );
    }

    if (telemetry == null) {
      return const _WorkingRow(label: 'Waiting for telemetry from your PC…');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final cardWidth = constraints.maxWidth >= 452
                ? 210.0
                : constraints.maxWidth;

            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _MetricCard(
                  width: cardWidth,
                  icon: Icons.memory_rounded,
                  label: 'CPU',
                  value: '${telemetry.cpuPercent.round()}%',
                  detail: 'Processor load',
                  progress: telemetry.cpuPercent / 100,
                ),
                _MetricCard(
                  width: cardWidth,
                  icon: Icons.developer_board_rounded,
                  label: 'Memory',
                  value: '${telemetry.memoryPercent.round()}%',
                  detail:
                      '${_formatBytes(telemetry.memoryUsedBytes)} of '
                      '${_formatBytes(telemetry.memoryTotalBytes)}',
                  progress: telemetry.memoryPercent / 100,
                ),
                _MetricCard(
                  width: cardWidth,
                  icon: Icons.schedule_rounded,
                  label: 'Uptime',
                  value: _formatUptime(telemetry.uptimeSeconds),
                  detail: 'Since the last boot',
                ),
                _MetricCard(
                  width: cardWidth,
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
            );
          },
        ),
        if (telemetry.drives.isNotEmpty) ...[
          const SizedBox(height: 22),
          const _SectionLabel('Storage'),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final chipWidth = constraints.maxWidth >= 512
                  ? 240.0
                  : constraints.maxWidth;

              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final drive in telemetry.drives)
                    _DriveChip(drive: drive, width: chipWidth),
                ],
              );
            },
          ),
        ],
        const SizedBox(height: 22),
        const _SectionLabel('Machine'),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: _panelSurface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _panelBorder),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.computer_rounded,
                size: 16,
                color: Color(0xFF8C95A2),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  telemetry.os.isEmpty ? telemetry.machine : telemetry.os,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFD7DCE3),
                    fontSize: 12.5,
                  ),
                ),
              ),
              Text(
                'Updated ${_formatClock(telemetry.receivedAt)}',
                style: const TextStyle(
                  color: Color(0xFF6E7683),
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            const Icon(Icons.circle, size: 7, color: _green),
            const SizedBox(width: 7),
            const Expanded(
              child: Text(
                'Updates once per second over your local network.',
                style: TextStyle(color: Color(0xFF6E7683), fontSize: 11.5),
              ),
            ),
            TextButton(
              onPressed: widget.onConnect,
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFAEB5C0),
                textStyle: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              child: const Text('Connection settings'),
            ),
          ],
        ),
        if (service.error != null) ...[
          const SizedBox(height: 12),
          _ErrorText(service.error!),
        ],
      ],
    );
  }
}

class _LiveChip extends StatelessWidget {
  const _LiveChip({required this.connected});

  final bool connected;

  @override
  Widget build(BuildContext context) {
    final color = connected ? _green : _amber;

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
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              boxShadow: connected
                  ? [
                      BoxShadow(
                        color: color.withValues(alpha: 0.5),
                        blurRadius: 6,
                        spreadRadius: 1,
                      ),
                    ]
                  : null,
            ),
          ),
          const SizedBox(width: 7),
          Text(
            connected ? 'Live' : 'Offline',
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.3,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.width,
    required this.icon,
    required this.label,
    required this.value,
    required this.detail,
    this.progress,
  });

  final double width;
  final IconData icon;
  final String label;
  final String value;
  final String detail;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final clamped = progress?.clamp(0.0, 1.0);

    return Container(
      width: width,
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
                  clamped >= 0.88 ? _red : _accent,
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
  const _DriveChip({required this.drive, required this.width});

  final PcDrive drive;
  final double width;

  @override
  Widget build(BuildContext context) {
    final label = drive.label.isEmpty ? 'Local disk' : drive.label;
    final used = (drive.totalBytes - drive.freeBytes).clamp(
      0,
      drive.totalBytes,
    );
    final usedFraction = drive.totalBytes <= 0 ? 0.0 : used / drive.totalBytes;

    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: _panelSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _panelBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(
                Icons.storage_rounded,
                size: 16,
                color: Color(0xFF8C95A2),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${drive.name}  $label',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFE3E7EC),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            '${_formatBytes(drive.freeBytes)} free of '
            '${_formatBytes(drive.totalBytes)}',
            style: const TextStyle(color: Color(0xFF7E8794), fontSize: 10.5),
          ),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: usedFraction,
              minHeight: 4,
              backgroundColor: const Color(0xFF242830),
              valueColor: AlwaysStoppedAnimation<Color>(
                usedFraction >= 0.9 ? _red : _accent,
              ),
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
        color: Color(0xFF8C95A2),
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.6,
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
        const Icon(Icons.error_outline_rounded, color: _red, size: 16),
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
