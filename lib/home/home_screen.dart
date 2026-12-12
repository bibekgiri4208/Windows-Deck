import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../pc/pc_formats.dart';
import '../pc/pc_service.dart';
import '../pc/pc_store.dart';
import 'battery_service.dart';
import 'pc_panel.dart';

const Color _accentBlue = Color(0xFF2F86FF);
const Color _openAppGreen = Color(0xFF43DD82);
const Color _accentBlueDeep = Color(0xFF125DF4);

const double _profileButtonWidth = 44;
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
  _ProfileSpec(label: 'Multimedia', icon: Icons.play_circle_outline_rounded),
  _ProfileSpec(label: 'System', icon: Icons.monitor_heart_outlined),
];

const int _productivityProfile = 0;
const int _multimediaProfile = 1;
const int _systemProfile = 2;

/// Preset app-grid shapes. The values are rows × columns.
enum _GridLayout {
  twoByFour(2, 4),
  twoByFive(2, 5),
  threeByFour(3, 4),
  threeByFive(3, 5);

  const _GridLayout(this.rows, this.columns);

  final int rows;
  final int columns;

  String get storageValue => '${rows}x$columns';
  int get slots => rows * columns;

  static _GridLayout? fromStorage(String? value) {
    for (final layout in values) {
      if (layout.storageValue == value) return layout;
    }
    return null;
  }
}

/// Compact storage rows shared by the bounded and scrolling drive layouts.
const double _driveRowHeight = 68;
const double _driveRowGap = 8;

class _MediaActionSpec {
  const _MediaActionSpec({
    required this.label,
    required this.icon,
    required this.command,
  });

  final String label;
  final IconData icon;
  final String command;
}

