import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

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
    _DeckApp(name: 'Notes', customIcon: _CustomAppIcon.notes),
    _DeckApp(name: 'Terminal', customIcon: _CustomAppIcon.terminal),
    _DeckApp(name: 'ChatGPT', asset: 'assets/icons/openai.svg'),
    _DeckApp(name: 'Edge', asset: 'assets/icons/edge.svg'),
    _DeckApp(name: 'Notepad', customIcon: _CustomAppIcon.notepad),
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
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Navigation',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Color(0xFFF0F1F3),
                    fontSize: 24,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              const _ConnectionPill(),
            ],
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
      return SizedBox.square(
        dimension: size,
        child: SvgPicture.asset(
          app.asset!,
          width: size,
          height: size,
          fit: BoxFit.contain,
        ),
      );
    }

    return switch (app.customIcon!) {
      _CustomAppIcon.notes => CustomPaint(
        size: Size.square(size),
        painter: _NotesIconPainter(),
      ),
      _CustomAppIcon.terminal => Center(
        child: _TerminalIcon(size: size * 0.82),
      ),
      _CustomAppIcon.notepad => CustomPaint(
        size: Size.square(size),
        painter: _NotepadIconPainter(),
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

enum _CustomAppIcon { notes, terminal, notepad }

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

class _NotesIconPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final outline = Path()
      ..moveTo(w * 0.50, h * 0.035)
      ..lineTo(w * 0.76, h * 0.17)
      ..lineTo(w * 0.87, h * 0.48)
      ..lineTo(w * 0.63, h * 0.89)
      ..lineTo(w * 0.46, h * 0.98)
      ..lineTo(w * 0.23, h * 0.80)
      ..lineTo(w * 0.11, h * 0.45)
      ..lineTo(w * 0.27, h * 0.16)
      ..close();

    final center = Offset(w * 0.50, h * 0.55);

    final shadowPaint = Paint()
      ..color = const Color(0xFF5B2BD7).withValues(alpha: 0.38)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
    canvas.drawPath(outline.shift(Offset(0, h * 0.035)), shadowPaint);

    final basePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFB18AFF), Color(0xFF7444ED), Color(0xFF4B27B7)],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(outline, basePaint);

    canvas.save();
    canvas.clipPath(outline);

    Path polygon(List<Offset> points) {
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (final point in points.skip(1)) {
        path.lineTo(point.dx, point.dy);
      }
      return path..close();
    }

    final northWest = polygon([
      Offset(w * 0.50, h * 0.035),
      Offset(w * 0.27, h * 0.16),
      center,
    ]);
    canvas.drawPath(
      northWest,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFD8C5FF), Color(0xFFA47BFF)],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );

    final northEast = polygon([
      Offset(w * 0.50, h * 0.035),
      Offset(w * 0.76, h * 0.17),
      Offset(w * 0.87, h * 0.48),
      center,
    ]);
    canvas.drawPath(
      northEast,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomRight,
          colors: [Color(0xFFBCA0FF), Color(0xFF8255F2)],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );

    final southWest = polygon([
      Offset(w * 0.27, h * 0.16),
      Offset(w * 0.11, h * 0.45),
      Offset(w * 0.23, h * 0.80),
      center,
    ]);
    canvas.drawPath(
      southWest,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF9874F7), Color(0xFF7343E1)],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );

    final southEast = polygon([
      Offset(w * 0.87, h * 0.48),
      Offset(w * 0.63, h * 0.89),
      Offset(w * 0.46, h * 0.98),
      center,
    ]);
    canvas.drawPath(
      southEast,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFF7747E5), Color(0xFF4C27AC)],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );

    final bottomFace = polygon([
      Offset(w * 0.23, h * 0.80),
      Offset(w * 0.46, h * 0.98),
      Offset(w * 0.63, h * 0.89),
      center,
    ]);
    canvas.drawPath(
      bottomFace,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF6A3BCF), Color(0xFF3E1C95)],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );

    final gleam = polygon([
      Offset(w * 0.36, h * 0.214),
      Offset(w * 0.47, h * 0.123),
      Offset(w * 0.47, h * 0.36),
    ]);
    canvas.drawPath(
      gleam,
      Paint()..color = Colors.white.withValues(alpha: 0.20),
    );

    final edgePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.13)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawPath(northWest, edgePaint);
    canvas.drawPath(northEast, edgePaint);
    canvas.drawPath(southWest, edgePaint);
    canvas.drawPath(southEast, edgePaint);
    canvas.restore();

    canvas.drawPath(
      outline,
      Paint()
        ..color = const Color(0xFF4A26B0).withValues(alpha: 0.42)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _NotepadIconPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final width = w * 0.62;
    final height = h * 0.79;
    final left = (w - width) / 2;
    final top = h * 0.07;

    final pageRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, width, height),
      Radius.circular(w * 0.055),
    );

    final orangeRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        left + w * 0.005,
        top + height * 0.79,
        width - w * 0.01,
        height * 0.25,
      ),
      Radius.circular(w * 0.045),
    );

    canvas.drawRRect(
      orangeRect.shift(Offset(0, h * 0.025)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.26)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawRRect(
      orangeRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF5A048), Color(0xFFD86A1B)],
        ).createShader(orangeRect.outerRect),
    );

    canvas.drawRRect(
      pageRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF86DDFF), Color(0xFF3EB4F2)],
        ).createShader(pageRect.outerRect),
    );

    canvas.save();
    canvas.clipRRect(pageRect);

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left + width * 0.72, top, width * 0.28, height),
        Radius.circular(w * 0.04),
      ),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0x00227FC4), Color(0x33227FC4)],
        ).createShader(pageRect.outerRect),
    );

    final bindPaint = Paint()..color = const Color(0xFF1D77B6);
    final tabWidth = width * 0.065;
    for (var index = 0; index < 5; index++) {
      final x = left + width * 0.15 + index * width * 0.16;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, top + h * 0.012, tabWidth, height * 0.12),
          Radius.circular(tabWidth * 0.28),
        ),
        bindPaint,
      );
    }

    final linePaint = Paint()
      ..color = const Color(0xFF1570AD)
      ..strokeWidth = w * 0.052
      ..strokeCap = StrokeCap.round;
    final lineStart = left + width * 0.19;
    for (final lineY in [0.42, 0.56, 0.70]) {
      canvas.drawLine(
        Offset(lineStart, top + height * lineY),
        Offset(left + width * 0.81, top + height * lineY),
        linePaint,
      );
    }

    canvas.drawLine(
      Offset(lineStart, top + height * 0.84),
      Offset(left + width * 0.58, top + height * 0.84),
      linePaint,
    );

    canvas.restore();

    canvas.drawRRect(
      pageRect,
      Paint()
        ..color = const Color(0xFF1277AF).withValues(alpha: 0.38)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
