import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../pc/pc_service.dart';

const _background = Color(0xFF101114);
const _surface = Color(0xFF15171A);
const _border = Color(0xFF2A2D32);
const _muted = Color(0xFF9AA1AC);
const _accent = Color(0xFF2F86FF);
const _green = Color(0xFF43DD82);
const _amber = Color(0xFFFFC16B);
const _red = Color(0xFFFF929B);

bool _useColumns(BuildContext context, double width) =>
    width >= 600 && MediaQuery.textScalerOf(context).scale(14) < 20;

/// Wi-Fi discovery and code pairing. Network addresses are never user inputs.
class PcPanel extends StatefulWidget {
  const PcPanel({super.key, required this.service, required this.onClose});

  final PcService service;
  final VoidCallback onClose;

  @override
  State<PcPanel> createState() => _PcPanelState();
}

class _PcPanelState extends State<PcPanel> with TickerProviderStateMixin {
  late final AnimationController _entry;
  late final Animation<double> _fade;
  late final Animation<double> _scale;
  late final AnimationController _completion;
  late final Animation<double> _exitOpacity;
  late final Animation<double> _exitScale;
  late final Animation<double> _checkOpacity;
  late final Animation<double> _checkScale;
  bool _finishing = false;
  bool _dismissed = false;
  bool _reducedMotion = false;
  Rect? _lastFrame;
  Rect? _completionFrame;
  bool _lastCodeFirst = false;
  String _connectedName = 'your PC';
  final _pin = TextEditingController();
  final _pinFocus = FocusNode();
  final _scroll = ScrollController();
  // Keep the input and its editing state when the keyboard changes the layout.
  final _pairingKey = GlobalKey();
  final _inputKey = GlobalKey();
  bool _hasSearched = false;
  bool _searching = false;
  bool _connecting = false;
  bool _submitting = false;
  bool _showHelp = false;
  String? _localError;
  String? _codeError;

  bool get _busy =>
      _connecting ||
      _submitting ||
      widget.service.state == PcConnectionState.connecting;

