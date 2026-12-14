import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'runtime.dart';

/// The customer list for the restaurant's own CRM.
class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});
  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  String _q = '';
  Future<List<Customer>>? _future;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _future = ref.read(hubProvider).customers.search(_q, limit: 200);
  }

  Future<void> _edit([Customer? c]) async {
    final name = TextEditingController(text: c?.name);
    final phone = TextEditingController(text: c?.phone);
    final email = TextEditingController(text: c?.email);
    final place = TextEditingController(text: c?.place);
    final notes = TextEditingController(text: c?.notes);
    String? error;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(c == null ? 'New customer' : 'Edit customer'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  key: const Key('cust-name'),
                  controller: name,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('cust-phone'),
                  controller: phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Phone'),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('cust-place'),
                  controller: place,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Place',
                    hintText: 'Area or town',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: email,
                  decoration: const InputDecoration(labelText: 'Email'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notes,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Notes',
                    hintText: 'Likes, allergies, birthday',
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
              onPressed: () async {
                if (name.text.trim().isEmpty) {
                  set(() => error = 'Enter a name');
                  return;
                }
                try {
                  final repo = ref.read(hubProvider).customers;
                  if (c == null) {
                    await repo.add(
                      name: name.text,
                      phone: phone.text,
                      place: place.text,
                      email: email.text.isEmpty ? null : email.text,
                      notes: notes.text.isEmpty ? null : notes.text,
                    );
                  } else {
                    await repo.update(
                      c.id,
                      name: name.text,
                      phone: phone.text,
                      place: place.text,
                      email: email.text,
                      notes: notes.text,
                    );
                  }
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } on StateError catch (e) {
                  set(() => error = e.message);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (saved == true && mounted) setState(_load);
  }

  Future<void> _details(Customer c) async {
    final stats = await ref.read(hubProvider).customers.stats(c.id);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(c.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (c.phone != null) Text('Phone: ${c.phone}'),
            if (c.place != null) Text('Place: ${c.place}'),
            if (c.email != null && c.email!.isNotEmpty)
              Text('Email: ${c.email}'),
            if (c.notes != null && c.notes!.isNotEmpty)
              Text('Notes: ${c.notes}'),
            const Divider(),
            Text('Visits: ${stats.visits}'),
            Text('Total spent: ${rupees(stats.totalPaise)}'),
            if (stats.visits > 0)
              Text('Average bill: ${rupees(stats.totalPaise ~/ stats.visits)}'),
            if (stats.lastVisit != null)
              Text(
                'Last visit: ${stats.lastVisit!.toLocal().toString().substring(0, 10)}',
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _edit(c);
            },
            child: const Text('Edit'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Customers'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              key: const Key('add-customer'),
              onPressed: () => _edit(),
              icon: const Icon(Icons.person_add_alt),
              label: const Text('Add customer'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: const InputDecoration(
                hintText: 'Search by name or phone',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() {
                _q = v;
                _load();
              }),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Customer>>(
              future: _future,
              builder: (ctx, snap) {
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final list = snap.data!;
                if (list.isEmpty) {
                  return const Empty(
                    'No customers yet',
                    icon: Icons.people_outline,
                  );
                }
                return ListView.separated(
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, i) => ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.person)),
                    title: Text(list[i].name),
                    subtitle: Text(
                      [list[i].phone ?? 'No phone', ?list[i].place].join(' · '),
                    ),
                    onTap: () => _details(list[i]),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
