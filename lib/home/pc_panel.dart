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

/// Full-screen overlay for discovering, pairing with and connecting to the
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

    widget.service.restoreSaved();
  }

  @override
  void dispose() {
    _pinController.dispose();
    _addressController.dispose();
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Read the inset here rather than in HomeScreen so the keyboard animation
    // only rebuilds this panel, not the whole deck behind it (which made the
    // keyboard feel laggy when a text field was focused).
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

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
                      constraints.maxHeight - keyboardInset,
                    );
                    final width = math.min(
                      constraints.maxWidth *
                          (constraints.maxWidth < 400 ? 0.96 : 0.94),
                      1040.0,
                    );
                    final height = available < 160
                        ? available
                        : math.min(available - 28, 600.0);
                    final compact = height < 320 || width < 380;

                    return Padding(
                      padding: EdgeInsets.only(bottom: keyboardInset),
                      child: Center(
                        child: ScaleTransition(
                          scale: _scale,
                          child: _frame(
                            width,
                            height,
                            compact,
                            keyboardInset > 0,
                          ),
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

  Widget _frame(double width, double height, bool compact, bool keyboardOpen) {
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
        // The 50px shadow is re-rasterised every frame while the panel is
        // resizing for the keyboard, which made typing feel sluggish. Drop it
        // while the keyboard is up; it is hidden behind the IME anyway.
        boxShadow: keyboardOpen
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.55),
                  blurRadius: 50,
                  offset: const Offset(0, 24),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: MediaQuery.removeViewInsets(
          context: context,
          removeBottom: true,
          child: SingleChildScrollView(
            child: Column(
              children: [
                _header(compact, width),
                const Divider(height: 1, color: _panelBorder),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    compact ? 16 : 24,
                    compact ? 12 : 20,
                    compact ? 16 : 24,
                    compact ? 14 : 20,
                  ),
                  child: _setupBody(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(bool compact, double width) {
    final name = widget.service.device?.name;
    final status = _statusLabel(widget.service.state);

    return Padding(
      padding: compact
          ? const EdgeInsets.fromLTRB(16, 8, 8, 8)
          : const EdgeInsets.fromLTRB(24, 18, 16, 16),
      child: Row(
        children: [
          if (width >= 300) ...[
            Container(
              width: compact ? 36 : 44,
              height: compact ? 36 : 44,
              decoration: BoxDecoration(
                color: _accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(compact ? 11 : 14),
                border: Border.all(color: _accent.withValues(alpha: 0.32)),
              ),
              child: Icon(
                Icons.computer_rounded,
                color: _accent,
                size: compact ? 18 : 22,
              ),
            ),
            SizedBox(width: compact ? 10 : 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!compact) ...[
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
                ],
                Text(
                  name == null ? 'Connect to your PC' : 'Connect to $name',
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
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width * 0.32),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: _StatusChip(label: status, state: widget.service.state),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Close PC panel',
            onPressed: widget.onClose,
            icon: const Icon(Icons.close_rounded, size: 20),
            color: const Color(0xFFC4C9D2),
            visualDensity: compact ? VisualDensity.compact : null,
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
        _InputWithAction(
          input: TextField(
            controller: _addressController,
            onSubmitted: (_) => _connectManual(),
            style: const TextStyle(fontSize: 14),
            decoration: _inputDecoration(
              hint: '192.168.1.25 or 192.168.1.25:47800',
              icon: Icons.lan_outlined,
            ),
          ),
          action: _PrimaryButton(
            icon: Icons.arrow_forward_rounded,
            label: 'Connect',
            onPressed: connecting ? null : _connectManual,
          ),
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
              const Expanded(
                child: Text(
                  'Pair this phone',
                  style: TextStyle(
                    color: Color(0xFFF3E5CE),
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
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
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 330),
            child: _InputWithAction(
              input: TextField(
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
              action: _PrimaryButton(
                icon: Icons.lock_open_rounded,
                label: 'Pair',
                onPressed: onSubmit,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InputWithAction extends StatelessWidget {
  const _InputWithAction({required this.input, required this.action});

  final Widget input;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final textSize = MediaQuery.textScalerOf(context).scale(14);
    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal = constraints.maxWidth >= 190 + textSize * 5;
        return Flex(
          direction: horizontal ? Axis.horizontal : Axis.vertical,
          crossAxisAlignment: horizontal
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.stretch,
          children: [
            if (horizontal) Expanded(child: input) else input,
            const SizedBox(width: 10, height: 8),
            action,
          ],
        );
      },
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
        Flexible(
          child: Text(
            label,
            style: const TextStyle(color: Color(0xFFAEB5C0), fontSize: 12.5),
          ),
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
