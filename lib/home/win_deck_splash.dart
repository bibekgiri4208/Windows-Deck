import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

const _splashDuration = Duration(milliseconds: 3600);
const _entranceEnd = Duration(milliseconds: 1240);
const _maxEntranceFrame = Duration(milliseconds: 40);

/// Plays once when the app starts, then reveals the deck.
class WinDeckSplash extends StatefulWidget {
  const WinDeckSplash({
    super.key,
    required this.child,
    this.firstFrameRendered,
  });

  final Widget child;
  final Future<void>? firstFrameRendered;

  @override
  State<WinDeckSplash> createState() => _WinDeckSplashState();
}

class _WinDeckSplashState extends State<WinDeckSplash>
    with TickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(vsync: this);
  late final Ticker _frames = createTicker(_advance);
  Duration _previousFrame = Duration.zero;
  Duration _elapsed = Duration.zero;
  bool _showDeck = false;

  @override
  void initState() {
    super.initState();
    // A frame can finish building before the engine displays it. Let the
    // engine render the splash before starting the logo animation.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final firstFrame = widget.firstFrameRendered;
      if (firstFrame != null) await firstFrame;
      if (!mounted) return;
      _frames.start();
    });
  }

  void _advance(Duration timestamp) {
    final frameTime = timestamp - _previousFrame;
    _previousFrame = timestamp;
    // A cold-start stall should cost time, not skip the cube entrances.
    _elapsed += _elapsed < _entranceEnd && frameTime > _maxEntranceFrame
        ? _maxEntranceFrame
        : frameTime;
    _intro.value = _elapsed.inMicroseconds / _splashDuration.inMicroseconds;
    if (_intro.isCompleted) {
      _frames.stop();
      setState(() {});
    } else if (!_showDeck && _elapsed >= _entranceEnd) {
      // Restore the deck during the hold, once the entrance has finished.
      setState(() => _showDeck = true);
    }
  }

  @override
  void dispose() {
    _frames.dispose();
    _intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playing = !_intro.isCompleted;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_showDeck)
          ExcludeSemantics(
            excluding: playing,
            child: ExcludeFocus(
              excluding: playing,
              child: AbsorbPointer(absorbing: playing, child: widget.child),
            ),
          ),
        if (playing)
          _SplashArtwork(
            animation: _intro,
            reducedMotion: MediaQuery.disableAnimationsOf(context),
          ),
      ],
    );
  }
}

class _SplashArtwork extends StatelessWidget {
  const _SplashArtwork({required this.animation, required this.reducedMotion});

  final Animation<double> animation;
  final bool reducedMotion;

  static const _tileColors = [
    [Color(0xFF11DDF1), Color(0xFF00D1EA)],
    [Color(0xFF009CF7), Color(0xFF0381E9)],
    [Color(0xFF28C4EE), Color(0xFF17B3E8)],
    [Color(0xFF3261F7), Color(0xFF204BE9)],
  ];

  static const _cubeMotionMs = 640;
  static final _cubeSpring = SpringSimulation(
    SpringDescription.withDampingRatio(mass: 1, stiffness: 300, ratio: 0.70),
    0.54,
    1,
    0,
    snapToEnd: true,
    tolerance: const Tolerance(distance: 0.0005, velocity: 0.01),
  );

  Animation<double> _reveal(
    int startMs,
    int endMs, {
    Curve curve = Curves.easeInOutSine,
  }) {
    final duration = _splashDuration.inMilliseconds;
    return animation.drive(
      CurveTween(
        curve: Interval(startMs / duration, endMs / duration, curve: curve),
      ),
    );
  }

  Widget _cube(int index) {
    final startsAt = 180 + index * 140;
    final fadeIn = _reveal(startsAt, startsAt + 150);
    final opacity = index == 0
        ? fadeIn.drive(Tween(begin: 0.28, end: 1.0))
        : fadeIn;
    final motion = reducedMotion
        ? kAlwaysCompleteAnimation
        : _reveal(startsAt, startsAt + _cubeMotionMs, curve: Curves.linear);
    return Positioned(
      left: (index % 2) * 76.0,
      top: (index ~/ 2) * 76.0,
      child: FadeTransition(
        opacity: opacity,
        child: MatrixTransition(
          animation: motion,
          alignment: Alignment.bottomCenter,
          onTransform: (progress) {
            final scale = _cubeSpring.x(progress * _cubeMotionMs / 1000);
            final overshoot = math.max(0.0, scale - 1);
            // Let the spring's first overshoot bend the tile. Squaring it
            // brings the deformation in smoothly as the tile passes full size.
            final flex = 40 * overshoot * overshoot;
            return Matrix4.diagonal3Values(scale + flex, scale - 2.3 * flex, 1);
          },
          child: Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: _tileColors[index],
              ),
              borderRadius: BorderRadius.circular(17),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wordmark = _reveal(740, 1190, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: ReverseAnimation(_reveal(3200, _splashDuration.inMilliseconds)),
      child: Material(
        color: Colors.black,
        child: SafeArea(
          minimum: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox.square(
                    dimension: 144,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (var index = 0; index < _tileColors.length; index++)
                          _cube(index),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  SlideTransition(
                    position: reducedMotion
                        ? const AlwaysStoppedAnimation(Offset.zero)
                        : wordmark.drive(
                            Tween(
                              begin: const Offset(0, 0.16),
                              end: Offset.zero,
                            ),
                          ),
                    child: FadeTransition(
                      opacity: wordmark,
                      child: const Text(
                        'Win Deck',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 36,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.5,
                          height: 1.1,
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