  @override
  void initState() {
    super.initState();
    _entry = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..forward();
    _fade = CurvedAnimation(parent: _entry, curve: Curves.easeOut);
    _scale = Tween(begin: 0.97, end: 1.0).animate(_fade);
    _completion =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 1000),
          animationBehavior: AnimationBehavior.preserve,
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed &&
              widget.service.isConnected) {
            _dismiss();
          }
        });
    final exit = _completion.drive(
      CurveTween(curve: const Interval(0.65, 1, curve: Curves.easeInCubic)),
    );
    _exitOpacity = exit.drive(Tween(begin: 1.0, end: 0.0));
    _exitScale = exit.drive(Tween(begin: 1.0, end: 0.96));
    _checkOpacity = _completion.drive(
      CurveTween(curve: const Interval(0, 0.12, curve: Curves.easeOut)),
    );
    _checkScale = _completion
        .drive(
          CurveTween(curve: const Interval(0, 0.24, curve: Curves.easeOutBack)),
        )
        .drive(Tween(begin: 0.8, end: 1.0));
    widget.service.addListener(_onConnectionChanged);
    widget.service.restoreSaved();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onConnectionChanged();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void didUpdateWidget(covariant PcPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service == widget.service) return;
    oldWidget.service.removeListener(_onConnectionChanged);
    _completion.stop();
    _completion.reset();
    _finishing = false;
    _dismissed = false;
    widget.service.addListener(_onConnectionChanged);
    widget.service.restoreSaved();
    _onConnectionChanged();
  }

  void _onConnectionChanged() {
    if (!mounted || _dismissed) return;
    if (!widget.service.isConnected) {
      if (_finishing) {
        _completion.stop();
        _completion.reset();
        setState(() {
          _finishing = false;
          _localError =
              widget.service.error ??
              'Connection was lost. Find your PC to try again.';
        });
      }
      return;
    }
    // Telemetry may notify repeatedly during the celebration. Start only once.
    if (_finishing) return;
    _pinFocus.unfocus();
    _entry.value = 1;
    setState(() {
      _finishing = true;
      _connectedName = widget.service.device?.name ?? 'your PC';
      _completionFrame = _lastFrame;
    });
    _completion.duration = _reducedMotion
        ? const Duration(milliseconds: 250)
        : const Duration(milliseconds: 1000);
    _completion.forward(from: 0);
  }

  void _dismiss() {
    if (!mounted || _dismissed) return;
    _dismissed = true;
    _completion.stop();
    widget.onClose();
  }

  @override
  void dispose() {
    widget.service.removeListener(_onConnectionChanged);
    _entry.dispose();
    _completion.dispose();
    _pin.dispose();
    _pinFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    if (_searching || _busy || widget.service.isDiscovering) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _hasSearched = true;
      _localError = null;
    });
    widget.service.clearError();
    try {
      await widget.service.discover();
    } catch (_) {
      if (mounted) {
        setState(
          () => _localError = 'Could not search Wi-Fi. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _connect(PcDevice device, {bool reconnect = false}) async {
    if (_busy) return;
    _pin.clear();
    _pinFocus.unfocus();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _connecting = true;
      _localError = null;
      _codeError = null;
      _showHelp = false;
    });
    try {
      if (reconnect) {
        await widget.service.reconnectSaved();
      } else {
        await widget.service.connect(device);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _localError =
              'Could not reach this PC. Check Wi-Fi and try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _connecting = false);
        if (widget.service.state == PcConnectionState.pairing) _focusCode();
      }
    }
  }

  void _focusCode() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.service.state != PcConnectionState.pairing) return;
      // EditableText already reveals its caret as the IME animates. Repeated
      // ensureVisible calls here or on metrics changes fight that scrolling.
      _pinFocus.requestFocus();
    });
  }

  Future<void> _pair() async {
    if (_busy || widget.service.state != PcConnectionState.pairing) return;
    if (!RegExp(r'^\d{6}$').hasMatch(_pin.text)) {
      setState(() => _codeError = 'Enter the 6-digit code shown on your PC.');
      _focusCode();
      return;
    }
    setState(() {
      _submitting = true;
      _codeError = null;
    });
    widget.service.clearError();
    try {
      final paired = await widget.service.pair(_pin.text);
      if (!mounted) return;
      if (paired) {
        _pinFocus.unfocus();
        _pin.clear();
      } else {
        setState(() {
          _codeError =
              widget.service.error ??
              'Could not pair. Check the code and try again.';
        });
        _pin.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _pin.text.length,
        );
        _focusCode();
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _codeError = 'Pairing did not finish. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _changePc() async {
    if (_busy) return;
    _pinFocus.unfocus();
    await widget.service.disconnect();
    if (!mounted) return;
    _pin.clear();
    setState(() {
      _codeError = null;
      _localError = null;
      _showHelp = false;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _forget() async {
    final forget = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _surface,
        title: const Text('Forget this PC?'),
        content: const Text('You will need its pairing code to connect again.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Forget'),
          ),
        ],
      ),
    );
    if (forget == true && mounted) await widget.service.forgetSaved();
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: widget.service,
      builder: (context, _) {
        final service = widget.service;
        final pairing =
            service.state == PcConnectionState.pairing && !_connecting;
        final overlay = Stack(
          children: [
            ModalBarrier(
              color: const Color(0xD9000000),
              dismissible: true,
              onDismiss: _dismiss,
              semanticsLabel: 'Close PC connection',
            ),
            Positioned.fill(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final inset = constraints.maxHeight < 180 ? 0.0 : 12.0;
                  var width = math.min(
                    math.max(
                      0.0,
                      constraints.maxWidth -
                          (constraints.maxWidth < 400 ? 12 : 32),
                    ),
                    760.0,
                  );
                  final baseHeight = math.min(
                    math.max(0.0, constraints.maxHeight - inset * 2),
                    460.0,
                  );
                  // Choose the form from the unobstructed viewport, before
                  // focus opens the keyboard. The IME only clips the scroll
                  // viewport; it must not reparent or resize the input.
                  final codeFirst = pairing && baseHeight < 500;
                  var top = (constraints.maxHeight - baseHeight) / 2;
                  var height = math.min(
                    baseHeight,
                    math.max(0.0, constraints.maxHeight - top - keyboard),
                  );
                  // Hiding the keyboard must not expand/recenter the success
                  // card while it is fading away.
                  if (_finishing && _completionFrame != null) {
                    final frame = _completionFrame!;
                    width = math.min(width, frame.width);
                    top = math.min(top, frame.top);
                    height = math.min(
                      frame.height,
                      math.max(0.0, constraints.maxHeight - top - keyboard),
                    );
                  } else if (!_finishing) {
                    _lastFrame = Rect.fromLTWH(0, top, width, height);
                    _lastCodeFirst = codeFirst;
                  }
                  final panel = Padding(
                    padding: EdgeInsets.only(top: top),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Semantics(
                        scopesRoute: true,
                        namesRoute: true,
                        label: 'Connect to your PC',
                        explicitChildNodes: true,
                        child: FocusScope(
                          autofocus: true,
                          child: Container(
                            key: const ValueKey('pc-connection-frame'),
                            width: width,
                            height: height,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0xFF1E2024), _background],
                              ),
                              border: Border.all(color: _border),
                              borderRadius: BorderRadius.circular(
                                (_finishing ? _lastCodeFirst : codeFirst)
                                    ? 16
                                    : 24,
                              ),
                              boxShadow: keyboard > 0
                                  ? null
                                  : const [
                                      BoxShadow(
                                        color: Color(0x66000000),
                                        blurRadius: 36,
                                        offset: Offset(0, 16),
                                      ),
                                    ],
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: MediaQuery.removeViewInsets(
                              context: context,
                              removeBottom: true,
                              child: _finishing
                                  ? _ConnectedConfirmation(
                                      name: _connectedName,
                                      checkScale: reducedMotion
                                          ? const AlwaysStoppedAnimation(1)
                                          : _checkScale,
                                      checkOpacity: reducedMotion
                                          ? const AlwaysStoppedAnimation(1)
                                          : _checkOpacity,
                                    )
                                  : _panelBody(width, pairing, codeFirst),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                  if (_finishing && !reducedMotion) {
                    return ScaleTransition(scale: _exitScale, child: panel);
                  }
                  if (reducedMotion) return panel;
                  return FadeTransition(
                    opacity: _fade,
                    child: ScaleTransition(
                      scale: _scale,
                      alignment: Alignment.topCenter,
                      child: panel,
                    ),
                  );
                },
              ),
            ),
          ],
        );
        if (!_finishing) return overlay;
        return AbsorbPointer(
          child: reducedMotion
              ? overlay
              : FadeTransition(
                  key: const ValueKey('pc-connection-exit'),
                  opacity: _exitOpacity,
                  child: overlay,
                ),
        );
      },
    );
  }

  Widget _panelBody(double width, bool pairing, bool codeFirst) {
    final header = _header(width, true, codeFirst: codeFirst);
    // Wide discovery has independently scrolling columns, not one long page.
    // Pairing keeps its scroll tree stable before/during keyboard animation.
    if (!pairing &&
        !_busy &&
        !widget.service.isConnected &&
        _useColumns(context, width - 24)) {
      return Column(
        children: [
          header,
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: _content(pairing, codeFirst, bounded: true),
            ),
          ),
        ],
      );
    }
    return SingleChildScrollView(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        children: [
          header,
          Padding(
            padding: EdgeInsets.all(codeFirst ? 10 : 12),
            child: _content(pairing, codeFirst),
          ),
        ],
      ),
    );
  }

  Widget _header(double width, bool compact, {bool codeFirst = false}) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        codeFirst
            ? 4
            : compact
            ? 10
            : 18,
        10,
        codeFirst
            ? 4
            : compact
            ? 10
            : 18,
      ),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _border)),
      ),
      child: Row(
        children: [
          if (!codeFirst && width >= 360) ...[
            const _IconBadge(icon: Icons.devices_rounded, size: 42),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  codeFirst ? 'PAIRING CODE' : 'PC CONNECTION',
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 10,
                    letterSpacing: 1.8,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  codeFirst
                      ? 'Pair with ${widget.service.device?.name ?? 'your PC'}'
                      : 'Connect to your PC',
                  maxLines: codeFirst ? 1 : null,
                  overflow: codeFirst ? TextOverflow.ellipsis : null,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: compact ? 17 : 23,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (!codeFirst && width >= 520) ...[
            const _Pill(
              label: 'Wi-Fi + pairing code',
              icon: Icons.wifi_rounded,
              color: _muted,
            ),
            const SizedBox(width: 8),
          ],
          IconButton(
            tooltip: 'Close PC panel',
            visualDensity: VisualDensity.compact,
            onPressed: _dismiss,
            icon: const Icon(Icons.close_rounded, color: _muted, size: 21),
          ),
        ],
      ),
    );
  }

  Widget _content(bool pairing, bool codeFirst, {bool bounded = false}) {
    final service = widget.service;
    if (pairing) {
      return _PairingCard(
        key: _pairingKey,
        inputKey: _inputKey,
        controller: _pin,
        focusNode: _pinFocus,
        pcName: service.device?.name ?? 'your PC',
        compact: codeFirst,
        busy: _submitting,
        error: _codeError ?? service.error,
        onSubmit: _pair,
        onChangePc: _changePc,
        showHelp: _showHelp,
        onHelp: () => setState(() => _showHelp = !_showHelp),
        onChanged: (_) {
          if (_codeError != null) setState(() => _codeError = null);
          service.clearError();
        },
      );
    }
    if (_busy) {
      return _Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _Pill(
              label: 'CONNECTING',
              icon: Icons.wifi_rounded,
              color: _amber,
            ),
            const SizedBox(height: 18),
            Text(service.device?.name ?? 'Your PC', style: _title),
            const SizedBox(height: 8),
            const Text(
              'Opening the connection. Keep Win Deck Agent running on your PC.',
              style: _body,
            ),
            const SizedBox(height: 22),
            const LinearProgressIndicator(
              color: _accent,
              backgroundColor: _border,
              minHeight: 3,
            ),
          ],
        ),
      );
    }
    if (service.isConnected) {
      return _Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _IconBadge(icon: Icons.check_rounded, color: _green),
            const SizedBox(height: 16),
            const Text("You're connected", style: _title),
            const SizedBox(height: 8),
            Text(
              'Your deck is ready to control ${service.device?.name ?? 'your PC'}.',
              style: _body,
            ),
            const SizedBox(height: 18),
            _ActionButton(
              label: 'Go to deck',
              icon: Icons.grid_view_rounded,
              onPressed: _dismiss,
            ),
          ],
        ),
      );
    }
    final searching = _searching || service.isDiscovering;
    final saved = service.savedDevice;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = _useColumns(context, constraints.maxWidth);
        final discovery = _Surface(
          padding: 14,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Eyebrow('DISCOVER ON WI-FI'),
              const SizedBox(height: 8),
              _DiscoveryHeader(
                searching: searching,
                onSearch: _search,
                showDescription: !wide,
              ),
              const SizedBox(height: 12),
              if (searching) ...[
                const LinearProgressIndicator(
                  color: _accent,
                  backgroundColor: _border,
                  minHeight: 3,
                ),
                const SizedBox(height: 14),
                Semantics(
                  liveRegion: true,
                  child: const Text(
                    'Looking for PCs on your Wi-Fi…',
                    style: _body,
                  ),
                ),
                if (service.devices.isNotEmpty) const SizedBox(height: 14),
              ],
              if (service.devices.isNotEmpty)
                LayoutBuilder(
                  builder: (context, constraints) {
                    final columns =
                        constraints.maxWidth >= 620 &&
                            MediaQuery.textScalerOf(context).scale(14) < 20
                        ? 2
                        : 1;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            '${service.devices.length} ${service.devices.length == 1 ? 'PC' : 'PCs'} found',
                            style: const TextStyle(color: _green, fontSize: 12),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            for (final device in service.devices)
                              SizedBox(
                                width:
                                    (constraints.maxWidth -
                                        (columns - 1) * 10) /
                                    columns,
                                child: _DeviceTile(
                                  key: ValueKey('discovered-${device.address}'),
                                  device: device,
                                  trusted: saved == device,
                                  onTap: () => _connect(device),
                                ),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                )
              else if (!searching)
                _EmptyDiscovery(searched: _hasSearched),
            ],
          ),
        );
        final primary = Column(
          key: const ValueKey('pc-discovery-column'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            discovery,
            if (_localError ?? service.error case final error?) ...[
              const SizedBox(height: 12),
              _ErrorNotice(error),
            ],
          ],
        );
        final secondary = Column(
          key: const ValueKey('pc-details-column'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (saved != null)
              _Surface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _Eyebrow('YOUR PAIRED PC'),
                    const SizedBox(height: 12),
                    _DeviceTile(
                      device: saved,
                      trusted: true,
                      onTap: searching
                          ? null
                          : () => _connect(saved, reconnect: true),
                      action: 'Reconnect',
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: searching ? null : _forget,
                        child: const Text(
                          'Forget this PC',
                          style: TextStyle(color: _muted, fontSize: 12),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else if (wide && !_showHelp)
              const _SetupInstructions(),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _showHelp = !_showHelp),
                icon: Icon(
                  _showHelp
                      ? Icons.expand_less_rounded
                      : Icons.help_outline_rounded,
                  size: 17,
                ),
                label: Text(
                  _showHelp ? 'Hide connection tips' : "Can't find your PC?",
                ),
                style: TextButton.styleFrom(foregroundColor: _muted),
              ),
            ),
            if (_showHelp) const _ConnectionHelp(),
          ],
        );
        return _ConnectionColumns(
          primary: primary,
          secondary: secondary,
          bounded: bounded,
          primaryScroll: _scroll,
        );
      },
    );
  }
}

