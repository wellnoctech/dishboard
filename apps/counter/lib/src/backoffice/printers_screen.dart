import 'dart:async';

import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_printing/dishboard_printing.dart';
import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../runtime.dart';

/// Printers on the network and the state of the print queue.
class PrintersScreen extends ConsumerStatefulWidget {
  const PrintersScreen({super.key});
  @override
  ConsumerState<PrintersScreen> createState() => _PrintersScreenState();
}

class _PrintersScreenState extends ConsumerState<PrintersScreen> {
  List<Printer> _printers = [];
  List<PrintJob> _failed = [];
  int _pending = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final hub = ref.read(hubProvider);
    final p = await hub.catalog.printers();
    final f = await hub.printWorker.failedJobs();
    final n = await hub.printWorker.pendingCount();
    if (mounted) {
      setState(() {
        _printers = p;
        _failed = f;
        _pending = n;
      });
    }
  }

  Future<void> _edit([Printer? p]) async {
    final name = TextEditingController(text: p?.name);
    final isSystem = p != null && isSystemAddress(p.host);
    final host = TextEditingController(text: isSystem ? '' : p?.host);
    final queue = TextEditingController(
      text: isSystem ? systemQueueName(p.host) : '',
    );
    var usb = isSystem;
    var installed = <String>[];
    var loadedInstalled = false;
    final port = TextEditingController(text: '${p?.port ?? 9100}');
    String purpose = p?.purpose ?? 'kitchen';
    int width = p?.paperWidthMm ?? 80;
    if (usb) {
      loadedInstalled = true;
      installed = await listSystemPrinters();
      if (!mounted) return;
    }
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(p == null ? 'Add printer' : 'Edit printer'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  key: const Key('printer-name'),
                  controller: name,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    hintText: 'Kitchen printer',
                  ),
                ),
                const SizedBox(height: 12),
                SegmentedButton<bool>(
                  key: const Key('printer-connection'),
                  segments: const [
                    ButtonSegment(
                      value: false,
                      icon: Icon(Icons.wifi),
                      label: Text('Network (LAN)'),
                    ),
                    ButtonSegment(
                      value: true,
                      icon: Icon(Icons.usb),
                      label: Text('USB / installed'),
                    ),
                  ],
                  selected: {usb},
                  onSelectionChanged: (s) {
                    set(() => usb = s.first);
                    if (usb && !loadedInstalled) {
                      loadedInstalled = true;
                      listSystemPrinters().then((l) {
                        if (ctx.mounted) set(() => installed = l);
                      });
                    }
                  },
                ),
                const SizedBox(height: 12),
                if (!usb) ...[
                  TextField(
                    key: const Key('printer-host'),
                    controller: host,
                    decoration: const InputDecoration(
                      labelText: 'IP address',
                      hintText: '192.168.1.51',
                      helperText:
                          'Print the printer self-test slip to see its IP',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: port,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Port'),
                  ),
                ] else ...[
                  if (installed.isNotEmpty)
                    DropdownButtonFormField<String>(
                      key: const Key('printer-installed'),
                      initialValue: installed.contains(queue.text)
                          ? queue.text
                          : null,
                      decoration: const InputDecoration(
                        labelText: 'Printers on this computer',
                      ),
                      items: [
                        for (final n in installed)
                          DropdownMenuItem(value: n, child: Text(n)),
                      ],
                      onChanged: (v) => set(() => queue.text = v ?? ''),
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('printer-queue'),
                    controller: queue,
                    decoration: const InputDecoration(
                      labelText: 'Printer name',
                      helperText:
                          'Install the printer in Windows first (a Generic / '
                          'Text Only driver is fine), then pick or type its name '
                          'exactly as Windows shows it',
                      helperMaxLines: 3,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'kitchen',
                      label: Text('Kitchen (KOT)'),
                    ),
                    ButtonSegment(value: 'bill', label: Text('Bill')),
                  ],
                  selected: {purpose},
                  onSelectionChanged: (s) => set(() => purpose = s.first),
                ),
                const SizedBox(height: 12),
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 80, label: Text('80 mm paper')),
                    ButtonSegment(value: 58, label: Text('58 mm paper')),
                  ],
                  selected: {width},
                  onSelectionChanged: (s) => set(() => width = s.first),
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
              key: const Key('printer-save'),
              onPressed: () {
                final address = usb ? queue.text.trim() : host.text.trim();
                if (name.text.trim().isEmpty || address.isEmpty) {
                  set(
                    () => error = usb
                        ? 'Enter a name and choose the printer'
                        : 'Enter a name and the IP address',
                  );
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final repo = ref.read(hubProvider).catalog;
    final address = usb ? systemAddress(queue.text.trim()) : host.text.trim();
    if (p == null) {
      await repo.addPrinter(
        name: name.text,
        host: address,
        purpose: purpose,
        port: int.tryParse(port.text) ?? 9100,
        paperWidthMm: width,
      );
    } else {
      await repo.updatePrinter(
        p.id,
        name: name.text,
        host: address,
        port: int.tryParse(port.text) ?? 9100,
        paperWidthMm: width,
      );
    }
    await _load();
  }

  Future<void> _test(Printer p) async {
    final worker = ref.read(hubProvider).printWorker;
    await worker.queueTest(p.id);
    await worker.runOnce();
    await _load();
    if (!mounted) return;
    final failed = _failed.any((j) => j.printerId == p.id);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          failed || _pending > 0
              ? 'Could not reach ${p.name}. Check the cable, power and IP address.'
              : 'Test slip sent to ${p.name}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final names = {for (final p in _printers) p.id: p.name};
    return Scaffold(
      appBar: AppBar(
        title: const Text('Printers'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              key: const Key('add-printer'),
              onPressed: () => _edit(),
              icon: const Icon(Icons.add),
              label: const Text('Add printer'),
            ),
          ),
        ],
      ),
      body: ListView(
        children: [
          if (_printers.isEmpty)
            const Padding(
              padding: EdgeInsets.all(48),
              child: Empty(
                'No printers yet. Add the kitchen and bill printers.',
                icon: Icons.print_disabled,
              ),
            ),
          for (final p in _printers)
            ListTile(
              leading: Icon(
                p.purpose == 'kitchen' ? Icons.soup_kitchen : Icons.receipt,
              ),
              title: Text(p.name),
              subtitle: Text(
                '${p.purpose == 'kitchen' ? 'Kitchen' : 'Bill'} · ${isSystemAddress(p.host) ? 'USB / installed: ${systemQueueName(p.host)}' : '${p.host}:${p.port}'} · ${p.paperWidthMm} mm',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: () => _test(p),
                    child: const Text('Test print'),
                  ),
                  TextButton(
                    onPressed: () => _edit(p),
                    child: const Text('Edit'),
                  ),
                  Switch(
                    value: p.active,
                    onChanged: (v) async {
                      await ref
                          .read(hubProvider)
                          .catalog
                          .updatePrinter(p.id, active: v);
                      await _load();
                    },
                  ),
                ],
              ),
            ),
          const Divider(),
          ListTile(
            title: const Text('Print queue'),
            subtitle: Text(
              _pending == 0 && _failed.isEmpty
                  ? 'Everything has printed'
                  : '$_pending waiting · ${_failed.length} failed',
            ),
          ),
          for (final j in _failed)
            ListTile(
              leading: Icon(
                Icons.error_outline,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text(
                '${j.kind.toUpperCase()} for ${names[j.printerId] ?? 'removed printer'}',
              ),
              subtitle: Text(j.lastError ?? 'Failed'),
              trailing: FilledButton(
                onPressed: () async {
                  await ref.read(hubProvider).printWorker.retry(j.id);
                  await _load();
                },
                child: const Text('Try again'),
              ),
            ),
        ],
      ),
    );
  }
}
