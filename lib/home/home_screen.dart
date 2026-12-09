import 'dart:async';

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import 'battery_service.dart';

const Color _accentBlue = Color(0xFF2F86FF);
const Color _accentBlueDeep = Color(0xFF125DF4);

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedApp = 0;
  int _selectedDockItem = 0;
  final PageController _pageController = PageController();

  static const List<_DeckApp> _apps = [
    _DeckApp(name: 'Spotify', asset: 'assets/icons/spotify.svg'),
    _DeckApp(name: 'Chrome', asset: 'assets/icons/chrome.svg'),
    _DeckApp(name: 'VS Code', asset: 'assets/icons/vscode.svg'),
    _DeckApp(name: 'GitHub', asset: 'assets/icons/github.svg'),
    _DeckApp(name: 'Terminal', customIcon: _CustomAppIcon.terminal),
    _DeckApp(name: 'ChatGPT', asset: 'assets/icons/openai.svg'),
    _DeckApp(name: 'Edge', asset: 'assets/icons/edge.svg'),
    _DeckApp(name: 'Task Manager', asset: 'assets/icons/taskmanager.png'),
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _openAppsPage() {
    if (!_pageController.hasClients) return;
    _pageController.animateToPage(
      1,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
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
              final rows = (_apps.length / columns).ceil();
              const pageVerticalPadding = 28.0;
              final cardWidth = (gridWidth - gap * (columns - 1)) / columns;
              final fitCardHeight =
                  (height - pageVerticalPadding * 2 - gap * (rows - 1)) / rows;
              final cardHeight = cardWidth * 0.8 < fitCardHeight
                  ? cardWidth * 0.8
                  : fitCardHeight;

              return Stack(
                children: [
                  PageView(
                    controller: _pageController,
                    scrollDirection: Axis.vertical,
                    allowImplicitScrolling: true,
                    children: [
                      _buildNavPage(horizontalPadding),
                      _buildAppsPage(
                        horizontalPadding: horizontalPadding,
                        gridWidth: gridWidth,
                        cardWidth: cardWidth,
                        cardHeight: cardHeight,
                        gap: gap,
                      ),
                    ],
                  ),
                  Positioned(
                    top: 0,
                    bottom: 0,
                    right: 12,
                    child: Center(
                      child: _PageIndicator(controller: _pageController),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildNavPage(double horizontalPadding) {
    return Padding(
      padding: EdgeInsets.all(horizontalPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              const title = Text(
                'Control Panel',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Color(0xFFF0F1F3),
                  fontSize: 24,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.4,
                ),
              );

              if (constraints.maxWidth >= 430) {
                return const Row(
                  children: [
                    Expanded(child: title),
                    _BatteryPill(),
                    SizedBox(width: 10),
                    _ConnectionPill(),
                  ],
                );
              }

              return const Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: title),
                      SizedBox(width: 10),
                      _BatteryPill(),
                    ],
                  ),
                  SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _ConnectionPill(),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 20),
          Expanded(
            child: _NavGrid(
              selectedIndex: _selectedDockItem,
              onSelected: (index) {
                setState(() => _selectedDockItem = index);
                _openAppsPage();
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppsPage({
    required double horizontalPadding,
    required double gridWidth,
    required double cardWidth,
    required double cardHeight,
    required double gap,
  }) {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: horizontalPadding,
          vertical: 28,
        ),
        child: SizedBox(
          width: gridWidth,
          child: Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (var index = 0; index < _apps.length; index++)
                _AppCard(
                  app: _apps[index],
                  width: cardWidth,
                  height: cardHeight,
                  selected: _selectedApp == index,
                  onTap: () => setState(() => _selectedApp = index),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PageIndicator extends StatelessWidget {
  const _PageIndicator({required this.controller});

  final PageController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final page =
            controller.hasClients && controller.position.hasContentDimensions
            ? (controller.page ?? controller.initialPage).round()
            : controller.initialPage;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var index = 0; index < 2; index++) ...[
              if (index > 0) const SizedBox(height: 7),
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                width: 4,
                height: page == index ? 18 : 4,
                decoration: BoxDecoration(
                  color: page == index
                      ? _accentBlue
                      : Colors.white.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(4),
                  boxShadow: page == index
                      ? [
                          BoxShadow(
                            color: _accentBlue.withValues(alpha: 0.7),
                            blurRadius: 8,
                          ),
                        ]
                      : null,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _ConnectionPill extends StatelessWidget {
  const _ConnectionPill();

  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF43DD82);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF141619),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFF292C31)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: green,
              boxShadow: [
                BoxShadow(
                  color: green.withValues(alpha: 0.55),
                  blurRadius: 9,
                  spreadRadius: 1,
                ),
              ],
            ),
          ),
          const SizedBox(width: 11),
          const Text(
            'Connected',
            style: TextStyle(
              color: Color(0xFFF0F1F3),
              fontSize: 17,
              fontWeight: FontWeight.w500,
              letterSpacing: 0.1,
            ),
          ),
        ],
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
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFF141619),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: const Color(0xFF292C31)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 16,
              offset: const Offset(0, 5),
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
            const SizedBox(width: 8),
            Text(
              '${status.level}%',
              style: const TextStyle(
                color: Color(0xFFF0F1F3),
                fontSize: 16,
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
      size: const Size(30, 16),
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

class _NavGrid extends StatelessWidget {
  const _NavGrid({required this.selectedIndex, required this.onSelected});

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const List<IconData> _icons = [
    Icons.inbox_rounded,
    Icons.headphones_outlined,
    Icons.sports_esports_outlined,
    Icons.memory_outlined,
    Icons.videocam_outlined,
  ];

  static const List<String> _labels = [
    'Inbox',
    'Audio',
    'Games',
    'System',
    'Camera',
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final isLandscape = width > height;
        final columns = isLandscape ? 3 : 2;
        const gap = 14.0;
        const panelPadding = 12.0;
        final itemCount = _icons.length + 1;
        final rows = (itemCount / columns).ceil();
        final cellWidth =
            (width - panelPadding * 2 - gap * (columns - 1)) / columns;
        final cellHeight =
            (height - panelPadding * 2 - gap * (rows - 1)) / rows;
        final tileWidth = cellWidth.clamp(110.0, 280.0);
        final tileHeight = cellHeight.clamp(100.0, 260.0);
        final gridWidth = columns * tileWidth + gap * (columns - 1);
        final gridHeight = rows * tileHeight + gap * (rows - 1);
        final panelWidth = gridWidth + panelPadding * 2;
        final panelHeight = gridHeight + panelPadding * 2;
        final minTile = tileWidth < tileHeight ? tileWidth : tileHeight;
        final iconSize = (minTile * 0.34).clamp(30.0, 56.0);
        final labelSize = (minTile * 0.09).clamp(12.5, 16.0);

        final hasSelection =
            selectedIndex >= 0 && selectedIndex < _icons.length;
        final selectedColumn = hasSelection ? selectedIndex % columns : 0;
        final selectedRow = hasSelection ? selectedIndex ~/ columns : 0;

        return Center(
          child: SizedBox(
            width: panelWidth,
            height: panelHeight,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFF1E2024), Color(0xFF15171A)],
                      ),
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.075),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 26,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                  ),
                ),
                if (hasSelection)
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 340),
                    curve: Curves.easeOutCubic,
                    left: panelPadding + selectedColumn * (tileWidth + gap),
                    top: panelPadding + selectedRow * (tileHeight + gap),
                    width: tileWidth,
                    height: tileHeight,
                    child: const _DockSelectionTile(),
                  ),
                for (var index = 0; index < itemCount; index++)
                  Positioned(
                    left: panelPadding + (index % columns) * (tileWidth + gap),
                    top: panelPadding + (index ~/ columns) * (tileHeight + gap),
                    width: tileWidth,
                    height: tileHeight,
                    child: index < _icons.length
                        ? _DockItem(
                            icon: _icons[index],
                            label: _labels[index],
                            selected: selectedIndex == index,
                            iconSize: iconSize,
                            labelSize: labelSize,
                            tileWidth: tileWidth,
                            tileHeight: tileHeight,
                            onTap: () => onSelected(index),
                          )
                        : _DockItem(
                            icon: Icons.add_rounded,
                            label: 'Add',
                            iconSize: iconSize,
                            labelSize: labelSize,
                            tileWidth: tileWidth,
                            tileHeight: tileHeight,
                            onTap: () {},
                          ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DockItem extends StatefulWidget {
  const _DockItem({
    required this.icon,
    required this.iconSize,
    required this.tileWidth,
    required this.tileHeight,
    required this.onTap,
    this.label,
    this.labelSize = 14,
    this.selected = false,
  });

  final IconData icon;
  final double iconSize;
  final double labelSize;
  final String? label;
  final double tileWidth;
  final double tileHeight;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_DockItem> createState() => _DockItemState();
}

class _DockItemState extends State<_DockItem> {
  bool _hovered = false;
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final tint = selected
        ? Colors.white
        : _hovered
        ? const Color(0xFFF5F6F7)
        : const Color(0xFFC5CAD1);

    return Semantics(
      button: true,
      selected: selected,
      label: widget.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _setPressed(true),
          onTapUp: (_) => _setPressed(false),
          onTapCancel: () => _setPressed(false),
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _pressed ? 0.94 : 1.0,
            duration: Duration(milliseconds: _pressed ? 90 : 220),
            curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOut,
              width: widget.tileWidth,
              height: widget.tileHeight,
              decoration: BoxDecoration(
                color: _hovered && !selected
                    ? Colors.white.withValues(alpha: 0.055)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(24),
              ),
              child: TweenAnimationBuilder<Color?>(
                tween: ColorTween(begin: tint, end: tint),
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOut,
                builder: (context, color, _) {
                  final animatedTint = color ?? tint;
                  return Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        widget.icon,
                        size: widget.iconSize,
                        color: animatedTint,
                      ),
                      if (widget.label != null) ...[
                        SizedBox(height: widget.iconSize * 0.14),
                        Text(
                          widget.label!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: animatedTint,
                            fontSize: widget.labelSize,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 0.1,
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockSelectionTile extends StatelessWidget {
  const _DockSelectionTile();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF3A87FF), _accentBlueDeep],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: const Color(0xFF78ACFF).withValues(alpha: 0.75),
        ),
        boxShadow: [
          BoxShadow(
            color: _accentBlue.withValues(alpha: 0.4),
            blurRadius: 18,
            spreadRadius: 0,
          ),
          BoxShadow(
            color: _accentBlue.withValues(alpha: 0.14),
            blurRadius: 30,
            spreadRadius: 2,
          ),
        ],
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
    final iconSize = (widget.height * 0.47).clamp(54.0, 88.0);
    final labelSize = (widget.width * 0.076).clamp(13.5, 18.0);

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
                      SizedBox(height: iconSize * 0.105),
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
