import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A small remembered setting. Reading or writing never throws: if storage
/// is unavailable the app simply forgets the choice.
class _Prefs {
  static Future<String?> read(String key) async {
    try {
      return (await SharedPreferences.getInstance()).getString(key);
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(String key, String value) async {
    try {
      await (await SharedPreferences.getInstance()).setString(key, value);
    } catch (_) {}
  }
}

/// Light, dark, or follow the device. Remembered between runs.
class ThemeModeNotifier extends Notifier<ThemeMode> {
  static const _key = 'ui.themeMode';

  @override
  ThemeMode build() {
    _load();
    return ThemeMode.system;
  }

  Future<void> _load() async {
    final v = await _Prefs.read(_key);
    final m = ThemeMode.values.where((e) => e.name == v).firstOrNull;
    if (m != null) state = m;
  }

  void set(ThemeMode mode) {
    state = mode;
    _Prefs.write(_key, mode.name);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

/// Which floor the tables screen shows: a floor id, or [allFloors].
class TablesViewNotifier extends Notifier<String?> {
  static const _key = 'ui.tablesView';
  static const allFloors = 'all';

  @override
  String? build() {
    _load();
    return null;
  }

  Future<void> _load() async {
    final v = await _Prefs.read(_key);
    if (v != null && state == null) state = v;
  }

  void set(String view) {
    state = view;
    _Prefs.write(_key, view);
  }
}

final tablesViewProvider = NotifierProvider<TablesViewNotifier, String?>(
  TablesViewNotifier.new,
);

/// Whether paying an unprinted bill prints it. Remembered between runs.
class PrintBillOnPayNotifier extends Notifier<bool> {
  static const _key = 'ui.printBillOnPay';

  @override
  bool build() {
    _load();
    return true;
  }

  Future<void> _load() async {
    final v = await _Prefs.read(_key);
    if (v != null) state = v == 'true';
  }

  void set(bool v) {
    state = v;
    _Prefs.write(_key, '$v');
  }
}

final printBillOnPayProvider = NotifierProvider<PrintBillOnPayNotifier, bool>(
  PrintBillOnPayNotifier.new,
);

/// App bar button to pick the theme.
class ThemeButton extends ConsumerWidget {
  const ThemeButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    return PopupMenuButton<ThemeMode>(
      key: const Key('theme-button'),
      tooltip: 'Theme',
      icon: Icon(switch (mode) {
        ThemeMode.light => Icons.light_mode_outlined,
        ThemeMode.dark => Icons.dark_mode_outlined,
        ThemeMode.system => Icons.brightness_auto_outlined,
      }),
      initialValue: mode,
      onSelected: ref.read(themeModeProvider.notifier).set,
      itemBuilder: (_) => const [
        PopupMenuItem(value: ThemeMode.system, child: Text('Same as device')),
        PopupMenuItem(value: ThemeMode.light, child: Text('Light')),
        PopupMenuItem(value: ThemeMode.dark, child: Text('Dark')),
      ],
    );
  }
}