const List<_MediaActionSpec> _mediaActions = [
  _MediaActionSpec(
    label: 'Previous',
    icon: Icons.skip_previous_rounded,
    command: 'prev',
  ),
  _MediaActionSpec(
    label: 'Play / Pause',
    icon: Icons.play_arrow_rounded,
    command: 'playpause',
  ),
  _MediaActionSpec(
    label: 'Next',
    icon: Icons.skip_next_rounded,
    command: 'next',
  ),
  _MediaActionSpec(
    label: 'Volume −',
    icon: Icons.volume_down_rounded,
    command: 'volumedown',
  ),
  _MediaActionSpec(
    label: 'Mute',
    icon: Icons.volume_off_rounded,
    command: 'mute',
  ),
  _MediaActionSpec(
    label: 'Volume +',
    icon: Icons.volume_up_rounded,
    command: 'volumeup',
  ),
];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.pcService});

  /// Optional service override used by tests to inject telemetry.
  final PcService? pcService;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  static const String _gridLayoutKey = 'grid.layout';
  static const String _shortcutsKey = 'grid.shortcuts';

  int _selectedProfile = 0;
  _GridLayout _gridLayout = _GridLayout.twoByFour;
  bool _receivedPcLayout = false;
  List<PcShortcut>? _shortcutTiles;
  Map<String, Uint8List> _shortcutIcons = {};
  bool _receivedShortcuts = false;
  int _shortcutPage = 0;
  bool _switchingProfile = false;
  PcTelemetry? _profileSwitchSnapshot;
  // Pending launches have a timer; confirmed launches keep their outline
  // until the agent reports that their window has closed.
  final _shortcutHighlights = <String, Timer?>{};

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

  final GlobalKey _stackKey = GlobalKey();
  late final AnimationController _gridEntryController;
  late final PcService _pcService;
  late final bool _ownsPcService;
  Offset _entryOrigin = Offset.zero;
  bool _pcPanelOpen = false;

  @override
  void initState() {
    super.initState();
    _gridEntryController = AnimationController(
      vsync: this,
      duration: _gridEntryDuration,
      value: 1,
    );
    _ownsPcService = widget.pcService == null;
    _pcService = widget.pcService ?? PcService();
    _pcService.addListener(_syncPcDeck);
    _restoreGridLayout();
    _restoreShortcuts();
  }

  Future<void> _restoreShortcuts() async {
    final saved = await PcStore.read(_shortcutsKey);
    if (!mounted || _receivedShortcuts || saved == null) return;

    try {
      final items = jsonDecode(saved);
      final shortcuts = parsePcShortcuts(items);
      if (shortcuts == null) return;
      final icons = <String, Uint8List>{};
      for (final item in items as List) {
        final icon = parsePcShortcutIcon(item['iconPng']);
        if (icon != null) icons[item['id'] as String] = icon;
      }
      setState(() {
        _shortcutTiles = shortcuts;
        _shortcutIcons = icons;
      });
    } on FormatException {
      // Ignore an unreadable cached deck.
    }
  }

  void _syncPcDeck() {
    if (_pcPanelOpen && _pcService.isConnected) _closePcPanel();
    final telemetry = _pcService.telemetry;
    _syncShortcutHighlights(telemetry?.openShortcutIds);
    if (!_pcService.isConnected || telemetry == null) return;

    _applyPcGridLayout(telemetry);
    if (!identical(telemetry, _profileSwitchSnapshot)) {
      _profileSwitchSnapshot = null;
    }
    _receivedShortcuts = true;
    final shortcuts = telemetry.shortcuts;
    final icons = <String, Uint8List>{};
    for (final item in shortcuts ?? <PcShortcut>[]) {
      final icon = _pcService.shortcutIcon(item.id) ?? _shortcutIcons[item.id];
      if (icon != null) icons[item.id] = icon;
    }
    final deckChanged = !listEquals(shortcuts, _shortcutTiles);
    if (!deckChanged && mapEquals(icons, _shortcutIcons)) return;
    setState(() {
      _shortcutTiles = shortcuts;
      _shortcutIcons = icons;
      if (deckChanged) {
        _shortcutPage = 0;
      }
    });

    if (shortcuts == null) {
      unawaited(PcStore.remove(_shortcutsKey));
    } else {
      unawaited(
        PcStore.write(
          _shortcutsKey,
          jsonEncode([
            for (final item in shortcuts)
              {
                'id': item.id,
                'name': item.name,
                'icon': item.icon,
                if (icons[item.id] case final png?)
                  'iconPng': base64Encode(png),
              },
          ]),
        ),
      );
    }
  }

  void _syncShortcutHighlights(Set<String>? openIds) {
    if (!_pcService.isConnected) {
      for (final timer in _shortcutHighlights.values) {
        timer?.cancel();
      }
      _shortcutHighlights.clear();
      return;
    }
    if (openIds == null) return;
    _shortcutHighlights.removeWhere(
      (id, timer) => timer == null && !openIds.contains(id),
    );
    for (final id in openIds) {
      if (_shortcutHighlights[id] case final timer?) {
        timer.cancel();
        _shortcutHighlights[id] = null;
      }
    }
  }

  Future<void> _restoreGridLayout() async {
    final saved = await PcStore.read(_gridLayoutKey);
    if (!mounted || _receivedPcLayout) return;

    // Older builds appended a revision to the cached dimensions.
    final layout = _GridLayout.fromStorage(saved?.split('|').first);
    if (layout != null && layout != _gridLayout) {
      setState(() {
        _gridLayout = layout;
        _shortcutPage = 0;
      });
    }
  }

  void _applyPcGridLayout(PcTelemetry telemetry) {
    final update = telemetry.appGrid;
    final layout = update != null
        ? _GridLayout.fromStorage('${update.rows}x${update.columns}')
        : telemetry.activeProfileId != null
        ? _GridLayout.twoByFour
        : null;
    if (layout == null) return;

    final changed = _gridLayout != layout;
    if (!_receivedPcLayout || changed) {
      unawaited(PcStore.write(_gridLayoutKey, layout.storageValue));
    }
    _receivedPcLayout = true;
    if (changed) {
      setState(() {
        _gridLayout = layout;
        _shortcutPage = 0;
      });
    }
  }

  @override
  void dispose() {
    _pcService.removeListener(_syncPcDeck);
    for (final timer in _shortcutHighlights.values) {
      timer?.cancel();
    }
    _gridEntryController.dispose();
    if (_ownsPcService) {
      _pcService.dispose();
    }
    super.dispose();
  }

  void _openPcPanel() {
    if (!_pcService.isConnected) setState(() => _pcPanelOpen = true);
  }

  void _closePcPanel() => setState(() => _pcPanelOpen = false);

  void _selectProfile(int index, Offset globalOrigin) {
    setState(() {
      _selectedProfile = index;
      _shortcutPage = 0;
    });
    _animateDeckFrom(globalOrigin);
  }

  void _animateDeckFrom(Offset globalOrigin) {
    final stackBox = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    _entryOrigin = stackBox != null
        ? stackBox.globalToLocal(globalOrigin)
        : globalOrigin;
    _gridEntryController.forward(from: 0);
  }

  Future<void> _selectPcProfile(
    PcGridProfile profile,
    Offset globalOrigin,
  ) async {
    if (!_pcService.isConnected || _switchingProfile) return;
    if (_pcService.telemetry?.activeProfileId != profile.id) {
      _switchingProfile = true;
      final selected = await _pcService.selectGridProfile(profile.id);
      if (!mounted) return;
      _switchingProfile = false;
      if (!selected) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _pcService.error ?? 'Could not switch to ${profile.name}.',
            ),
          ),
        );
        return;
      }
      final telemetry = _pcService.telemetry;
      _profileSwitchSnapshot = telemetry?.activeProfileId == profile.id
          ? null
          : telemetry;
    }
    _selectProfile(_productivityProfile, globalOrigin);
  }

  Widget _deckItem(int index, double width, double height) {
    if (_selectedProfile == _multimediaProfile) {
      final action = _mediaActions[index];
      return _DeckActionCard(
        width: width,
        height: height,
        icon: action.icon,
        label: action.label,
        enabled: _pcService.isConnected,
        onRun: () => _pcService.media(action.command),
        onDisabledTap: _openPcPanel,
      );
    }

    final shortcut = _shortcutTiles?[index];
    final app = shortcut == null
        ? _productivityApps[index]
        : _DeckApp.shortcut(shortcut, _shortcutIcons[shortcut.id]);
    final open =
        shortcut != null &&
        _pcService.telemetry?.openShortcutIds?.contains(shortcut.id) == true;
    final highlighted =
        shortcut != null && _shortcutHighlights.containsKey(shortcut.id);
    return _AppCard(
      app: app,
      width: width,
      height: height,
      open: open,
      highlighted: highlighted,
      onTap: shortcut == null
          ? null
          : () => unawaited(_launchShortcut(shortcut)),
    );
  }

  Future<void> _launchShortcut(PcShortcut shortcut) async {
    if (!_pcService.isConnected) {
      _openPcPanel();
      return;
    }
    final current = _pcService.telemetry?.shortcuts;
    if (_switchingProfile ||
        _profileSwitchSnapshot != null ||
        current == null ||
        !current.contains(shortcut)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Wait for the PC shortcuts to sync.')),
      );
      return;
    }

    final id = shortcut.id;
    final open = _pcService.telemetry?.openShortcutIds?.contains(id) == true;
    _shortcutHighlights[id]?.cancel();
    final timeout = open
        ? null
        : Timer(const Duration(seconds: 8), () {
            setState(() => _shortcutHighlights.remove(id));
          });
    setState(() => _shortcutHighlights[id] = timeout);
    final launched = await _pcService.launchShortcut(id);
    if (!mounted || launched) return;
    if (_shortcutHighlights[id] == timeout) {
      timeout?.cancel();
      setState(() => _shortcutHighlights.remove(id));
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_pcService.error ?? 'Could not open ${shortcut.name}.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_pcPanelOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _pcPanelOpen) _closePcPanel();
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

                final horizontalPadding = (width * 0.035).clamp(0.0, 48.0);
                final productivity = _selectedProfile == _productivityProfile;
                final appCount =
                    _shortcutTiles?.length ?? _productivityApps.length;
                final pageCount = (appCount / _gridLayout.slots).ceil();
                final showPager = productivity && pageCount > 1;
                final page = _shortcutPage;
                final pageStart = showPager ? page * _gridLayout.slots : 0;
                final fallbackColumns = width > height && width >= 560
                    ? 4
                    : width >= 300
                    ? 2
                    : 1;
                final columns = productivity
                    ? _gridLayout.columns
                    : fallbackColumns;
                final maxGridWidth = switch (columns) {
                  5 => 1180.0,
                  4 => 1020.0,
                  _ => 560.0,
                };
                const gridScale = 0.92;
                final gridWidth =
                    (width - horizontalPadding * 2).clamp(0.0, maxGridWidth) *
                    gridScale;
                final gap = productivity
                    ? (gridWidth * 0.025).clamp(0.0, 22.0)
                    : columns == 4
                    ? 22.0
                    : 16.0;
                // Left/right edge of the centered app grid, so the floating
                // overlay (clock and bar) lines up with the grid columns.
                final contentInset = (width - gridWidth) / 2;
                // Height reserved so the app grid never sits under the floating
                // profile bar.
                final compactHeight = height < 300;
                final topBarClearance = compactHeight ? 64.0 : 84.0;
                final bottomClearance = showPager
                    ? 48.0
                    : (compactHeight ? 12.0 : 24.0);
                final showClock = gridWidth >= 470;

                final cardWidth = (gridWidth - gap * (columns - 1)) / columns;
                final availableHeight = math.max(
                  0.0,
                  height - topBarClearance - bottomClearance,
                );
                final rowGap = productivity
                    ? math.min(gap, (availableHeight * 0.045).clamp(4.0, 22.0))
                    : gap;

                return Stack(
                  key: _stackKey,
                  children: [
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: Padding(
                          padding: EdgeInsets.only(
                            top: topBarClearance,
                            bottom: bottomClearance,
                            left: horizontalPadding,
                            right: horizontalPadding,
                          ),
                          child: Center(
                            child: AnimatedBuilder(
                              animation: _pcService,
                              builder: (context, _) {
                                if (_selectedProfile == _systemProfile) {
                                  return SizedBox(
                                    width: gridWidth,
                                    height: availableHeight,
                                    child: _SystemView(
                                      service: _pcService,
                                      onConnect: _openPcPanel,
                                      entranceController: _gridEntryController,
                                      entryOrigin: _entryOrigin,
                                      contentInset: contentInset,
                                      topBarClearance: topBarClearance,
                                    ),
                                  );
                                }

                                final itemCount = productivity
                                    ? math.min(
                                        appCount - pageStart,
                                        _gridLayout.slots,
                                      )
                                    : _mediaActions.length;
                                final slotCount = productivity
                                    ? _gridLayout.slots
                                    : itemCount;
                                final rows = (slotCount / columns).ceil();
                                final fitCardHeight = math.max(
                                  productivity ? 40.0 : 48.0,
                                  (availableHeight - rowGap * (rows - 1)) /
                                      rows,
                                );
                                final cardHeight = math.min(
                                  math.max(40.0, cardWidth * 0.8),
                                  fitCardHeight,
                                );
                                final gridHeight =
                                    rows * cardHeight + (rows - 1) * rowGap;
                                final gridTop =
                                    topBarClearance +
                                    math.max(
                                          0.0,
                                          availableHeight - gridHeight,
                                        ) /
                                        2;

                                Widget slot(int index) {
                                  final left =
                                      (index % columns) * (cardWidth + gap);
                                  final top =
                                      (index ~/ columns) *
                                      (cardHeight + rowGap);
                                  return Positioned(
                                    left: left,
                                    top: top,
                                    width: cardWidth,
                                    height: cardHeight,
                                    child: _AppEntrance(
                                      controller: _gridEntryController,
                                      origin: _entryOrigin,
                                      center: Offset(
                                        contentInset + left + cardWidth / 2,
                                        gridTop + top + cardHeight / 2,
                                      ),
                                      cardSize: Size(cardWidth, cardHeight),
                                      child: index < itemCount
                                          ? _deckItem(
                                              pageStart + index,
                                              cardWidth,
                                              cardHeight,
                                            )
                                          : const _EmptyAppSlot(),
                                    ),
                                  );
                                }

                                return SingleChildScrollView(
                                  key: ValueKey(
                                    productivity
                                        ? (_gridLayout, pageStart)
                                        : _multimediaProfile,
                                  ),
                                  child: SizedBox(
                                    width: gridWidth,
                                    height: gridHeight,
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        for (var i = 0; i < slotCount; i++)
                                          slot(i),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (showPager)
                      Positioned(
                        bottom: 4,
                        left: contentInset,
                        right: contentInset,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Previous grid page',
                                onPressed: page == 0
                                    ? null
                                    : () => setState(
                                        () => _shortcutPage = page - 1,
                                      ),
                                icon: const Icon(Icons.chevron_left_rounded),
                              ),
                              MediaQuery.withClampedTextScaling(
                                maxScaleFactor: 1.5,
                                child: Text(
                                  '${page + 1} / $pageCount',
                                  style: const TextStyle(
                                    color: Color(0xFFB7C1CF),
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Next grid page',
                                onPressed: page + 1 == pageCount
                                    ? null
                                    : () => setState(
                                        () => _shortcutPage = page + 1,
                                      ),
                                icon: const Icon(Icons.chevron_right_rounded),
                              ),
                            ],
                          ),
                        ),
                      ),
                    Positioned(
                      top: compactHeight ? 8 : 14,
                      left: contentInset,
                      right: contentInset,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          if (showClock)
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
                              maxWidth: showClock ? gridWidth - 106 : gridWidth,
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: _ProfileBar(
                                selectedIndex: _selectedProfile,
                                onSelected: _selectProfile,
                                onPcProfileSelected: _selectPcProfile,
                                showBattery: gridWidth >= 380,
                                compact: gridWidth < 350,
                                pcService: _pcService,
                                onPcTap: _openPcPanel,
                              ),
                            ),
                          ),
                          if (showClock) const Expanded(child: SizedBox()),
                        ],
                      ),
                    ),
                    if (_pcPanelOpen)
                      Positioned.fill(
                        child: RepaintBoundary(
                          child: PcPanel(
                            service: _pcService,
                            onClose: _closePcPanel,
                          ),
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

class _SystemView extends StatelessWidget {
  const _SystemView({
    required this.service,
    required this.onConnect,
    required this.entranceController,
    required this.entryOrigin,
    required this.contentInset,
    required this.topBarClearance,
  });

  final PcService service;
  final VoidCallback onConnect;
  final Animation<double> entranceController;
  final Offset entryOrigin;
  final double contentInset;
  final double topBarClearance;

  @override
  Widget build(BuildContext context) {
    final telemetry = service.telemetry;
    final connected = service.isConnected;
    final hasData = connected && telemetry != null;
    final gpu = telemetry?.primaryGpu;

    final cpuName = hasData && telemetry.cpuName.isNotEmpty
        ? telemetry.cpuName
        : (connected ? 'Waiting for telemetry…' : 'Connect to your PC');
    final gpuName = hasData
        ? (gpu?.name ?? 'No GPU detected')
        : (connected ? 'Waiting for GPU telemetry…' : 'Connect to your PC');
    final memoryPercent = telemetry?.memoryPercent ?? 0;
    final offlineHint = connected
        ? 'Waiting for telemetry…'
        : 'Connect to your PC';
    final memoryDetail = hasData
        ? 'Available\n'
              '${memoryPercent.round()}% of '
              '${formatBytes(telemetry.memoryTotalBytes)} used'
        : offlineHint;

    Widget cpuCard(double width, double height) => _DeckGraphCard(
      width: width,
      height: height,
      icon: Icons.memory_rounded,
      label: 'CPU',
      subtitle: cpuName,
      value: hasData ? '${telemetry.cpuPercent.round()}%' : '—',
      detail: 'Last 45 s',
      history: hasData ? service.cpuHistory : const <double>[],
      onTap: onConnect,
    );

    Widget gpuCard(double width, double height) => _DeckGraphCard(
      width: width,
      height: height,
      icon: Icons.developer_board_rounded,
      label: 'GPU',
      subtitle: gpuName,
      value: hasData && gpu != null ? '${gpu.usagePercent.round()}%' : '—',
      detail: hasData && gpu != null
          ? (gpu.isDedicated ? 'Dedicated GPU' : 'Integrated GPU')
          : '',
      history: hasData && gpu != null ? service.gpuHistory : const <double>[],
      onTap: onConnect,
    );

    Widget memoryCard(double width, double height) => _DeckStatCard(
      width: width,
      height: height,
      icon: Icons.memory_outlined,
      label: 'Memory',
      value: hasData ? formatBytes(telemetry.memoryAvailableBytes) : '—',
      detail: memoryDetail,
      progress: hasData ? memoryPercent / 100 : null,
      progressColor: _accentBlue,
      onTap: onConnect,
    );

    Widget uptimeCard(double width, double height) => _DeckStatCard(
      width: width,
      height: height,
      icon: Icons.schedule_rounded,
      label: 'Uptime',
      value: hasData ? formatUptime(telemetry.uptimeSeconds) : '—',
      detail: hasData
          ? 'Since ${formatBootTime(telemetry.receivedAt, telemetry.uptimeSeconds)}'
          : offlineHint,
      onTap: onConnect,
    );

    final drives = telemetry?.drives ?? const <PcDrive>[];

    // Each tile flies in from the active profile button, matching the app grid.
    Widget entrance(Widget child, double x, double y, double w, double h) {
      return _AppEntrance(
        controller: entranceController,
        origin: entryOrigin,
        center: Offset(contentInset + x + w / 2, topBarClearance + y + h / 2),
        cardSize: Size(w, h),
        child: child,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final gap = (width * 0.024).clamp(6.0, 18.0);
        final wide = width >= 540 && height >= 120;

        if (!wide) {
          final columns = width < 236 ? 1 : 2;
          final columnWidth = (width - gap * (columns - 1)) / columns;
          final topCardHeight = (columnWidth * 0.85).clamp(120.0, 196.0);
          const memHeight = 108.0;
          final rows = [
            [cpuCard, gpuCard],
            [memoryCard, uptimeCard],
          ];
          final count = math.max(1, drives.length);
          final driveHeight =
              34.0 + count * _driveRowHeight + (count - 1) * _driveRowGap;

          var y = 0.0;
          final cards = <Widget>[];
          for (var group = 0; group < rows.length; group++) {
            final groupHeight = group == 0 ? topCardHeight : memHeight;
            for (var index = 0; index < rows[group].length; index += columns) {
              cards.add(
                Row(
                  children: [
                    for (var col = 0; col < columns; col++) ...[
                      if (col > 0) SizedBox(width: gap),
                      entrance(
                        rows[group][index + col](columnWidth, groupHeight),
                        col * (columnWidth + gap),
                        y,
                        columnWidth,
                        groupHeight,
                      ),
                    ],
                  ],
                ),
              );
              cards.add(SizedBox(height: gap));
              y += groupHeight + gap;
            }
          }

          return SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...cards,
                entrance(
                  _DriveListPanel(
                    drives: drives,
                    connected: connected,
                    onTap: onConnect,
                  ),
                  0,
                  y,
                  width,
                  driveHeight,
                ),
              ],
            ),
          );
        }

        final driveWidth = ((width - gap) * 0.38).clamp(190.0, 420.0);
        final leftWidth = width - gap - driveWidth;
        final memHeight = (height * 0.27).clamp(96.0, 152.0);
        final topHeight = math.max(116.0, height - gap - memHeight);
        // CPU/GPU share the same two columns as memory/uptime so every vertical
        // grid line matches across both rows.
        final columnWidth = (leftWidth - gap) / 2;
        final memY = topHeight + gap;

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: leftWidth,
              height: height,
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    SizedBox(
                      height: topHeight,
                      child: Row(
                        children: [
                          entrance(
                            cpuCard(columnWidth, topHeight),
                            0,
                            0,
                            columnWidth,
                            topHeight,
                          ),
                          SizedBox(width: gap),
                          entrance(
                            gpuCard(columnWidth, topHeight),
                            columnWidth + gap,
                            0,
                            columnWidth,
                            topHeight,
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: gap),
                    SizedBox(
                      height: memHeight,
                      child: Row(
                        children: [
                          entrance(
                            memoryCard(columnWidth, memHeight),
                            0,
                            memY,
                            columnWidth,
                            memHeight,
                          ),
                          SizedBox(width: gap),
                          entrance(
                            uptimeCard(columnWidth, memHeight),
                            columnWidth + gap,
                            memY,
                            columnWidth,
                            memHeight,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(width: gap),
            SizedBox(
              width: driveWidth,
              height: height,
              child: entrance(
                _DriveListPanel(
                  drives: drives,
                  connected: connected,
                  onTap: onConnect,
                ),
                leftWidth + gap,
                0,
                driveWidth,
                height,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _DriveListPanel extends StatelessWidget {
  const _DriveListPanel({
    required this.drives,
    required this.connected,
    required this.onTap,
  });

  final List<PcDrive> drives;
  final bool connected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final boundedHeight = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : null;
        final count = math.max(1, drives.length);
        final rowHeight = boundedHeight == null
            ? _driveRowHeight
            : ((boundedHeight - 36 - (count - 1) * _driveRowGap) / count).clamp(
                60.0,
                80.0,
              );

        final header = Row(
          children: [
            const Icon(
              Icons.storage_rounded,
              size: 16,
              color: Color(0xFF9EC5FF),
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'STORAGE',
                style: TextStyle(
                  color: Color(0xFF9AA1AC),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            if (drives.isNotEmpty)
              Text(
                '${drives.length} ${drives.length == 1 ? 'drive' : 'drives'}',
                style: const TextStyle(
                  color: Color(0xFF6E7683),
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                ),
              ),
          ],
        );

        final Widget empty = _DriveEmpty(
          message: connected
              ? 'No drives reported yet'
              : 'Connect to your PC to see storage',
        );

        if (!connected || drives.isEmpty) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: boundedHeight == null
                ? MainAxisSize.min
                : MainAxisSize.max,
            children: [
              header,
              const SizedBox(height: 8),
              if (boundedHeight == null) empty else Expanded(child: empty),
            ],
          );
        }

        final List<Widget> rows = [
          for (var index = 0; index < drives.length; index++) ...[
            if (index > 0) const SizedBox(height: _driveRowGap),
            _DriveRow(height: rowHeight, drive: drives[index], onTap: onTap),
          ],
        ];

        if (boundedHeight == null) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [header, const SizedBox(height: 8), ...rows],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 8),
            Expanded(
              child: ListView.separated(
                padding: EdgeInsets.zero,
                itemCount: drives.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: _driveRowGap),
                itemBuilder: (context, index) => _DriveRow(
                  height: rowHeight,
                  drive: drives[index],
                  onTap: onTap,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _DriveRow extends StatefulWidget {
  const _DriveRow({
    required this.height,
    required this.drive,
    required this.onTap,
  });

  final double height;
  final PcDrive drive;
  final VoidCallback onTap;

  @override
  State<_DriveRow> createState() => _DriveRowState();
}

class _DriveRowState extends State<_DriveRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final drive = widget.drive;
    final title = '${drive.displayLabel} (${drive.name})';
    final free = formatGigabytes(drive.freeBytes);
    final total = formatGigabytes(drive.totalBytes);
    final h = widget.height;
    final titleSize = (h * 0.18).clamp(12.0, 14.0);
    final detailSize = (h * 0.14).clamp(9.5, 11.5);
    final barHeight = (h * 0.05).clamp(3.0, 4.5);
    final detailStyle = TextStyle(
      color: const Color(0xFF8A93A0),
      fontSize: detailSize,
      fontWeight: FontWeight.w500,
      height: 1.2,
    );

    return Semantics(
      button: true,
      label: '$title, $free available of $total',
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
            height: h,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: _deckCardDecoration(hovered: _hovered, radius: 16),
            // Scale the whole row content down instead of letting it overflow
            // when the panel is short or the phone uses larger text.
            child: LayoutBuilder(
              builder: (context, inner) => MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.25,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: inner.maxWidth,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: const Color(0xFFF2F4F7),
                            fontSize: titleSize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '$free available · $total total',
                            maxLines: 1,
                            style: detailStyle,
                          ),
                        ),
                        SizedBox(height: (h * 0.055).clamp(3.0, 6.0)),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: drive.usedFraction.clamp(0.0, 1.0),
                            minHeight: barHeight,
                            backgroundColor: Colors.white.withValues(
                              alpha: 0.07,
                            ),
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              _accentBlue,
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
        ),
      ),
    );
  }
}

class _DriveEmpty extends StatelessWidget {
  const _DriveEmpty({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: _deckCardDecoration(hovered: false, radius: 16),
      padding: const EdgeInsets.all(18),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.storage_rounded,
              size: 26,
              color: Color(0xFF6E7683),
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFF7E8792),
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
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
    required this.onPcProfileSelected,
    required this.showBattery,
    required this.compact,
    required this.pcService,
    required this.onPcTap,
  });

  final int selectedIndex;
  final _ProfileSelected onSelected;
  final void Function(PcGridProfile, Offset) onPcProfileSelected;
  final bool showBattery;
  final bool compact;
  final PcService pcService;
  final VoidCallback onPcTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 8, vertical: 6),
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
          SizedBox(width: compact ? 4 : 10),
          AnimatedBuilder(
            animation: pcService,
            builder: (context, _) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showBattery) ...[
                    MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.25,
                      child: const _BatteryPill(),
                    ),
                    const SizedBox(width: 8),
                  ],
                  _PcConnectButton(
                    state: pcService.state,
                    compact: compact,
                    pcName: pcService.device?.name,
                    onTap: onPcTap,
                    onDisconnect: pcService.disconnect,
                  ),
                ],
              );
            },
          ),
          SizedBox(width: compact ? 0 : 4),
          Builder(
            builder: (context) {
              return PopupMenuButton<PcGridProfile>(
                tooltip: 'App grid presets',
                position: PopupMenuPosition.under,
                icon: const Icon(
                  Icons.grid_view_rounded,
                  color: Color(0xFFC5CAD1),
                  size: 18,
                ),
                constraints: const BoxConstraints(minWidth: 140),
                color: const Color(0xFF1E2024),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                onSelected: (profile) {
                  final box = context.findRenderObject()! as RenderBox;
                  final origin = box.localToGlobal(
                    box.size.center(Offset.zero),
                  );
                  onPcProfileSelected(profile, origin);
                },
                itemBuilder: (_) {
                  final deck = pcService.telemetry;
                  if (!pcService.isConnected ||
                      deck == null ||
                      deck.profiles.isEmpty) {
                    return [
                      PopupMenuItem<PcGridProfile>(
                        enabled: false,
                        child: Text(
                          pcService.isConnected
                              ? 'No app grid presets received yet.'
                              : 'Connect to your PC to choose a preset.',
                        ),
                      ),
                    ];
                  }
                  return [
                    for (final profile in deck.profiles)
                      CheckedPopupMenuItem<PcGridProfile>(
                        value: profile,
                        checked: profile.id == deck.activeProfileId,
                        child: Text(profile.name),
                      ),
                  ];
                },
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
  const _PcConnectButton({
    required this.state,
    required this.compact,
    required this.pcName,
    required this.onTap,
    required this.onDisconnect,
  });

  final PcConnectionState state;
  final bool compact;
  final String? pcName;
  final VoidCallback onTap;
  final VoidCallback onDisconnect;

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

    final radius = BorderRadius.circular(12);
    final badge = AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOut,
      padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 9, vertical: 7),
      decoration: BoxDecoration(
        color: connected
            ? green.withValues(alpha: 0.12)
            : Colors.white.withValues(alpha: 0.04),
        borderRadius: radius,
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
            width: compact ? 57 : 66,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: FittedBox(
                key: ValueKey(label),
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.1,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return Tooltip(
      message: 'PC connection',
      child: Semantics(
        label: 'PC connection',
        button: true,
        child: Material(
          color: Colors.transparent,
          child: connected
              ? PopupMenuButton<bool>(
                  tooltip: '',
                  position: PopupMenuPosition.under,
                  borderRadius: radius,
                  onSelected: (_) => onDisconnect(),
                  itemBuilder: (_) => [
                    PopupMenuItem<bool>(
                      enabled: false,
                      child: Text(pcName ?? 'Windows PC'),
                    ),
                    const PopupMenuItem<bool>(
                      value: true,
                      child: Text('Disconnect'),
                    ),
                  ],
                  child: badge,
                )
              : InkWell(onTap: onTap, borderRadius: radius, child: badge),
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

BoxDecoration _deckCardDecoration({
  required bool hovered,
  bool highlighted = false,
  double radius = 24,
}) {
  return BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: highlighted
          ? const [Color(0xFF163328), Color(0xFF111B16)]
          : hovered
          ? const [Color(0xFF22262C), Color(0xFF16181C)]
          : const [Color(0xFF1F2226), Color(0xFF15171A)],
    ),
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(
      color: highlighted
          ? _openAppGreen
          : hovered
          ? const Color(0xFF3D424B)
          : const Color(0xFF2A2D32),
      width: highlighted ? 1.6 : 1,
    ),
    boxShadow: highlighted
        ? [
            BoxShadow(
              color: _openAppGreen.withValues(alpha: 0.26),
              blurRadius: 14,
              spreadRadius: 0,
            ),
            BoxShadow(
              color: _openAppGreen.withValues(alpha: 0.09),
              blurRadius: 24,
              spreadRadius: 1,
            ),
          ]
        : hovered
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
  );
}

/// A deck tile that fires a PC action (media keys, volume, ...).
class _DeckActionCard extends StatefulWidget {
  const _DeckActionCard({
    required this.width,
    required this.height,
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onRun,
    required this.onDisabledTap,
  });

  final double width;
  final double height;
  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onRun;
  final VoidCallback onDisabledTap;

  @override
  State<_DeckActionCard> createState() => _DeckActionCardState();
}

class _DeckActionCardState extends State<_DeckActionCard> {
  bool _hovered = false;
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  void _handleTap() {
    if (!widget.enabled) {
      widget.onDisabledTap();
      return;
    }
    widget.onRun();
  }

  @override
  Widget build(BuildContext context) {
    final compact = widget.height < 96;
    final iconSize = compact
        ? (widget.height * 0.3).clamp(15.0, 30.0)
        : (widget.height * 0.32).clamp(20.0, 62.0);
    final labelSize = (math.min(widget.width, widget.height) * 0.11).clamp(
      9.0,
      16.0,
    );
    final enabled = widget.enabled;

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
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
          child: AnimatedScale(
            scale: _pressed ? 0.95 : (_hovered ? 1.03 : 1.0),
            duration: Duration(milliseconds: _pressed ? 90 : 200),
            curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 180),
              opacity: enabled ? 1 : 0.5,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                width: widget.width,
                height: widget.height,
                decoration: _deckCardDecoration(hovered: _hovered || _pressed),
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.2,
                  child: compact
                      ? Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: widget.width * 0.08,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                widget.icon,
                                size: iconSize,
                                color: const Color(0xFFEAF2FF),
                              ),
                              SizedBox(width: widget.width * 0.05),
                              Flexible(
                                child: Text(
                                  widget.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: const Color(0xFFF5F5F6),
                                    fontSize: labelSize,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      : Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: widget.width * 0.08,
                            vertical: widget.height * 0.1,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                widget.icon,
                                size: iconSize,
                                color: const Color(0xFFEAF2FF),
                              ),
                              SizedBox(height: widget.height * 0.06),
                              Text(
                                widget.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: const Color(0xFFF5F5F6),
                                  fontSize: labelSize,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              SizedBox(height: widget.height * 0.03),
                              Text(
                                enabled ? 'Tap to send' : 'Connect to use',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: const Color(0xFF7E8792),
                                  fontSize: (labelSize * 0.78).clamp(8.0, 12.0),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A deck tile that shows a live PC metric.
class _DeckStatCard extends StatefulWidget {
  const _DeckStatCard({
    required this.width,
    required this.height,
    required this.icon,
    required this.label,
    required this.value,
    required this.detail,
    required this.onTap,
    this.progress,
    this.progressColor,
  });

  final double width;
  final double height;
  final IconData icon;
  final String label;
  final String value;
  final String detail;
  final double? progress;
  final Color? progressColor;
  final VoidCallback onTap;

  @override
  State<_DeckStatCard> createState() => _DeckStatCardState();
}

class _DeckStatCardState extends State<_DeckStatCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final compact = widget.height < 96;
    final labelSize = (widget.height * 0.082).clamp(9.0, 13.0);
    final valueSize = (widget.height * 0.28).clamp(15.0, 40.0);
    final detailSize = (widget.height * 0.095).clamp(11.0, 15.0);
    final iconSize = (widget.height * 0.15).clamp(14.0, 22.0);

    return Semantics(
      button: true,
      label: '${widget.label} ${widget.value}',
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
            decoration: _deckCardDecoration(hovered: _hovered),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.2,
              child: compact
                  ? Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: widget.width * 0.08,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            widget.icon,
                            size: iconSize,
                            color: const Color(0xFF9EC5FF),
                          ),
                          SizedBox(width: widget.width * 0.05),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.label.toUpperCase(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: const Color(0xFF9AA1AC),
                                    fontSize: labelSize,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                                Text(
                                  widget.value,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: const Color(0xFFF5F5F6),
                                    fontSize: valueSize,
                                    fontWeight: FontWeight.w600,
                                    height: 1.15,
                                  ),
                                ),
                                if (widget.progress != null) ...[
                                  const SizedBox(height: 3),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(2),
                                    child: LinearProgressIndicator(
                                      value: widget.progress!.clamp(0.0, 1.0),
                                      minHeight: 3,
                                      backgroundColor: Colors.white.withValues(
                                        alpha: 0.08,
                                      ),
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        widget.progressColor ??
                                            _progressColor(widget.progress!),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    )
                  : Padding(
                      padding: EdgeInsets.fromLTRB(
                        widget.width * 0.08,
                        widget.height * 0.09,
                        widget.width * 0.08,
                        widget.height * 0.1,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                widget.icon,
                                size: iconSize,
                                color: const Color(0xFF9EC5FF),
                              ),
                              SizedBox(width: widget.width * 0.04),
                              Expanded(
                                child: Text(
                                  widget.label.toUpperCase(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: const Color(0xFF9AA1AC),
                                    fontSize: labelSize,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      widget.value,
                                      maxLines: 1,
                                      style: TextStyle(
                                        color: const Color(0xFFF5F5F6),
                                        fontSize: valueSize,
                                        fontWeight: FontWeight.w600,
                                        height: 1.1,
                                      ),
                                    ),
                                    if (widget.detail.isNotEmpty) ...[
                                      const SizedBox(height: 3),
                                      Text(
                                        widget.detail,
                                        maxLines: 2,
                                        style: TextStyle(
                                          color: const Color(0xFF8A93A0),
                                          fontSize: detailSize,
                                          fontWeight: FontWeight.w500,
                                          height: 1.3,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (widget.progress != null) ...[
                            SizedBox(height: widget.height * 0.05),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: LinearProgressIndicator(
                                value: widget.progress!.clamp(0.0, 1.0),
                                minHeight: 4,
                                backgroundColor: Colors.white.withValues(
                                  alpha: 0.08,
                                ),
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  widget.progressColor ??
                                      _progressColor(widget.progress!),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A deck tile that shows a live metric with a rolling history graph.
class _DeckGraphCard extends StatefulWidget {
  const _DeckGraphCard({
    required this.width,
    required this.height,
    required this.icon,
    required this.label,
    required this.value,
    required this.detail,
    required this.history,
    required this.onTap,
    this.subtitle = '',
  });

  final double width;
  final double height;
  final IconData icon;
  final String label;
  final String value;
  final String detail;
  final List<double> history;
  final VoidCallback onTap;
  final String subtitle;

  @override
  State<_DeckGraphCard> createState() => _DeckGraphCardState();
}

class _DeckGraphCardState extends State<_DeckGraphCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final h = widget.height;
    final w = widget.width;
    final compact = h < 96;
    final labelSize = (h * 0.075).clamp(8.0, 12.0);
    final subtitleSize = (h * 0.062).clamp(8.5, 12.5);
    final valueSize = (h * 0.2).clamp(14.0, 44.0);
    final detailSize = (h * 0.057).clamp(7.5, 11.0);
    final iconSize = (h * 0.14).clamp(12.0, 24.0);
    final padding = EdgeInsets.symmetric(
      horizontal: w * 0.08,
      vertical: h * 0.09,
    );

    final labelText = Text(
      widget.label.toUpperCase(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: const Color(0xFF9AA1AC),
        fontSize: labelSize,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.5,
      ),
    );
    final valueText = Text(
      widget.value,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: const Color(0xFFF5F5F6),
        fontSize: valueSize,
        fontWeight: FontWeight.w600,
        height: 1.05,
      ),
    );
    final detailText = Text(
      widget.detail,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.right,
      style: TextStyle(
        color: const Color(0xFF7E8792),
        fontSize: detailSize,
        fontWeight: FontWeight.w500,
      ),
    );
    final subtitleText = Text(
      widget.subtitle,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: const Color(0xFFB4BBC5),
        fontSize: subtitleSize,
        fontWeight: FontWeight.w500,
        height: 1.22,
      ),
    );
    final iconWidget = Icon(
      widget.icon,
      size: iconSize,
      color: const Color(0xFF9EC5FF),
    );

    final Widget body;
    if (compact) {
      body = Padding(
        padding: padding,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            iconWidget,
            SizedBox(width: w * 0.04),
            Expanded(
              flex: 4,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [labelText, valueText],
              ),
            ),
            SizedBox(width: w * 0.04),
            Expanded(flex: 5, child: _Sparkline(values: widget.history)),
          ],
        ),
      );
    } else {
      body = Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                iconWidget,
                SizedBox(width: w * 0.04),
                Expanded(child: labelText),
              ],
            ),
            if (widget.subtitle.isNotEmpty) ...[
              SizedBox(height: h * 0.03),
              subtitleText,
            ],
            SizedBox(height: h * 0.04),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                valueText,
                SizedBox(width: w * 0.03),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: valueSize * 0.08),
                    child: detailText,
                  ),
                ),
              ],
            ),
            SizedBox(height: h * 0.045),
            Expanded(child: _Sparkline(values: widget.history)),
          ],
        ),
      );
    }

    return Semantics(
      button: true,
      label: '${widget.label} ${widget.value}',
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
            width: w,
            height: h,
            decoration: _deckCardDecoration(hovered: _hovered),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.2,
              child: body,
            ),
          ),
        ),
      ),
    );
  }
}

class _Sparkline extends StatelessWidget {
  const _Sparkline({required this.values});

  final List<double> values;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        painter: _SparklinePainter(values: values),
        size: Size.infinite,
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  const _SparklinePainter({required this.values});

  final List<double> values;

  static const Color _lineColor = Color(0xFF5AA2FF);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final grid = Paint()
      ..strokeWidth = 1
      ..color = Colors.white.withValues(alpha: 0.055);
    for (final fraction in const [0.25, 0.5, 0.75]) {
      final y = size.height * fraction;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    if (values.isEmpty) return;

    final step = values.length > 1 ? size.width / (values.length - 1) : 0.0;

    Offset pointAt(int index) {
      final percent = values[index].clamp(0.0, 100.0) / 100;
      return Offset(
        values.length > 1 ? index * step : size.width,
        size.height - percent * size.height,
      );
    }

    final first = pointAt(0);
    final last = pointAt(values.length - 1);

    final line = Path()..moveTo(first.dx, first.dy);
    for (var index = 1; index < values.length; index++) {
      final previous = pointAt(index - 1);
      final current = pointAt(index);
      final mid = Offset(
        (previous.dx + current.dx) / 2,
        (previous.dy + current.dy) / 2,
      );
      line.quadraticBezierTo(previous.dx, previous.dy, mid.dx, mid.dy);
    }
    line.lineTo(last.dx, last.dy);

    final fill = Path.from(line)
      ..lineTo(last.dx, size.height)
      ..lineTo(first.dx, size.height)
      ..close();
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          _lineColor.withValues(alpha: 0.3),
          _lineColor.withValues(alpha: 0.02),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawPath(fill, fillPaint);

    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = _lineColor;
    canvas.drawPath(line, linePaint);

    canvas.drawCircle(
      last,
      5,
      Paint()..color = _lineColor.withValues(alpha: 0.2),
    );
    canvas.drawCircle(last, 2.4, Paint()..color = _lineColor);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) => true;
}

Color _progressColor(double value) {
  if (value >= 0.9) return const Color(0xFFFF5C5C);
  if (value >= 0.7) return const Color(0xFFFFC24B);
  return _accentBlue;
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

class _EmptyAppSlot extends StatelessWidget {
  const _EmptyAppSlot();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      key: const ValueKey('empty-app-slot'),
      decoration: BoxDecoration(
        color: const Color(0xFF101215),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF25282D)),
      ),
    );
  }
}

