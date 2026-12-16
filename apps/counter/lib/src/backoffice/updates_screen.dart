import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:dishboard_updater/dishboard_updater.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../update_service.dart';

/// Version, "check for updates", and installing a new release safely.
class UpdatesScreen extends ConsumerStatefulWidget {
  const UpdatesScreen({super.key});
  @override
  ConsumerState<UpdatesScreen> createState() => _UpdatesScreenState();
}

class _UpdatesScreenState extends ConsumerState<UpdatesScreen> {
  bool _busy = false;
  bool _checked = false;
  AvailableUpdate? _update;
  double? _progress;
  String? _message;
  List<String> _blockers = const [];

  Future<void> _check() async {
    setState(() {
      _busy = true;
      _message = null;
      _blockers = const [];
    });
    final s = await ref.read(updateServiceProvider.future);
    final r = await s.check();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _checked = true;
      _update = r.update;
      _message = r.error;
    });
  }

  Future<void> _install() async {
    final s = await ref.read(updateServiceProvider.future);
    final blockers = await s.installBlockers();
    if (blockers.isNotEmpty) {
      return setState(() => _blockers = blockers);
    }
    if (!mounted) return;
    final ok = await confirm(
      context,
      'Install DishBoard ${_update!.manifest.version}?',
      'DishBoard closes for about a minute and opens again by itself. '
          'A backup is taken first. Phones reconnect on their own.',
      yes: 'Install now',
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _progress = 0;
      _blockers = const [];
      _message = null;
    });
    try {
      final file = await s.download(
        _update!,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      await s.install(file);
    } on UpdateException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
          _message = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final version = ref.watch(appVersionProvider).value;
    return Scaffold(
      appBar: AppBar(title: const Text('App updates')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('DishBoard Counter'),
            subtitle: Text(
              version == null ? '' : 'Version $version',
              key: const Key('app-version'),
            ),
          ),
          const SizedBox(height: 8),
          if (_update != null) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Version ${_update!.manifest.version} is available',
                      key: const Key('update-available'),
                      style: t.textTheme.titleMedium,
                    ),
                    if (_update!.required)
                      Text(
                        'This update is required.',
                        style: TextStyle(color: t.colorScheme.error),
                      ),
                    if (_update!.manifest.notes.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(_update!.manifest.notes),
                    ],
                    const SizedBox(height: 12),
                    if (_progress != null || _busy)
                      LinearProgressIndicator(value: _progress)
                    else
                      FilledButton(
                        key: const Key('update-install'),
                        onPressed: _install,
                        child: const Text('Download and install'),
                      ),
                  ],
                ),
              ),
            ),
          ] else if (_checked && _message == null)
            const ListTile(
              leading: Icon(Icons.check_circle_outline),
              title: Text('You have the latest version'),
              key: Key('update-latest'),
            ),
          for (final b in _blockers)
            ListTile(
              leading: Icon(Icons.warning_amber, color: t.colorScheme.error),
              title: Text(b),
            ),
          if (_message != null)
            ListTile(
              leading: Icon(Icons.error_outline, color: t.colorScheme.error),
              title: Text(_message!, key: const Key('update-error')),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('update-check'),
            onPressed: _busy ? null : _check,
            icon: const Icon(Icons.refresh),
            label: const Text('Check for updates'),
          ),
        ],
      ),
    );
  }
}