const _title = TextStyle(
  color: Color(0xFFF3F6FB),
  fontSize: 20,
  fontWeight: FontWeight.w600,
  letterSpacing: -0.3,
);
const _body = TextStyle(color: _muted, fontSize: 13, height: 1.5);

/// Use horizontal space for secondary tasks; only long lists scroll on wide
/// screens. Width/text scale, never keyboard height, choose the arrangement.
class _ConnectionColumns extends StatelessWidget {
  const _ConnectionColumns({
    required this.primary,
    required this.secondary,
    this.bounded = false,
    this.primaryScroll,
  });
  final Widget primary;
  final Widget secondary;
  final bool bounded;
  final ScrollController? primaryScroll;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (!_useColumns(context, constraints.maxWidth)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [primary, const SizedBox(height: 12), secondary],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: bounded
                ? SingleChildScrollView(
                    controller: primaryScroll,
                    child: primary,
                  )
                : primary,
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: bounded
                ? SingleChildScrollView(child: secondary)
                : secondary,
          ),
        ],
      );
    },
  );
}

class _SetupInstructions extends StatelessWidget {
  const _SetupInstructions();

  @override
  Widget build(BuildContext context) => const _Surface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Eyebrow('ON YOUR PC'),
        SizedBox(height: 12),
        _GuideStep(
          number: '1',
          title: 'Open Win Deck Agent',
          detail: 'Keep your phone and PC on the same Wi-Fi.',
        ),
        SizedBox(height: 16),
        _GuideStep(
          number: '2',
          title: 'Have your code ready',
          detail: 'Select your PC, then enter its 6-digit pairing code.',
        ),
      ],
    ),
  );
}

