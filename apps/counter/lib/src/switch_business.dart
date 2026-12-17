import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'runtime.dart';

/// Moves this computer to a different business after the owner confirms.
/// The current database is archived, never deleted.
Future<void> switchBusiness(BuildContext context, WidgetRef ref) async {
  final rt = ref.read(runtimeProvider).requireValue;
  final ok = await confirm(
    context,
    'Switch to a different business?',
    'This restaurant will be taken off this computer and you will set up or '
        'sign in to another one. Its data is kept safely in the archive folder '
        'and, if cloud copy was on, in the cloud.',
    yes: 'Switch business',
    danger: true,
  );
  if (!ok) return;
  ref.read(sessionProvider.notifier).clear();
  await rt.archiveAndReset();
  ref.invalidate(runtimeProvider);
  if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
}

/// Asks for the owner's PIN first, for use from the sign-in screen where
/// nobody is signed in yet.
Future<void> switchBusinessWithOwnerPin(
  BuildContext context,
  WidgetRef ref,
) async {
  final rt = ref.read(runtimeProvider).requireValue;
  final pin = await askText(
    context,
    title: 'Owner PIN',
    hint: 'Enter the owner PIN to switch business',
    obscure: true,
    required: true,
  );
  if (pin == null || !context.mounted) return;
  try {
    // A PIN may be shared; it is enough that one person with it is an owner.
    bool isOwner;
    try {
      final api = await rt.hub.loginWithPin(pin);
      isOwner = api.session.staff.role == Role.owner.name;
      rt.hub.logout(api.session.token);
    } on HubChoiceException catch (e) {
      isOwner = e.choices.any((c) => c.role == Role.owner.name);
    }
    if (!isOwner) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Only the owner can switch business')),
        );
      }
      return;
    }
  } on Object {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Wrong PIN')));
    }
    return;
  }
  if (context.mounted) await switchBusiness(context, ref);
}
