import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../runtime.dart';
import 'pair_phone_dialog.dart';

/// Waiters, cashiers, managers and their PINs.
class StaffScreen extends ConsumerStatefulWidget {
  const StaffScreen({super.key});
  @override
  ConsumerState<StaffScreen> createState() => _StaffScreenState();
}

class _StaffScreenState extends ConsumerState<StaffScreen> {
  List<StaffData> _staff = [];
  Map<String, Device> _phones = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await ref
        .read(hubProvider)
        .access
        .listStaff(includeInactive: true);
    final devices = await ref.read(hubProvider).access.listDevices();
    if (mounted) {
      setState(() {
        _staff = s;
        _phones = {
          for (final d in devices)
            if (d.staffId != null && d.revokedAt == null) d.staffId!: d,
        };
      });
    }
  }

  Future<void> _edit([StaffData? s]) async {
    final name = TextEditingController(text: s?.name);
    final pin = TextEditingController();
    var role = s == null ? Role.waiter : Role.fromName(s.role);
    String? error;
    final me = ref.read(sessionProvider)!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(s == null ? 'Add staff' : 'Edit ${s.name}'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  key: const Key('staff-name'),
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<Role>(
                  initialValue: role,
                  decoration: const InputDecoration(labelText: 'Role'),
                  items: [
                    for (final r in Role.values)
                      if (r != Role.owner || me.role == Role.owner)
                        DropdownMenuItem(value: r, child: Text(_roleLabel(r))),
                  ],
                  onChanged: (v) => set(() => role = v!),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('staff-pin'),
                  controller: pin,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: s == null
                        ? 'PIN (4 to 6 digits)'
                        : 'New PIN (leave empty to keep)',
                  ),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      error!,
                      style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('staff-save'),
              onPressed: () async {
                final repo = ref.read(hubProvider).access;
                try {
                  if (name.text.trim().isEmpty) {
                    throw StateError('Enter a name');
                  }
                  if (s == null) {
                    await repo.addStaff(
                      name: name.text,
                      role: role,
                      pin: pin.text,
                      actor: me.staffId,
                    );
                  } else {
                    await repo.updateStaff(
                      s.id,
                      name: name.text,
                      role: role,
                      actor: me.staffId,
                    );
                    if (pin.text.isNotEmpty) {
                      await repo.changePin(s.id, pin.text, actor: me.staffId);
                    }
                  }
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } on StateError catch (e) {
                  set(() => error = e.message);
                } on ArgumentError catch (e) {
                  set(() => error = '${e.message}');
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) await _load();
  }

  Future<void> _delete(StaffData s, String meId) async {
    final ok = await confirm(
      context,
      'Delete ${s.name}?',
      'They will be signed out and their phone disconnected. Their past '
          'orders stay in your records. To keep them but stop them signing '
          'in, switch them off instead.',
      yes: 'Delete',
      danger: true,
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(hubProvider).access.deleteStaff(s.id, actor: meId);
    } on StateError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    await _load();
  }

  static String _roleLabel(Role r) => switch (r) {
    Role.owner => 'Owner',
    Role.manager => 'Manager',
    Role.cashier => 'Cashier',
    Role.waiter => 'Waiter',
    Role.kitchen => 'Kitchen',
  };

  @override
  Widget build(BuildContext context) {
    final meId = ref.watch(sessionProvider)!.staffId;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Staff'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              key: const Key('add-staff'),
              onPressed: () => _edit(),
              icon: const Icon(Icons.person_add_alt),
              label: const Text('Add staff'),
            ),
          ),
        ],
      ),
      body: ListView.separated(
        itemCount: _staff.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (_, i) {
          final s = _staff[i];
          return ListTile(
            leading: CircleAvatar(child: Text(s.name.characters.first)),
            title: Text(s.name + (s.id == meId ? ' (you)' : '')),
            subtitle: Text(
              _roleLabel(Role.fromName(s.role)) +
                  (s.active ? '' : ' · switched off') +
                  (_phones[s.id] == null ? '' : ' · phone connected'),
            ),
            onTap: () => _edit(s),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (s.active)
                  TextButton.icon(
                    key: Key('phone-${s.name}'),
                    onPressed: () async {
                      await showPairPhoneDialog(context, ref, s);
                      await _load();
                    },
                    icon: const Icon(Icons.qr_code_2),
                    label: Text(
                      _phones[s.id] == null ? 'Connect phone' : 'Reconnect',
                    ),
                  ),
                if (_phones[s.id] != null)
                  IconButton(
                    tooltip: 'Disconnect phone',
                    icon: const Icon(Icons.phonelink_erase),
                    onPressed: () async {
                      final ok = await confirm(
                        context,
                        "Disconnect ${s.name}'s phone?",
                        'The phone will have to be connected again with a new QR code.',
                        yes: 'Disconnect',
                        danger: true,
                      );
                      if (!ok) return;
                      await ref
                          .read(hubProvider)
                          .access
                          .revokeDevice(_phones[s.id]!.id, actor: meId);
                      await _load();
                    },
                  ),
                if (s.id != meId)
                  IconButton(
                    key: Key('delete-${s.name}'),
                    tooltip: 'Delete ${s.name}',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _delete(s, meId),
                  ),
                if (s.id != meId)
                  Switch(
                    value: s.active,
                    onChanged: (v) async {
                      final access = ref.read(hubProvider).access;
                      await access.updateStaff(s.id, active: v, actor: meId);
                      // Switching someone off also disconnects their phone.
                      if (!v && _phones[s.id] != null) {
                        await access.revokeDevice(
                          _phones[s.id]!.id,
                          actor: meId,
                        );
                      }
                      await _load();
                    },
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
