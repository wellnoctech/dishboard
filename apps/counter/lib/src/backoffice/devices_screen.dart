import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../runtime.dart';

/// Every phone connected to the counter, with the person it belongs to.
/// Phones are connected from the Staff screen, one person at a time.
class DevicesScreen extends ConsumerStatefulWidget {
  const DevicesScreen({super.key});
  @override
  ConsumerState<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends ConsumerState<DevicesScreen> {
  List<Device> _devices = [];
  Map<String, String> _names = {};
  String? _address;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rt = ref.read(runtimeProvider).requireValue;
    final d = await rt.hub.access.listDevices();
    final staff = await rt.hub.access.listStaff(includeInactive: true);
    final a = await rt.lanAddress();
    if (mounted) {
      setState(() {
        _devices = d;
        _names = {for (final s in staff) s.id: s.name};
        _address = a;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final live = [
      for (final d in _devices)
        if (d.revokedAt == null) d,
    ];
    final removed = [
      for (final d in _devices)
        if (d.revokedAt != null) d,
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Waiter phones')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Connect a phone', style: t.titleLarge),
                  const SizedBox(height: 8),
                  const Text(
                    'Add the waiter in Back Office → Staff first (name and '
                    'PIN), then tap "Connect phone" next to their name and '
                    'scan the QR code with their phone. The phone then '
                    'belongs to that waiter.',
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _address == null
                        ? 'This computer is not on a network. Connect it to the WiFi router.'
                        : 'Counter address: $_address:${ref.read(runtimeProvider).requireValue.port}',
                    style: t.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Connected phones', style: t.titleMedium),
          if (live.isEmpty)
            const Padding(padding: EdgeInsets.all(16), child: Text('None yet')),
          for (final d in live)
            ListTile(
              leading: const Icon(Icons.phone_android),
              title: Text(d.name),
              subtitle: Text(
                [
                  if (d.staffId != null && _names[d.staffId] != null)
                    'For ${_names[d.staffId]}',
                  d.lastSeenAt == null
                      ? 'Never connected'
                      : 'Last seen ${clockTime(d.lastSeenAt!)}',
                ].join(' · '),
              ),
              trailing: TextButton(
                onPressed: () async {
                  final ok = await confirm(
                    context,
                    'Disconnect ${d.name}?',
                    'This phone will have to be connected again.',
                    yes: 'Disconnect',
                    danger: true,
                  );
                  if (!ok) return;
                  await ref.read(hubProvider).access.revokeDevice(d.id);
                  await _load();
                },
                child: const Text('Disconnect'),
              ),
            ),
          if (removed.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Disconnected', style: t.titleMedium),
            for (final d in removed)
              ListTile(
                leading: Icon(
                  Icons.phone_android,
                  color: Theme.of(context).disabledColor,
                ),
                title: Text(d.name),
                subtitle: const Text('Disconnected'),
              ),
          ],
        ],
      ),
    );
  }
}
