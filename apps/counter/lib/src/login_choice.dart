import 'package:dishboard_hub/dishboard_hub.dart';
import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:material_ui/material_ui.dart';

/// Signs in with a PIN. Staff may share a PIN, so when it matches more than
/// one person this asks who they are. Returns null if they walk away from
/// the question. Wrong PINs still throw [HubException].
Future<LocalHubApi?> loginWithPinChoosing(
  BuildContext context,
  Hub hub,
  String pin,
) async {
  try {
    return await hub.loginWithPin(pin);
  } on HubChoiceException catch (e) {
    final id = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Who are you?'),
        children: [
          for (final c in e.choices)
            SimpleDialogOption(
              key: Key('choose-${c.name}'),
              onPressed: () => Navigator.pop(ctx, c.id),
              child: Text(c.name),
            ),
        ],
      ),
    );
    if (id == null) return null;
    return hub.loginWithPin(pin, staffId: id);
  }
}
