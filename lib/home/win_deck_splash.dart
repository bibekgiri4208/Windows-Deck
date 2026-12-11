import 'package:material_ui/material_ui.dart';

/// Plays once when the app starts while the deck restores its cached settings.
class WinDeckSplash extends StatefulWidget {
  const WinDeckSplash({super.key, required this.child});

  final Widget child;

  @override
  State<WinDeckSplash> createState() => _WinDeckSplashState();
}

class _WinDeckSplashState extends State<WinDeckSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _intro.value = 1;
    } else if (_intro.isDismissed && !_intro.isAnimating) {
      _intro.forward();
    }
  }

  @override
  void dispose() {
    _intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _intro,
      child: widget.child,
      builder: (context, child) {
        final playing = !_intro.isCompleted;
        return Stack(
          fit: StackFit.expand,
          children: [
            ExcludeSemantics(
              excluding: playing,
              child: ExcludeFocus(
                excluding: playing,
                child: AbsorbPointer(absorbing: playing, child: child),
              ),
            ),
            if (playing) _SplashArtwork(animation: _intro),
          ],
        );
      },
    );
  }
}

class _SplashArtwork extends StatelessWidget {
  const _SplashArtwork({required this.animation});

  final Animation<double> animation;

  static const _colors = [
    Color(0xFF00DAF2),
    Color(0xFF008CF0),
    Color(0xFF1CBAEF),
    Color(0xFF2454ED),
  ];

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: animation.drive(
        Tween(begin: 1.0, end: 0.0).chain(
          CurveTween(curve: const Interval(0.83, 1, curve: Curves.easeInOut)),
        ),
      ),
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
                    dimension: 120,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (var index = 0; index < _colors.length; index++)
                          Positioned(
                            left: (index % 2) * 63.0,
                            top: (index ~/ 2) * 63.0,
                            child: ScaleTransition(
                              scale: animation.drive(
                                CurveTween(
                                  curve: Interval(
                                    index * 0.075,
                                    index * 0.075 + 0.30,
                                    curve: Curves.easeOutBack,
                                  ),
                                ),
                              ),
                              child: Container(
                                width: 57,
                                height: 57,
                                decoration: BoxDecoration(
                                  color: _colors[index],
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  FadeTransition(
                    opacity: animation.drive(
                      CurveTween(
                        curve: const Interval(
                          0.49,
                          0.69,
                          curve: Curves.easeOut,
                        ),
                      ),
                    ),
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
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