class _Surface extends StatelessWidget {
  const _Surface({required this.child, this.padding = 16});
  final Widget child;
  final double padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(padding),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF1F2226), _surface],
      ),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: _border),
    ),
    child: child,
  );
}

class _ConnectedConfirmation extends StatelessWidget {
  const _ConnectedConfirmation({
    required this.name,
    required this.checkScale,
    required this.checkOpacity,
  });
  final String name;
  final Animation<double> checkScale;
  final Animation<double> checkOpacity;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    label: 'Connected to $name. Opening your deck.',
    child: LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 220;
        final badge = FadeTransition(
          opacity: checkOpacity,
          child: ScaleTransition(
            scale: checkScale,
            child: Container(
              width: compact ? 48 : 76,
              height: compact ? 48 : 76,
              decoration: BoxDecoration(
                color: _green.withValues(alpha: 0.12),
                shape: BoxShape.circle,
                border: Border.all(color: _green.withValues(alpha: 0.4)),
              ),
              child: Icon(
                Icons.check_rounded,
                color: _green,
                size: compact ? 28 : 44,
              ),
            ),
          ),
        );
        final message = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: compact
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            const Text("You're connected", style: _title),
            const SizedBox(height: 6),
            Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: compact ? TextAlign.left : TextAlign.center,
              style: const TextStyle(color: _muted, fontSize: 13),
            ),
            const SizedBox(height: 10),
            const Text(
              'Opening your deck…',
              style: TextStyle(color: _green, fontSize: 12),
            ),
          ],
        );
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              padding: EdgeInsets.all(compact ? 16 : 24),
              child: Center(
                child: compact
                    ? Row(
                        children: [
                          badge,
                          const SizedBox(width: 16),
                          Expanded(child: message),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [badge, const SizedBox(height: 20), message],
                      ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _GuideStep extends StatelessWidget {
  const _GuideStep({
    required this.number,
    required this.title,
    required this.detail,
  });
  final String number;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 25,
        height: 25,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _accent.withValues(alpha: 0.14),
          shape: BoxShape.circle,
        ),
        child: Text(
          number,
          style: const TextStyle(
            color: _accent,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              detail,
              style: const TextStyle(color: _muted, fontSize: 12, height: 1.4),
            ),
          ],
        ),
      ),
    ],
  );
}