class _AppCard extends StatefulWidget {
  const _AppCard({
    required this.app,
    required this.width,
    required this.height,
    required this.open,
    required this.highlighted,
    required this.onTap,
  });

  final _DeckApp app;
  final double width;
  final double height;
  final bool open;
  final bool highlighted;
  final VoidCallback? onTap;

  @override
  State<_AppCard> createState() => _AppCardState();
}

class _AppCardState extends State<_AppCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final showGreen = widget.open || widget.highlighted;
    final inset = (widget.height * 0.05).clamp(2.0, 8.0);
    final labelGap = (widget.height * 0.025).clamp(1.0, 4.0);
    final indicatorSize = (widget.height * 0.06).clamp(3.0, 6.0);
    final indicatorGap = (widget.height * 0.015).clamp(1.0, 2.0);
    final bottomInset = (widget.height * 0.023).clamp(1.5, 4.0);
    final labelSize = (math.min(widget.width, widget.height) * 0.12).clamp(
      9.0,
      18.0,
    );

    return Semantics(
      button: true,
      label: widget.app.name,
      value: widget.open
          ? 'Open on PC'
          : widget.highlighted
          ? 'Opening on PC'
          : null,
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
            decoration: _deckCardDecoration(
              highlighted: widget.highlighted || (_hovered && widget.open),
              hovered: _hovered,
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(inset, inset, inset, bottomInset),
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.25,
                child: Column(
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) => Center(
                          child: _AppIcon(
                            app: widget.app,
                            size: constraints.biggest.shortestSide * 0.85,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: labelGap),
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
                    SizedBox(height: indicatorGap),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: indicatorSize,
                      height: indicatorSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: showGreen
                            ? _openAppGreen
                            : const Color(0xFF777B81),
                        boxShadow: showGreen
                            ? [
                                BoxShadow(
                                  color: _openAppGreen.withValues(alpha: 0.8),
                                  blurRadius: 8,
                                  spreadRadius: 1,
                                ),
                              ]
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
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
    if (_DeckApp._websiteAssets.containsKey(app.icon)) return _fallback();

    if (app.iconPng case final png?) {
      return Image.memory(
        png,
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        excludeFromSemantics: true,
        errorBuilder: (context, error, stack) => _fallback(),
      );
    }
    return _fallback();
  }

  Widget _fallback() {
    final asset = app.asset;

    if (asset == null) {
      final (icon, color) = switch (app.icon) {
        'website' => (Icons.language_rounded, const Color(0xFF92B7FC)),
        _ => (Icons.desktop_windows_rounded, const Color(0xFF92B7FC)),
      };
      return Icon(icon, size: size, color: color);
    }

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
}

class _DeckApp {
  const _DeckApp({required this.name, required this.asset})
    : icon = null,
      iconPng = null;

  _DeckApp.shortcut(PcShortcut shortcut, this.iconPng)
    : name = shortcut.name,
      icon = shortcut.icon,
      asset =
          _websiteAssets[shortcut.icon] ??
          switch (shortcut.icon) {
            'chrome' => 'assets/icons/chrome.svg',
            'edge' => 'assets/icons/edge.svg',
            'vscode' => 'assets/icons/vscode.svg',
            'explorer' => 'assets/icons/fileexplorer.svg',
            'unity' => 'assets/icons/unity.svg',
            'spotify' => 'assets/icons/spotify.svg',
            _ => null,
          };

  static const _websiteAssets = {
    'chatgpt': 'assets/icons/openai.svg',
    'gemini': 'assets/icons/gemini.svg',
    'github': 'assets/icons/github.svg',
    'claude': 'assets/icons/claude.svg',
    'youtube': 'assets/icons/youtube.svg',
    'gmail': 'assets/icons/gmail.svg',
    'facebook': 'assets/icons/facebook.svg',
  };

  final String name;
  final String? asset;
  final String? icon;
  final Uint8List? iconPng;
}
