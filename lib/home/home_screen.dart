import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../pc/pc_service.dart';
import 'battery_service.dart';
import 'pc_panel.dart';
import 'pc_status_panel.dart';

const Color _accentBlue = Color(0xFF2F86FF);
const Color _accentBlueDeep = Color(0xFF125DF4);

const double _profileButtonWidth = 40;
const double _profileButtonHeight = 38;
const double _profileButtonGap = 4;
const Duration _profileSlideDuration = Duration(milliseconds: 320);

const Duration _gridEntryDuration = Duration(milliseconds: 700);
const Curve _gridEntryCurve = Cubic(0.22, 1, 0.36, 1);

typedef _ProfileSelected = void Function(int index, Offset globalOrigin);

class _ProfileSpec {
  const _ProfileSpec({required this.label, required this.icon});

  final String label;
  final IconData icon;
}

const List<_ProfileSpec> _profiles = [
  _ProfileSpec(label: 'Productivity', icon: Icons.work_outline_rounded),
  _ProfileSpec(label: 'Entertainment', icon: Icons.sports_esports_outlined),
  _ProfileSpec(label: 'Multimedia', icon: Icons.play_circle_outline_rounded),
  _ProfileSpec(label: 'System controls', icon: Icons.tune_rounded),
  _ProfileSpec(label: 'Custom profile', icon: Icons.person_outline_rounded),
];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  int _selectedApp = 0;
  int _selectedProfile = 0;

  static const List<_DeckApp> _productivityApps = [
    _DeckApp(name: 'Chrome', asset: 'assets/icons/chrome.svg'),
    _DeckApp(name: 'GitHub', asset: 'assets/icons/github.svg'),
    _DeckApp(name: 'VS Code', asset: 'assets/icons/vscode.svg'),
    _DeckApp(name: 'ChatGPT', asset: 'assets/icons/openai.svg'),
    _DeckApp(name: 'Gemini', asset: 'assets/icons/gemini.svg'),
    _DeckApp(name: 'Unity Hub', asset: 'assets/icons/unity.svg'),
    _DeckApp(name: 'File Explorer', asset: 'assets/icons/fileexplorer.svg'),
    _DeckApp(name: 'Claude', asset: 'assets/icons/claude.svg'),
  ];

  static const List<_DeckApp> _customApps = [
    _DeckApp(name: 'Spotify', asset: 'assets/icons/spotify.svg'),
    _DeckApp(name: 'Chrome', asset: 'assets/icons/chrome.svg'),
    _DeckApp(name: 'VS Code', asset: 'assets/icons/vscode.svg'),
    _DeckApp(name: 'GitHub', asset: 'assets/icons/github.svg'),
    _DeckApp(name: 'Terminal', customIcon: _CustomAppIcon.terminal),
    _DeckApp(name: 'ChatGPT', asset: 'assets/icons/openai.svg'),
    _DeckApp(name: 'Edge', asset: 'assets/icons/edge.svg'),
    _DeckApp(name: 'Task Manager', asset: 'assets/icons/taskmanager.png'),
  ];

  static const Map<int, List<_DeckApp>> _appsByProfile = {
    0: _productivityApps,
    1: _customApps,
    2: _customApps,
    3: _customApps,
    4: _customApps,
  };

  final GlobalKey _stackKey = GlobalKey();
  late final AnimationController _gridEntryController;
  late final PcService _pcService;
  Offset _entryOrigin = Offset.zero;
  bool _pcPanelOpen = false;
  bool _pcStatsOpen = false;

  @override
  void initState() {
    super.initState();
    _gridEntryController = AnimationController(
      vsync: this,
      duration: _gridEntryDuration,
      value: 1,
    );
    _pcService = PcService();
  }

  @override
  void dispose() {
    _gridEntryController.dispose();
    _pcService.dispose();
    super.dispose();
  }

  void _openPcPanel() => setState(() {
    _pcPanelOpen = true;
    _pcStatsOpen = false;
  });

  void _closePcPanel() => setState(() => _pcPanelOpen = false);

  void _openPcStats() => setState(() {
    _pcStatsOpen = true;
    _pcPanelOpen = false;
  });

  void _closePcStats() => setState(() => _pcStatsOpen = false);

  void _selectProfile(int index, Offset globalOrigin) {
    final stackBox = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    final origin = stackBox != null
        ? stackBox.globalToLocal(globalOrigin)
        : globalOrigin;

    setState(() {
      _selectedProfile = index;
      _selectedApp = 0;
      _entryOrigin = origin;
    });
    _gridEntryController.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    return PopScope(
      canPop: !_pcPanelOpen && !_pcStatsOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_pcStatsOpen) {
          _closePcStats();
        } else if (_pcPanelOpen) {
          _closePcPanel();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        resizeToAvoidBottomInset: false,
        body: ColoredBox(
          color: Colors.black,
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final height = constraints.maxHeight;

                final horizontalPadding = width >= 1400
                    ? 48.0
                    : width >= 800
                    ? 32.0
                    : 20.0;
                final isLandscape = width > height;
                final columns = isLandscape && width >= 560
                    ? 4
                    : width >= 300
                    ? 2
                    : 1;
                final maxGridWidth = columns == 4 ? 1020.0 : 560.0;
                final gap = columns == 4 ? 22.0 : 16.0;
                const gridScale = 0.92;
                final gridWidth =
                    (width - horizontalPadding * 2).clamp(0.0, maxGridWidth) *
                    gridScale;
                final apps =
                    _appsByProfile[_selectedProfile] ?? _productivityApps;
                final rows = (apps.length / columns).ceil();
                // Left/right edge of the centered app grid, so the floating
                // overlay (clock and bar) lines up with the grid columns.
                final contentInset = (width - gridWidth) / 2;
                // Height reserved so the app grid never sits under the floating
                // profile bar.
                const topBarClearance = 84.0;
                const bottomClearance = 24.0;

                final cardWidth = (gridWidth - gap * (columns - 1)) / columns;
                final availableHeight =
                    height - topBarClearance - bottomClearance;
                final fitCardHeight = math.max(
                  48.0,
                  (availableHeight - gap * (rows - 1)) / rows,
                );
                final cardHeight = cardWidth * 0.8 < fitCardHeight
                    ? cardWidth * 0.8
                    : fitCardHeight;
                final wrapHeight = rows * cardHeight + (rows - 1) * gap;
                final gridTop =
                    topBarClearance + (availableHeight - wrapHeight) / 2;

                Offset cardCenter(int index) {
                  final column = index % columns;
                  final row = index ~/ columns;
                  return Offset(
                    contentInset + column * (cardWidth + gap) + cardWidth / 2,
                    gridTop + row * (cardHeight + gap) + cardHeight / 2,
                  );
                }

                return Stack(
                  key: _stackKey,
                  children: [
                    Positioned.fill(
                      child: Padding(
                        padding: EdgeInsets.only(
                          top: topBarClearance,
                          bottom: bottomClearance,
                          left: horizontalPadding,
                          right: horizontalPadding,
                        ),
                        child: Center(
                          child: SingleChildScrollView(
                            child: SizedBox(
                              width: gridWidth,
                              child: Wrap(
                                spacing: gap,
                                runSpacing: gap,
                                children: [
                                  for (
                                    var index = 0;
                                    index < apps.length;
                                    index++
                                  )
                                    _AppEntrance(
                                      controller: _gridEntryController,
                                      origin: _entryOrigin,
                                      center: cardCenter(index),
                                      cardSize: Size(cardWidth, cardHeight),
                                      child: _AppCard(
                                        app: apps[index],
                                        width: cardWidth,
                                        height: cardHeight,
                                        selected: _selectedApp == index,
                                        onTap: () => setState(
                                          () => _selectedApp = index,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 14,
                      left: contentInset,
                      right: contentInset,
                      child: IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: const _Clock(),
                                ),
                              ),
                            ),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: math.min(
                                  gridWidth,
                                  math.max(180, gridWidth - 110),
                                ),
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: _ProfileBar(
                                  selectedIndex: _selectedProfile,
                                  onSelected: _selectProfile,
                                  pcService: _pcService,
                                  onPcTap: _openPcPanel,
                                  onPcStatusTap: _openPcStats,
                                ),
                              ),
                            ),
                            const Expanded(child: SizedBox()),
                          ],
                        ),
                      ),
                    ),
                    if (_pcPanelOpen)
                      Positioned.fill(
                        child: PcPanel(
                          service: _pcService,
                          onClose: _closePcPanel,
                          keyboardInset: keyboardInset,
                        ),
                      ),
                    if (_pcStatsOpen)
                      Positioned.fill(
                        child: PcStatsPanel(
                          service: _pcService,
                          onClose: _closePcStats,
                          keyboardInset: keyboardInset,
                          onConnect: () {
                            _closePcStats();
                            _openPcPanel();
                          },
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _Clock extends StatefulWidget {
  const _Clock();

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  late DateTime _now;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _now = DateTime.now();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final now = DateTime.now();
      if (now.hour != _now.hour || now.minute != _now.minute) {
        setState(() => _now = now);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hour24 = _now.hour;
    final hour = hour24 % 12 == 0 ? 12 : hour24 % 12;
    final minute = _now.minute.toString().padLeft(2, '0');
    final period = hour24 < 12 ? 'AM' : 'PM';

    const shadow = Shadow(
      color: Color(0x99000000),
      blurRadius: 10,
      offset: Offset(0, 2),
    );

    return Semantics(
      label: 'Clock $hour:$minute $period',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            '$hour:$minute',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.w300,
              letterSpacing: 0.2,
              height: 1,
              shadows: [shadow],
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 7),
          Text(
            period,
            style: const TextStyle(
              color: Color(0xFFD7D9DD),
              fontSize: 12,
              fontWeight: FontWeight.w500,
              letterSpacing: 1.4,
              height: 1,
              shadows: [shadow],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileBar extends StatelessWidget {
  const _ProfileBar({
    required this.selectedIndex,
    required this.onSelected,
    required this.pcService,
    required this.onPcTap,
    required this.onPcStatusTap,
  });

  final int selectedIndex;
  final _ProfileSelected onSelected;
  final PcService pcService;
  final VoidCallback onPcTap;
  final VoidCallback onPcStatusTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1E2024), Color(0xFF15171A)],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.075)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 26,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width:
                _profiles.length * _profileButtonWidth +
                (_profiles.length - 1) * _profileButtonGap,
            height: _profileButtonHeight,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedPositioned(
                  duration: _profileSlideDuration,
                  curve: Curves.easeOutCubic,
                  left:
                      selectedIndex * (_profileButtonWidth + _profileButtonGap),
                  top: 0,
                  width: _profileButtonWidth,
                  height: _profileButtonHeight,
                  child: const _ProfileSelection(),
                ),
                Row(
                  children: [
                    for (var index = 0; index < _profiles.length; index++) ...[
                      if (index > 0) const SizedBox(width: _profileButtonGap),
                      _ProfileButton(
                        profile: _profiles[index],
                        selected: selectedIndex == index,
                        onTap: (origin) => onSelected(index, origin),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          AnimatedBuilder(
            animation: pcService,
            builder: (context, _) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _BatteryPill(),
                  const SizedBox(width: 8),
                  _PcConnectButton(state: pcService.state, onTap: onPcTap),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.centerLeft,
                    child: pcService.isConnected
                        ? Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: _PcStatusButton(onTap: onPcStatusTap),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ProfileButton extends StatefulWidget {
  const _ProfileButton({
    required this.profile,
    required this.selected,
    required this.onTap,
  });

  final _ProfileSpec profile;
  final bool selected;
  final ValueChanged<Offset> onTap;

  @override
  State<_ProfileButton> createState() => _ProfileButtonState();
}

class _ProfileSelection extends StatelessWidget {
  const _ProfileSelection();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF3A87FF), _accentBlueDeep],
        ),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: const Color(0xFF78ACFF).withValues(alpha: 0.75),
        ),
        boxShadow: [
          BoxShadow(color: _accentBlue.withValues(alpha: 0.42), blurRadius: 14),
          BoxShadow(
            color: _accentBlue.withValues(alpha: 0.14),
            blurRadius: 24,
            spreadRadius: 1,
          ),
        ],
      ),
    );
  }
}

class _ProfileButtonState extends State<_ProfileButton> {
  bool _hovered = false;
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  void _handleTap() {
    final box = context.findRenderObject() as RenderBox?;
    final origin = box != null && box.hasSize
        ? box.localToGlobal(box.size.center(Offset.zero))
        : Offset.zero;
    widget.onTap(origin);
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final tint = selected || _hovered ? Colors.white : const Color(0xFFC5CAD1);

    return Tooltip(
      message: widget.profile.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) {
          setState(() {
            _hovered = false;
            _pressed = false;
          });
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _setPressed(true),
          onTapUp: (_) => _setPressed(false),
          onTapCancel: () => _setPressed(false),
          onTap: _handleTap,
          child: Semantics(
            button: true,
            selected: selected,
            child: AnimatedScale(
              scale: _pressed ? 0.9 : (_hovered ? 1.08 : 1.0),
              duration: Duration(milliseconds: _pressed ? 90 : 200),
              curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOut,
                width: _profileButtonWidth,
                height: _profileButtonHeight,
                decoration: BoxDecoration(
                  color: _hovered && !selected
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(13),
                  border: _hovered && !selected
                      ? Border.all(color: Colors.white.withValues(alpha: 0.1))
                      : null,
                ),
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(begin: tint, end: tint),
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  builder: (context, color, _) {
                    return Icon(
                      widget.profile.icon,
                      size: 20,
                      color: color ?? tint,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PcConnectButton extends StatelessWidget {
  const _PcConnectButton({required this.state, required this.onTap});

  final PcConnectionState state;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF43DD82);
    const amber = Color(0xFFFFB454);
    const grey = Color(0xFF8A929E);

    final (color, label) = switch (state) {
      PcConnectionState.connected => (green, 'Connected'),
      PcConnectionState.discovering => (amber, 'Searching'),
      PcConnectionState.connecting => (amber, 'Linking'),
      PcConnectionState.pairing => (amber, 'Pairing'),
      PcConnectionState.idle => (grey, 'Connect'),
    };

    final connected = state == PcConnectionState.connected;
    final active = state != PcConnectionState.idle;
    final foreground = connected
        ? const Color(0xFFD9FBE6)
        : const Color(0xFFB7BEC8);

    return Tooltip(
      message: 'PC connection',
      child: Semantics(
        label: 'PC connection',
        button: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              decoration: BoxDecoration(
                color: connected
                    ? green.withValues(alpha: 0.12)
                    : Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: connected
                      ? green.withValues(alpha: 0.32)
                      : Colors.white.withValues(alpha: 0.09),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOut,
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color,
                      boxShadow: active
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
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 66,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: Text(
                        label,
                        key: ValueKey(label),
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: TextStyle(
                          color: foreground,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.1,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PcStatusButton extends StatelessWidget {
  const _PcStatusButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'PC status',
      child: Semantics(
        label: 'PC status',
        button: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
              ),
              child: const Icon(
                Icons.monitor_heart_outlined,
                size: 16,
                color: Color(0xFFB7BEC8),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BatteryPill extends StatefulWidget {
  const _BatteryPill();

  @override
  State<_BatteryPill> createState() => _BatteryPillState();
}

class _BatteryPillState extends State<_BatteryPill> {
  static const _refreshInterval = Duration(seconds: 20);

  BatteryStatus? _status;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(_refreshInterval, (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final status = await BatteryService.instance.read();
    if (!mounted) return;
    setState(() => _status = status);
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    if (status == null) return const SizedBox.shrink();

    final color = status.charging
        ? const Color(0xFF43DD82)
        : _batteryColor(status.level);

    return Semantics(
      label:
          'Battery ${status.level} percent'
          '${status.charging ? ', charging' : ''}',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xFF141619),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF292C31)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _BatteryGlyph(
              level: status.level,
              color: color,
              charging: status.charging,
            ),
            const SizedBox(width: 6),
            Text(
              '${status.level}%',
              style: const TextStyle(
                color: Color(0xFFF0F1F3),
                fontSize: 14,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.1,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Color _batteryColor(int level) {
  if (level <= 20) return const Color(0xFFFF5C5C);
  if (level <= 50) return const Color(0xFFFFC24B);
  return const Color(0xFF43DD82);
}

class _BatteryGlyph extends StatelessWidget {
  const _BatteryGlyph({
    required this.level,
    required this.color,
    required this.charging,
  });

  final int level;
  final Color color;
  final bool charging;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(26, 14),
      painter: _BatteryGlyphPainter(
        level: level,
        color: color,
        charging: charging,
      ),
    );
  }
}

class _BatteryGlyphPainter extends CustomPainter {
  const _BatteryGlyphPainter({
    required this.level,
    required this.color,
    required this.charging,
  });

  final int level;
  final Color color;
  final bool charging;

  @override
  void paint(Canvas canvas, Size size) {
    final bodyRect = Rect.fromLTWH(
      0.8,
      0.8,
      size.width - 4.1,
      size.height - 1.6,
    );
    final body = RRect.fromRectAndRadius(bodyRect, const Radius.circular(3.4));

    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = Colors.white.withValues(alpha: 0.55);
    canvas.drawRRect(body, outline);

    // Terminal nub on the right side.
    final nub = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        size.width - 2.6,
        size.height * 0.32,
        2.6,
        size.height * 0.36,
      ),
      const Radius.circular(1.2),
    );
    canvas.drawRRect(
      nub,
      Paint()..color = Colors.white.withValues(alpha: 0.55),
    );

    // Proportional charge fill.
    final fraction = (level.clamp(0, 100)) / 100;
    if (fraction > 0) {
      final inner = bodyRect.deflate(2.4);
      final fillWidth = (inner.width * fraction).clamp(1.5, inner.width);
      final fill = RRect.fromRectAndRadius(
        Rect.fromLTWH(inner.left, inner.top, fillWidth, inner.height),
        const Radius.circular(1.6),
      );
      canvas.drawRRect(fill, Paint()..color = color);
    }

    if (charging) {
      final cx = size.width / 2;
      final cy = size.height / 2;
      final bolt = Path()
        ..moveTo(cx + 1.6, cy - 6)
        ..lineTo(cx - 4.2, cy + 0.6)
        ..lineTo(cx - 0.6, cy + 0.6)
        ..lineTo(cx - 1.8, cy + 6)
        ..lineTo(cx + 4.2, cy - 1)
        ..lineTo(cx + 0.6, cy - 1)
        ..close();
      canvas.drawPath(
        bolt,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.fill,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BatteryGlyphPainter oldDelegate) {
    return oldDelegate.level != level ||
        oldDelegate.color != color ||
        oldDelegate.charging != charging;
  }
}

class _AppEntrance extends StatefulWidget {
  const _AppEntrance({
    required this.controller,
    required this.origin,
    required this.center,
    required this.cardSize,
    required this.child,
  });

  final Animation<double> controller;
  final Offset origin;
  final Offset center;
  final Size cardSize;
  final Widget child;

  @override
  State<_AppEntrance> createState() => _AppEntranceState();
}

class _AppEntranceState extends State<_AppEntrance> {
  CurvedAnimation? _move;
  CurvedAnimation? _fade;
  Animation<Offset>? _slide;
  Animation<double>? _scale;

  @override
  void initState() {
    super.initState();
    _buildAnimations();
  }

  @override
  void didUpdateWidget(covariant _AppEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.origin != widget.origin ||
        oldWidget.center != widget.center ||
        oldWidget.cardSize != widget.cardSize) {
      _buildAnimations();
    }
  }

  void _buildAnimations() {
    _move?.dispose();
    _fade?.dispose();

    final delta = widget.origin - widget.center;
    // Cards further from the clicked profile button start slightly later so
    // the grid unfolds as a soft wave from the button, not one flat pop.
    final delay = (delta.distance / 1300).clamp(0.0, 0.3);
    final move = CurvedAnimation(
      parent: widget.controller,
      curve: Interval(delay, 1, curve: _gridEntryCurve),
    );
    final fade = CurvedAnimation(
      parent: widget.controller,
      curve: Interval(
        delay,
        math.min(1.0, delay + 0.32),
        curve: Curves.easeOut,
      ),
    );

    _move = move;
    _fade = fade;
    _slide = Tween<Offset>(
      begin: Offset(
        delta.dx / widget.cardSize.width,
        delta.dy / widget.cardSize.height,
      ),
      end: Offset.zero,
    ).animate(move);
    _scale = Tween<double>(begin: 0.86, end: 1).animate(move);
  }

  @override
  void dispose() {
    _move?.dispose();
    _fade?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SlideTransition(
      position: _slide!,
      child: ScaleTransition(
        scale: _scale!,
        child: FadeTransition(
          opacity: _fade!,
          // The card art is static during the flight, so cache it and let the
          // compositor move/fade the cached layer instead of repainting it.
          child: RepaintBoundary(child: widget.child),
        ),
      ),
    );
  }
}

class _AppCard extends StatefulWidget {
  const _AppCard({
    required this.app,
    required this.width,
    required this.height,
    required this.selected,
    required this.onTap,
  });

  final _DeckApp app;
  final double width;
  final double height;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_AppCard> createState() => _AppCardState();
}

class _AppCardState extends State<_AppCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final iconSize = (widget.height * 0.44).clamp(18.0, 88.0);
    final labelSize = (math.min(widget.width, widget.height) * 0.12).clamp(
      9.0,
      18.0,
    );

    return Semantics(
      button: true,
      selected: selected,
      label: widget.app.name,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            width: widget.width,
            height: widget.height,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: selected
                    ? const [Color(0xFF182944), Color(0xFF10161E)]
                    : _hovered
                    ? const [Color(0xFF22262C), Color(0xFF16181C)]
                    : const [Color(0xFF1F2226), Color(0xFF15171A)],
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: selected
                    ? const Color(0xFF2F8BFF)
                    : _hovered
                    ? const Color(0xFF3D424B)
                    : const Color(0xFF2A2D32),
                width: selected ? 1.6 : 1,
              ),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: _accentBlue.withValues(alpha: 0.32),
                        blurRadius: 14,
                        spreadRadius: 0,
                      ),
                      BoxShadow(
                        color: _accentBlue.withValues(alpha: 0.1),
                        blurRadius: 24,
                        spreadRadius: 1,
                      ),
                    ]
                  : _hovered
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.35),
                        blurRadius: 22,
                        offset: const Offset(0, 9),
                      ),
                    ]
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.26),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ],
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _AppIcon(app: widget.app, size: iconSize),
                      SizedBox(height: (iconSize * 0.1).clamp(2.0, 9.0)),
                      Text(
                        widget.app.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: const Color(0xFFF5F5F6),
                          fontSize: labelSize,
                          fontWeight: FontWeight.w500,
                          letterSpacing: -0.15,
                          height: 1.1,
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: widget.height * 0.105,
                  child: Center(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: selected ? _accentBlue : const Color(0xFF777B81),
                        boxShadow: selected
                            ? [
                                BoxShadow(
                                  color: _accentBlue.withValues(alpha: 0.9),
                                  blurRadius: 8,
                                  spreadRadius: 1,
                                ),
                              ]
                            : null,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AppIcon extends StatelessWidget {
  const _AppIcon({required this.app, required this.size});

  final _DeckApp app;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (app.asset != null) {
      final asset = app.asset!;

      if (asset.toLowerCase().endsWith('.svg')) {
        return SizedBox.square(
          dimension: size,
          child: SvgPicture.asset(
            asset,
            width: size,
            height: size,
            fit: BoxFit.contain,
          ),
        );
      }

      return SizedBox.square(
        dimension: size,
        child: Image.asset(
          asset,
          width: size,
          height: size,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
        ),
      );
    }

    return switch (app.customIcon!) {
      _CustomAppIcon.terminal => Center(
        child: _TerminalIcon(size: size * 0.82),
      ),
    };
  }
}

class _DeckApp {
  const _DeckApp({required this.name, this.asset, this.customIcon});

  final String name;
  final String? asset;
  final _CustomAppIcon? customIcon;
}

enum _CustomAppIcon { terminal }

class _TerminalIcon extends StatelessWidget {
  const _TerminalIcon({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size * 0.94,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF45494F), Color(0xFF24272B)],
        ),
        borderRadius: BorderRadius.circular(size * 0.15),
        border: Border.all(
          color: const Color(0xFF5C6168).withValues(alpha: 0.72),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.38),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: CustomPaint(painter: _TerminalGlyphPainter()),
    );
  }
}

class _TerminalGlyphPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFF0F2F4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.055
      ..strokeCap = StrokeCap.square
      ..strokeJoin = StrokeJoin.miter;

    final glyph = Path()
      ..moveTo(size.width * 0.26, size.height * 0.36)
      ..lineTo(size.width * 0.42, size.height * 0.5)
      ..lineTo(size.width * 0.26, size.height * 0.64);
    canvas.drawPath(glyph, paint);

    canvas.drawLine(
      Offset(size.width * 0.53, size.height * 0.64),
      Offset(size.width * 0.74, size.height * 0.64),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
