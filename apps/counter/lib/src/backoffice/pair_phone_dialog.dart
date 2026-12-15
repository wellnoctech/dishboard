import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../runtime.dart';

/// Shows the QR code that connects one person's phone to the counter. The
/// phone then belongs to them: it greets them by name and only their PIN
/// signs in on it.
Future<void> showPairPhoneDialog(
  BuildContext context,
  WidgetRef ref,
  StaffData staff,
) async {
  final rt = ref.read(runtimeProvider).requireValue;
  final address = await rt.lanAddress();
  if (!context.mounted) return;
  if (address == null) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Not on a network'),
        content: const Text(
          'This computer is not connected to WiFi or a router. Connect it to '
          'the restaurant WiFi, then try again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return;
  }
  final payload = PairingPayload(
    host: address,
    port: rt.port,
    code: rt.hub.createPairingCode(staffId: staff.id),
  );
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text("Connect ${staff.name}'s phone"),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              '1. Connect the phone to the restaurant WiFi.\n'
              '2. Open DishBoard Waiter and tap "Scan QR".\n'
              '3. Scan this code. Then sign in with their PIN.',
            ),
            const SizedBox(height: 16),
            Container(
              color: Colors.white,
              padding: const EdgeInsets.all(12),
              child: QrImageView(
                key: const Key('pairing-qr'),
                data: payload.toString(),
                size: 220,
              ),
            ),
            const SizedBox(height: 8),
            SelectableText(
              'Code ${payload.code}',
              style: Theme.of(ctx).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Works once, for 10 minutes. If ${staff.name} already has a '
              'phone, it is disconnected when the new one connects.',
              style: Theme.of(ctx).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Clipboard.setData(ClipboardData(text: payload.code)),
          child: const Text('Copy code'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}
