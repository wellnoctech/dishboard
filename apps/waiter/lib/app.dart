import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:material_ui/material_ui.dart';

/// Root widget of the waiter app.
class WaiterApp extends StatelessWidget {
  const WaiterApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DishBoard Waiter',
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
            Text('Waiter', style: textTheme.titleLarge),
            const SizedBox(height: 24),
            Text(
              'Looking for the counter hub is not built yet.',
              style: textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            // Proves the shared protocol package is wired into the app.
            Text(
              'Hub protocol version $hubProtocolVersion',
              style: textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