class _EmptyDiscovery extends StatelessWidget {
  const _EmptyDiscovery({required this.searched});
  final bool searched;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: _background.withValues(alpha: 0.5),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          searched ? Icons.wifi_off_rounded : Icons.desktop_windows_outlined,
          color: _muted,
          size: 28,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                searched ? 'No PCs found yet' : 'Your PC will appear here',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                searched
                    ? 'Check Wi-Fi and keep the agent open, then search again.'
                    : 'Tap Find my PC to look on your Wi-Fi.',
                style: const TextStyle(
                  color: _muted,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _DiscoveryHeader extends StatelessWidget {
  const _DiscoveryHeader({
    required this.searching,
    required this.onSearch,
    this.showDescription = true,
  });
  final bool searching;
  final VoidCallback onSearch;
  final bool showDescription;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final horizontal =
          constraints.maxWidth >= 370 &&
          MediaQuery.textScalerOf(context).scale(14) < 20;
      final action = _ActionButton(
        label: searching ? 'Searching…' : 'Find my PC',
        icon: searching
            ? Icons.wifi_tethering_rounded
            : Icons.wifi_find_rounded,
        onPressed: searching ? null : onSearch,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (horizontal)
            Row(
              children: [
                const Expanded(child: Text('Nearby PCs', style: _title)),
                const SizedBox(width: 12),
                action,
              ],
            )
          else
            const Text('Nearby PCs', style: _title),
          if (showDescription) ...[
            const SizedBox(height: 8),
            const Text(
              'Open Win Deck Agent on your PC and connect both devices to the same Wi-Fi.',
              style: _body,
            ),
          ],
          if (!horizontal) ...[const SizedBox(height: 16), action],
        ],
      );
    },
  );
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({
    super.key,
    required this.device,
    required this.onTap,
    this.trusted = false,
    this.action,
  });
  final PcDevice device;
  final VoidCallback? onTap;
  final bool trusted;
  final String? action;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    label: '${action ?? 'Select'} ${device.name}',
    child: Material(
      color: _background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: _border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              const _IconBadge(icon: Icons.desktop_windows_rounded, size: 38),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      trusted
                          ? 'Paired with this phone'
                          : 'Available over Wi-Fi',
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 11.5,
                        height: 1.4,
                      ),
                    ),
                    if (action != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        action!,
                        style: const TextStyle(
                          color: _accent,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                trusted ? Icons.link_rounded : Icons.chevron_right_rounded,
                color: _accent,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _PairingCard extends StatelessWidget {
  const _PairingCard({
    super.key,
    required this.inputKey,
    required this.controller,
    required this.focusNode,
    required this.pcName,
    required this.compact,
    required this.busy,
    required this.error,
    required this.onSubmit,
    required this.onChangePc,
    required this.onChanged,
    required this.showHelp,
    required this.onHelp,
  });

  final GlobalKey inputKey;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String pcName;
  final bool compact;
  final bool busy;
  final String? error;
  final VoidCallback onSubmit;
  final VoidCallback onChangePc;
  final ValueChanged<String> onChanged;
  final bool showHelp;
  final VoidCallback onHelp;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = _useColumns(context, constraints.maxWidth);
      final form = _Surface(
        padding: compact ? 10 : 20,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!compact) ...[
              const _Eyebrow('02 / PAIR YOUR PHONE'),
              const SizedBox(height: 14),
              Row(
                children: [
                  const _IconBadge(
                    icon: Icons.lock_outline_rounded,
                    color: _green,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('One code. Your PC.', style: _title),
                        const SizedBox(height: 4),
                        Text(
                          'Pair with $pcName',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: _body,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ],
            LayoutBuilder(
              builder: (context, constraints) {
                final horizontal =
                    constraints.maxWidth >= 450 &&
                    MediaQuery.textScalerOf(context).scale(14) < 21;
                return Flex(
                  direction: horizontal ? Axis.horizontal : Axis.vertical,
                  crossAxisAlignment: horizontal
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.stretch,
                  children: [
                    Flexible(
                      flex: horizontal ? 1 : 0,
                      child: TextField(
                        key: inputKey,
                        controller: controller,
                        focusNode: focusNode,
                        cursorColor: _accent,
                        readOnly: busy,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.done,
                        autofillHints: const [AutofillHints.oneTimeCode],
                        autocorrect: false,
                        enableSuggestions: false,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(6),
                        ],
                        onChanged: onChanged,
                        onSubmitted: (_) => onSubmit(),
                        // A phone's code-first form already supplies its own
                        // padding. Extra reveal padding wastes the last visible
                        // line above a tall keyboard at large text scales.
                        scrollPadding: compact
                            ? EdgeInsets.zero
                            : const EdgeInsets.all(8),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 7,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                        decoration: InputDecoration(
                          labelText: 'Pairing code',
                          hintText: '000000',
                          labelStyle: const TextStyle(
                            color: _muted,
                            fontSize: 13,
                            letterSpacing: 0,
                          ),
                          hintStyle: const TextStyle(
                            color: Color(0xFF646B76),
                            letterSpacing: 7,
                          ),
                          filled: true,
                          fillColor: _background,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 16,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(13),
                            borderSide: BorderSide(
                              color: error == null ? _border : _red,
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(13),
                            borderSide: BorderSide(
                              color: error == null ? _accent : _red,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: horizontal ? 12 : 0,
                      height: horizontal ? 0 : 12,
                    ),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: controller,
                      builder: (context, value, _) => _ActionButton(
                        label: busy ? 'Pairing…' : 'Pair & connect',
                        icon: busy
                            ? Icons.hourglass_top_rounded
                            : Icons.link_rounded,
                        onPressed: busy || value.text.length != 6
                            ? null
                            : onSubmit,
                      ),
                    ),
                  ],
                );
              },
            ),
            if (error != null) ...[
              const SizedBox(height: 12),
              _ErrorNotice(error!),
            ],
            if (busy) ...[
              const SizedBox(height: 14),
              const LinearProgressIndicator(
                color: _accent,
                backgroundColor: _border,
                minHeight: 3,
              ),
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: const Text(
                  'Checking the code with your PC…',
                  style: _body,
                ),
              ),
            ],
            if (!compact) ...[
              const SizedBox(height: 14),
              const Text(
                'Enter the 6-digit code from Connection in the Windows agent.',
                style: _body,
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                TextButton.icon(
                  onPressed: busy ? null : onChangePc,
                  style: TextButton.styleFrom(foregroundColor: _accent),
                  icon: const Icon(Icons.arrow_back_rounded, size: 16),
                  label: const Text('Choose another PC'),
                ),
                TextButton(
                  onPressed: onHelp,
                  style: TextButton.styleFrom(foregroundColor: _muted),
                  child: Text(showHelp ? 'Hide code help' : "Where's my code?"),
                ),
              ],
            ),
            if (showHelp && !wide) ...[
              const SizedBox(height: 8),
              const Text(
                'On your PC, open Win Deck Agent → Connection → Show pairing code. '
                'You can also choose “Show pairing code…” from its tray icon.',
                style: _body,
              ),
            ],
            if (!compact) ...[
              const SizedBox(height: 12),
              const Text(
                'Pair only with a PC you trust. Your phone will remember this pairing.',
                style: TextStyle(color: _muted, fontSize: 11.5, height: 1.5),
              ),
            ],
          ],
        ),
      );
      if (!wide) return form;
      return _ConnectionColumns(
        primary: KeyedSubtree(
          key: const ValueKey('pc-pairing-form'),
          child: form,
        ),
        secondary: _PairingInstructions(showHelp: showHelp),
      );
    },
  );
}

class _PairingInstructions extends StatelessWidget {
  const _PairingInstructions({required this.showHelp});
  final bool showHelp;

  @override
  Widget build(BuildContext context) => _Surface(
    child: Column(
      key: const ValueKey('pc-code-instructions'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Eyebrow('ON YOUR PC'),
        const SizedBox(height: 12),
        const Text(
          'Find your pairing code',
          style: TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Win Deck Agent → Connection → Show pairing code',
          style: _body,
        ),
        if (showHelp) ...[
          const SizedBox(height: 10),
          const Text(
            'You can also choose “Show pairing code…” from the agent’s tray icon. '
            'If a code expires, show a new one and try again.',
            style: _body,
          ),
        ],
        const SizedBox(height: 16),
        const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.lock_outline_rounded, color: _muted, size: 16),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Pair only with a PC you trust. This phone will remember it.',
                style: TextStyle(color: _muted, fontSize: 11.5, height: 1.5),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _ConnectionHelp extends StatelessWidget {
  const _ConnectionHelp();

  @override
  Widget build(BuildContext context) => const _Surface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'A quick connection checklist',
          style: TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        SizedBox(height: 16),
        _GuideStep(
          number: '1',
          title: 'Keep the agent open',
          detail: 'Start Win Deck Agent on your Windows PC.',
        ),
        SizedBox(height: 14),
        _GuideStep(
          number: '2',
          title: 'Use the same Wi-Fi',
          detail: 'Avoid guest networks or VPNs that block local devices.',
        ),
        SizedBox(height: 14),
        _GuideStep(
          number: '3',
          title: 'Allow local discovery',
          detail: 'Allow Win Deck Agent through Windows Firewall on your private network, then search again.',
        ),
      ],
    ),
  );
}

class _ErrorNotice extends StatelessWidget {
  const _ErrorNotice(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _red.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _red.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded, size: 17, color: _red),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: _red, fontSize: 12.5, height: 1.4),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Eyebrow extends StatelessWidget {
  const _Eyebrow(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      color: _muted,
      fontSize: 10,
      fontWeight: FontWeight.w600,
      letterSpacing: 1.2,
    ),
  );
}

class _IconBadge extends StatelessWidget {
  const _IconBadge({required this.icon, this.size = 42, this.color = _accent});
  final IconData icon;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(size * 0.29),
      border: Border.all(color: color.withValues(alpha: 0.25)),
    ),
    child: Icon(icon, color: color, size: size * 0.5),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.icon, this.color = _accent});
  final String label;
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: color.withValues(alpha: 0.18)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.icon,
    required this.onPressed,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: onPressed,
    icon: Icon(icon, size: 18),
    label: Text(label),
    style: FilledButton.styleFrom(
      backgroundColor: const Color(0xFF125DF4),
      foregroundColor: Colors.white,
      disabledBackgroundColor: const Color(0xFF25282D),
      disabledForegroundColor: const Color(0xFF7E8792),
      minimumSize: const Size(0, 46),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      textStyle: Theme.of(context).textTheme.labelLarge
          ?.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );
}
