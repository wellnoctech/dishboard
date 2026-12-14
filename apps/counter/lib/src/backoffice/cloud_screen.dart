import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../runtime.dart';

/// The cloud copy (Supabase) and local backups.
class CloudScreen extends ConsumerStatefulWidget {
  const CloudScreen({super.key});
  @override
  ConsumerState<CloudScreen> createState() => _CloudScreenState();
}

class _CloudScreenState extends ConsumerState<CloudScreen> {
  final _ctl = {
    for (final k in CounterRuntime.cloudKeys) k: TextEditingController(),
  };
  String _status = '';
  List<FileSystemEntity> _backups = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rt = ref.read(runtimeProvider).requireValue;
    for (final k in CounterRuntime.cloudKeys) {
      _ctl[k]!.text = await rt.hub.settings.getRaw(k) ?? '';
    }
    final dir = Directory('${rt.dataDir.path}/backups');
    final b = dir.existsSync()
        ? (dir.listSync()..sort((a, b) => b.path.compareTo(a.path)))
        : <FileSystemEntity>[];
    await _refreshStatus();
    if (mounted) setState(() => _backups = b);
  }

  Future<void> _refreshStatus() async {
    final rt = ref.read(runtimeProvider).requireValue;
    final s = rt.sync == null ? null : await rt.sync!.status();
    if (!mounted) return;
    setState(() {
      _status = rt.cloudError != null
          ? 'Could not connect: ${rt.cloudError}'
          : s == null
          ? 'Cloud copy is off. Enter the cloud account email and password to switch it on.'
          : s.healthy
          ? 'Working. ${s.pending} change(s) waiting to upload.'
          : 'Waiting for internet. ${s.pending} change(s) queued. ${s.lastError ?? ''}';
    });
  }

  Future<void> _save() async {
    final rt = ref.read(runtimeProvider).requireValue;
    for (final k in CounterRuntime.cloudKeys) {
      await rt.hub.settings.setRaw(k, _ctl[k]!.text.trim());
    }
    await rt.configureSync();
    await _refreshStatus();
  }

  @override
  Widget build(BuildContext context) {
    final rt = ref.watch(runtimeProvider).requireValue;
    final t = Theme.of(context).textTheme;
    Widget field(
      String key,
      String label, {
      bool secret = false,
      String? help,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        key: Key(key),
        controller: _ctl[key],
        obscureText: secret,
        decoration: InputDecoration(labelText: label, helperText: help),
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Cloud and backups')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('Cloud copy', style: t.titleMedium),
              const SizedBox(height: 4),
              Text(_status),
              const SizedBox(height: 12),
              field(
                'cloud.url',
                'Project URL',
                help: 'https://xxxx.supabase.co',
              ),
              field('cloud.anonKey', 'Public (anon) key'),
              field('cloud.email', 'Cloud account email'),
              field('cloud.password', 'Cloud account password', secret: true),
              field('cloud.restaurantId', 'Restaurant ID'),
              Row(
                children: [
                  FilledButton(
                    key: const Key('cloud-save'),
                    onPressed: _save,
                    child: const Text('Save and start'),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton(
                    onPressed: rt.sync == null
                        ? null
                        : () async {
                            await rt.sync!.runOnce(ignoreBackoff: true);
                            await _refreshStatus();
                          },
                    child: const Text('Upload now'),
                  ),
                ],
              ),
              const SizedBox(height: 32),
              Text('Backups on this computer', style: t.titleMedium),
              const SizedBox(height: 4),
              Text(
                'A copy is made every 6 hours and the last 14 days are kept.\nFolder: ${rt.dataDir.path}/backups',
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  await rt.backupNow();
                  await _load();
                },
                icon: const Icon(Icons.backup),
                label: const Text('Back up now'),
              ),
              const SizedBox(height: 8),
              for (final f in _backups.take(14))
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.insert_drive_file_outlined),
                  title: Text(f.path.split(Platform.pathSeparator).last),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
