import 'dart:io';

import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../runtime.dart';
import '../switch_business.dart';

/// The cloud account, local backups, and switching business.
class CloudScreen extends ConsumerStatefulWidget {
  const CloudScreen({super.key});
  @override
  ConsumerState<CloudScreen> createState() => _CloudScreenState();
}

class _CloudScreenState extends ConsumerState<CloudScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _create = false;
  bool _busy = false;
  String? _error;
  String? _connectedEmail;
  String _status = '';
  List<FileSystemEntity> _backups = [];

  CounterRuntime get _rt => ref.read(runtimeProvider).requireValue;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final email = await _rt.hub.settings.getRaw('cloud.email') ?? '';
    final dir = Directory('${_rt.dataDir.path}/backups');
    final b = dir.existsSync()
        ? (dir.listSync()..sort((a, b) => b.path.compareTo(a.path)))
        : <FileSystemEntity>[];
    await _refreshStatus();
    if (mounted) {
      setState(() {
        _connectedEmail = email.isEmpty ? null : email;
        _backups = b;
      });
    }
  }

  Future<void> _refreshStatus() async {
    final s = _rt.sync == null ? null : await _rt.sync!.status();
    if (!mounted) return;
    setState(() {
      _status = _rt.cloudError != null
          ? 'Could not connect: ${_rt.cloudError}'
          : s == null
          ? 'Cloud copy is off.'
          : s.healthy
          ? 'Working. ${s.pending} change(s) waiting to upload.'
          : 'Waiting for internet. ${s.pending} change(s) queued.';
    });
  }

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final email = _email.text.trim();
    var problem = await CounterRuntime.verifyCloudAccount(
      email,
      _password.text,
      create: _create,
    );
    problem ??= await _rt.saveCloudLogin(email, _password.text);
    if (!mounted) return;
    _password.clear();
    setState(() {
      _busy = false;
      _error = problem;
    });
    await _load();
  }

  Future<void> _signOut() async {
    final ok = await confirm(
      context,
      'Stop cloud copy?',
      'Changes will no longer be uploaded from this computer. Your data here '
          'and what is already in the cloud stay as they are.',
      yes: 'Stop cloud copy',
    );
    if (!ok) return;
    await _rt.signOutOfCloud();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final rt = ref.watch(runtimeProvider).requireValue;
    final t = Theme.of(context).textTheme;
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
              if (_connectedEmail != null) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.account_circle_outlined),
                  title: Text(_connectedEmail!),
                  subtitle: const Text('Cloud account'),
                ),
                Row(
                  children: [
                    OutlinedButton(
                      onPressed: rt.sync == null
                          ? null
                          : () async {
                              await rt.sync!.runOnce(ignoreBackoff: true);
                              await _refreshStatus();
                            },
                      child: const Text('Upload now'),
                    ),
                    const SizedBox(width: 12),
                    TextButton(
                      key: const Key('cloud-stop'),
                      onPressed: _signOut,
                      child: const Text('Stop cloud copy'),
                    ),
                  ],
                ),
              ] else ...[
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                      value: false,
                      label: Text('I have an account'),
                    ),
                    ButtonSegment(value: true, label: Text('New account')),
                  ],
                  selected: {_create},
                  onSelectionChanged: (s) => setState(() => _create = s.first),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('cloud-email'),
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email'),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('cloud-password'),
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Password'),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                FilledButton(
                  key: const Key('cloud-save'),
                  onPressed: _busy ? null : _connect,
                  child: Text(
                    _create ? 'Create account and start' : 'Sign in and start',
                  ),
                ),
              ],
              const SizedBox(height: 32),
              Text('Backups on this computer', style: t.titleMedium),
              const SizedBox(height: 4),
              Text(
                'A copy is made every 6 hours and the last 14 days are kept.\n'
                'Folder: ${rt.dataDir.path}/backups',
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
              const Divider(height: 48),
              Text('Another business', style: t.titleMedium),
              const SizedBox(height: 4),
              const Text(
                'Use this computer for a different restaurant or a different '
                'account. This restaurant is moved to the archive folder, not deleted.',
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('switch-business-button'),
                onPressed: () => switchBusiness(context, ref),
                icon: const Icon(Icons.swap_horiz),
                label: const Text('Switch business'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
