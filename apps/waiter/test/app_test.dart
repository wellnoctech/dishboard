import 'package:dishboard_waiter/app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows the DishBoard waiter home screen', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: WaiterApp()));

    expect(find.text('DishBoard'), findsOneWidget);
    expect(find.text('Waiter'), findsOneWidget);
    expect(find.text('Hub protocol version 1'), findsOneWidget);
  });
}
