import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:material_ui/material_ui.dart';

/// Root widget of the counter app (POS, Back Office and the hub).
class CounterApp extends StatelessWidget {
  const CounterApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DishBoard Counter',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const _HomeScreen(),
    );
  }
}

class _HomeScreen extends StatelessWidget {
  const _HomeScreen();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('DishBoard', style: textTheme.displayMedium),
            const SizedBox(height: 8),
            Text('Counter', style: textTheme.titleLarge),
            const SizedBox(height: 24),
            Text(
              'Hub not started yet. Foundation build.',
              style: textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            // Proves the shared domain package is wired into the app.
            Text(
              'Sample amount: ${const Money.fromRupees(1138).format()}',
              style: textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
