import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:win_deck/main.dart';

void main() {
  testWidgets('home screen shows the deck apps', (tester) async {
    await tester.pumpWidget(const WinDeckApp());

    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('Spotify'), findsOneWidget);
    expect(find.text('Chrome'), findsOneWidget);
    expect(find.text('VS Code'), findsOneWidget);
    expect(find.text('Notes'), findsOneWidget);
    expect(find.text('Terminal'), findsOneWidget);
    expect(find.text('ChatGPT'), findsOneWidget);
    expect(find.text('Edge'), findsOneWidget);
    expect(find.text('Notepad'), findsOneWidget);
  });

  testWidgets('dock selection glides to the tapped item', (tester) async {
    await tester.pumpWidget(const WinDeckApp());

    AnimatedPositioned indicator() =>
        tester.widget<AnimatedPositioned>(find.byType(AnimatedPositioned));

    final initialLeft = indicator().left!;
    expect(indicator().duration, const Duration(milliseconds: 340));

    await tester.tap(find.byIcon(Icons.headphones_outlined));
    await tester.pumpAndSettle();

    expect(indicator().left, greaterThan(initialLeft));
  });
}
