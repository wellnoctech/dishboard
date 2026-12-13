import 'package:dishboard_counter/app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows the DishBoard counter home screen', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: CounterApp()));

    expect(find.text('DishBoard'), findsOneWidget);
    expect(find.text('Counter'), findsOneWidget);
    expect(find.text('Sample amount: ₹1,138.00'), findsOneWidget);
  });
}
