import 'package:material_ui/material_ui.dart';

/// A big on-screen PIN pad. [onSubmit] returns an error message, or null when
/// the PIN was accepted.
class PinLoginScreen extends StatefulWidget {
  const PinLoginScreen({
    super.key,
    required this.title,
    required this.onSubmit,
    this.subtitle,
    this.maxLength = 6,
    this.footer,
  });

  final String title;
  final String? subtitle;
  final int maxLength;

  /// Optional extra at the bottom, such as a link to switch business.
  final Widget? footer;
  final Future<String?> Function(String pin) onSubmit;

  @override
  State<PinLoginScreen> createState() => _PinLoginScreenState();
}

class _PinLoginScreenState extends State<PinLoginScreen> {
  String _pin = '';
  String? _error;
  bool _busy = false;

  void _press(String d) {
    if (_busy || _pin.length >= widget.maxLength) return;
    setState(() {
      _pin += d;
      _error = null;
    });
  }

  void _back() {
    if (_busy || _pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _submit() async {
    if (_pin.length < 4 || _busy) return;
    setState(() => _busy = true);
    final err = await widget.onSubmit(_pin);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (err != null) {
        _error = err;
        _pin = '';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.title, style: t.textTheme.headlineMedium),
                if (widget.subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(widget.subtitle!, style: t.textTheme.bodyMedium),
                ],
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < widget.maxLength; i++)
                      Container(
                        key: Key('pin-dot-$i'),
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < _pin.length
                              ? t.colorScheme.primary
                              : t.colorScheme.surfaceContainerHighest,
                        ),
                      ),
                  ],
                ),
                SizedBox(
                  height: 32,
                  child: Center(
                    child: Text(
                      _error ?? '',
                      style: TextStyle(color: t.colorScheme.error),
                    ),
                  ),
                ),
                for (final row in const [
                  ['1', '2', '3'],
                  ['4', '5', '6'],
                  ['7', '8', '9'],
                ])
                  _row([for (final d in row) _key(d, () => _press(d))]),
                _row([
                  _key('⌫', _back, label: 'Backspace'),
                  _key('0', () => _press('0')),
                  _key('OK', _submit, primary: true, label: 'Sign in'),
                ]),
                if (widget.footer != null) ...[
                  const SizedBox(height: 16),
                  widget.footer!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(List<Widget> keys) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(children: keys),
  );

  Widget _key(
    String text,
    VoidCallback onTap, {
    bool primary = false,
    String? label,
  }) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: SizedBox(
          height: 64,
          child: Semantics(
            label: label ?? text,
            button: true,
            child: primary
                ? FilledButton(
                    onPressed: _busy ? null : onTap,
                    child: _busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(text, style: const TextStyle(fontSize: 20)),
                  )
                : OutlinedButton(
                    onPressed: onTap,
                    child: Text(text, style: const TextStyle(fontSize: 22)),
                  ),
          ),
        ),
      ),
    );
  }
}
