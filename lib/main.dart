import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'home/home_screen.dart';
import 'home/win_deck_splash.dart';

Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(WinDeckApp(firstFrameRendered: binding.waitUntilFirstFrameRasterized));
}

class WinDeckApp extends StatelessWidget {
  const WinDeckApp({super.key, this.firstFrameRendered});

  final Future<void>? firstFrameRendered;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Win Deck',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        fontFamily: 'Segoe UI',
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2F86FF),
          brightness: Brightness.dark,
        ),
        splashFactory: NoSplash.splashFactory,
      ),
      home: WinDeckSplash(
        firstFrameRendered: firstFrameRendered,
        child: const HomeScreen(),
      ),
    );
  }
}
