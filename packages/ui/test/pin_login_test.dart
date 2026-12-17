import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<List<String>> pumpPad(WidgetTester tester) async {
    final submitted = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: PinLoginScreen(
          title: 'Test',
          onSubmit: (pin) async {
            submitted.add(pin);
            return pin == '1234' ? null : 'Wrong PIN';
          },
        ),
      ),
    );
    return submitted;
  }

  testWidgets('a PIN can be typed on the keyboard and sent with Enter', (
    tester,
  ) async {
    final submitted = await pumpPad(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1, character: '1');
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2, character: '2');
    await tester.sendKeyEvent(LogicalKeyboardKey.numpad3, character: '3');
    await tester.sendKeyEvent(LogicalKeyboardKey.digit9, character: '9');
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit4, character: '4');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(submitted, ['1234']);
  });

  testWidgets('keyboard and on-screen pad can be mixed; letters are ignored', (
    tester,
  ) async {
    final submitted = await pumpPad(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA, character: 'a');
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1, character: '1');
    await tester.tap(find.text('2'));
    await tester.pump();
    // typing still works after clicking the pad
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3, character: '3');
    await tester.tap(find.text('4'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
    await tester.pump();
    expect(submitted, ['1234']);
  });
}
