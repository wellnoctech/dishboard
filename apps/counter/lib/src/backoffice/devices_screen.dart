import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../runtime.dart';

/// Pairs waiter phones with the counter using a QR code, and lists them.
class DevicesScreen extends ConsumerStatefulWidget {
  const DevicesScreen({super.key});
  @override
  ConsumerState<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends ConsumerState<DevicesScreen> {
  List<Device> _devices = [];
  PairingPayload? _payload;
  String? _address;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rt = ref.read(runtimeProvider).requireValue;
    final d = await rt.hub.access.listDevices();
    final a = await rt.lanAddress();
    if (mounted) {
      setState(() {
        _devices = d;
        _address = a;
      });
    }
  }

  void _newCode() {
    final rt = ref.read(runtimeProvider).requireValue;
    if (_address == null) return;
    setState(
      () => _payload = PairingPayload(
        host: _address!,
        port: rt.port,
        code: rt.hub.createPairingCode(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Waiter phones')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Pair a new phone', style: t.titleLarge),
                        const SizedBox(height: 8),
                        const Text(
                          '1. Connect the phone to the restaurant WiFi.\n'
                          '2. Open the DishBoard Waiter app.\n'
                          '3. Tap "Scan QR" and scan the code here.\n'
                          'The code works once and expires in 10 minutes.',
                        ),
                        const SizedBox(height: 16),
                        if (_address == null)
                          Text(
                            'This computer is not on a network. Connect to the WiFi router first.',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          )
                        else ...[
                          FilledButton.icon(
                            key: const Key('new-pairing-code'),
                            onPressed: _newCode,
                            icon: const Icon(Icons.qr_code_2),
                            label: Text(
                              _payload == null
                                  ? 'Show pairing code'
                                  : 'New code',
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Counter address: $_address:${ref.read(runtimeProvider).requireValue.port}',
                            style: t.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (_payload != null)
                    Column(
                      children: [
                        Container(
                          color: Colors.white,
                          padding: const EdgeInsets.all(12),
                          child: QrImageView(
                            key: const Key('pairing-qr'),
                            data: _payload.toString(),
                            size: 200,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SelectableText(
                          'Code ${_payload!.code}',
                          style: t.titleMedium,
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Paired phones', style: t.titleMedium),
          if (_devices.isEmpty)
            const Padding(padding: EdgeInsets.all(16), child: Text('None yet')),
          for (final d in _devices)
            ListTile(
              leading: Icon(
                Icons.phone_android,
                color: d.revokedAt != null
                    ? Theme.of(context).disabledColor
                    : null,
              ),
              title: Text(d.name),
              subtitle: Text(
                d.revokedAt != null
                    ? 'Removed'
                    : d.lastSeenAt == null
                    ? 'Never connected'
                    : 'Last seen ${clockTime(d.lastSeenAt!)}',
              ),
              trailing: d.revokedAt != null
                  ? null
                  : TextButton(
                      onPressed: () async {
                        final ok = await confirm(
                          context,
                          'Remove ${d.name}?',
                          'This phone will have to be paired again.',
                          yes: 'Remove',
                          danger: true,
                        );
                        if (!ok) return;
                        await ref.read(hubProvider).access.revokeDevice(d.id);
                        await _load();
                      },
                      child: const Text('Remove'),
                    ),
            ),
        ],
      ),
    );
  }
}
