import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:dishboard_hub_protocol/discovery.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'connection.dart';

/// First screen on a new phone: scan the counter's QR code, or type the
/// address and code by hand.
class PairScreen extends ConsumerStatefulWidget {
  const PairScreen({super.key, this.notice});
  final String? notice;

  @override
  ConsumerState<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends ConsumerState<PairScreen> {
  final _host = TextEditingController();
  final _port = TextEditingController(text: '8787');
  final _code = TextEditingController();
  final _name = TextEditingController(text: 'Waiter phone');
  bool _scanning = false;
  bool _busy = false;
  bool _manualOpen = false;
  String? _error;
  List<DiscoveredHub> _found = [];

  @override
  void initState() {
    super.initState();
    _search();
  }

  Future<void> _search() async {
    try {
      final hubs = await discoverHubs();
      if (mounted) setState(() => _found = hubs);
    } on Object {
      // Discovery is a convenience; scanning or typing still works.
    }
  }

  Future<void> _pair(String host, int port, String code) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await ref
        .read(waiterProvider.notifier)
        .pair(
          host,
          port,
          code,
          _name.text.trim().isEmpty ? 'Waiter phone' : _name.text.trim(),
        );
    if (mounted && err != null) {
      setState(() {
        _busy = false;
        _scanning = false;
        _error = err;
      });
    }
  }

  void _onScan(BarcodeCapture capture) {
    if (_busy) return;
    for (final b in capture.barcodes) {
      final text = b.rawValue;
      if (text == null) continue;
      try {
        final p = PairingPayload.parse(text);
        _pair(p.host, p.port, p.code);
        return;
      } on FormatException catch (e) {
        setState(() => _error = e.message);
      }
    }
  }

  Future<void> _demo() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await ref.read(waiterProvider.notifier).startDemo();
    if (mounted && err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
    }
  }

  void _manual() {
    final host = _host.text.trim();
    final port = int.tryParse(_port.text.trim());
    final code = _code.text.trim();
    if (host.isEmpty || port == null || code.isEmpty) {
      setState(() => _error = 'Enter the counter address and the code');
      return;
    }
    _pair(host, port, code);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    if (_scanning) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Scan the counter QR code'),
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => setState(() => _scanning = false),
          ),
        ),
        body: Stack(
          children: [
            MobileScanner(onDetect: _onScan),
            if (_busy) const Center(child: CircularProgressIndicator()),
          ],
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: ListView(
              padding: const EdgeInsets.all(24),
              shrinkWrap: true,
              children: [
                Icon(Icons.restaurant, size: 48, color: t.colorScheme.primary),
                const SizedBox(height: 12),
                Text(
                  'Connect to the counter',
                  style: t.textTheme.headlineSmall,
                ),
                const SizedBox(height: 4),
                const Text(
                  'On the counter computer open Back Office > Staff, pick your '
                  'name and tap Connect phone. Then scan the code shown.',
                ),
                if (widget.notice != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      widget.notice!,
                      style: TextStyle(color: t.colorScheme.error),
                    ),
                  ),
                const SizedBox(height: 20),
                TextField(
                  key: const Key('device-name'),
                  controller: _name,
                  decoration: const InputDecoration(
                    labelText: 'Name this phone',
                    helperText: 'Shown at the counter, e.g. Anu phone',
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  key: const Key('scan-qr'),
                  onPressed: _busy
                      ? null
                      : () => setState(() => _scanning = true),
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Scan QR code'),
                ),
                if (_found.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text(
                    'Counters found on this WiFi',
                    style: t.textTheme.titleSmall,
                  ),
                  for (final h in _found)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.computer),
                      title: Text(h.name),
                      subtitle: Text('${h.host}:${h.port}'),
                      onTap: () {
                        _host.text = h.host;
                        _port.text = '${h.port}';
                      },
                    ),
                ],
                const SizedBox(height: 20),
                ExpansionTile(
                  title: const Text('Enter the code by hand'),
                  initiallyExpanded: _manualOpen,
                  onExpansionChanged: (v) => _manualOpen = v,
                  tilePadding: EdgeInsets.zero,
                  children: [
                    TextField(
                      key: const Key('host'),
                      controller: _host,
                      decoration: const InputDecoration(
                        labelText: 'Counter address',
                        hintText: '192.168.1.20',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('port'),
                      controller: _port,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Port'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('code'),
                      controller: _code,
                      decoration: const InputDecoration(
                        labelText: 'Pairing code',
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      key: const Key('pair'),
                      onPressed: _busy ? null : _manual,
                      child: _busy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Connect'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  key: const Key('try-demo'),
                  onPressed: _busy ? null : _demo,
                  icon: const Icon(Icons.play_circle_outline),
                  label: const Text('Try the demo (no counter needed)'),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      _error!,
                      style: TextStyle(color: t.colorScheme.error),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
