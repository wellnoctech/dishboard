import 'dart:convert';

enum TextAlign { left, center, right }

/// Builds the raw bytes a thermal receipt printer understands (ESC/POS).
class EscPos {
  EscPos({this.charsPerLine = 48}) {
    _bytes.addAll([0x1b, 0x40]); // initialise
  }

  /// Characters that fit on one line in the normal font (48 for 80 mm
  /// paper, 32 for 58 mm).
  final int charsPerLine;
  final List<int> _bytes = [];

  List<int> get bytes => List.unmodifiable(_bytes);

  EscPos align(TextAlign a) {
    _bytes.addAll([0x1b, 0x61, a.index]);
    return this;
  }

  EscPos bold(bool on) {
    _bytes.addAll([0x1b, 0x45, on ? 1 : 0]);
    return this;
  }

  /// Character size multipliers, 1 to 8 each.
  EscPos size({int width = 1, int height = 1}) {
    final n = ((width.clamp(1, 8) - 1) << 4) | (height.clamp(1, 8) - 1);
    _bytes.addAll([0x1d, 0x21, n]);
    return this;
  }

  EscPos text(String s) {
    _bytes.addAll(latin(s));
    return this;
  }

  EscPos line([String s = '']) {
    text(s);
    _bytes.add(0x0a);
    return this;
  }

  EscPos feed(int lines) {
    _bytes.addAll([0x1b, 0x64, lines.clamp(0, 255)]);
    return this;
  }

  /// A row of dashes the width of the paper.
  EscPos rule([String ch = '-']) => line(ch * charsPerLine);

  /// Left text and right text on one line, the left one trimmed if needed.
  EscPos row(String left, String right) {
    final room = charsPerLine - right.length - 1;
    final l = left.length > room
        ? left.substring(0, room < 0 ? 0 : room)
        : left;
    final gap = charsPerLine - l.length - right.length;
    return line('$l${' ' * (gap < 1 ? 1 : gap)}$right');
  }

  EscPos centered(String s) {
    align(TextAlign.center);
    line(s);
    return align(TextAlign.left);
  }

  /// A QR code, for UPI payment on the bill.
  EscPos qr(String data, {int moduleSize = 6}) {
    final d = latin(data);
    final len = d.length + 3;
    _bytes
      ..addAll([0x1d, 0x28, 0x6b, 4, 0, 49, 65, 50, 0]) // model 2
      ..addAll([0x1d, 0x28, 0x6b, 3, 0, 49, 67, moduleSize.clamp(1, 16)])
      ..addAll([0x1d, 0x28, 0x6b, 3, 0, 49, 69, 49]) // error level M
      ..addAll([0x1d, 0x28, 0x6b, len & 0xff, len >> 8, 49, 80, 48, ...d])
      ..addAll([0x1d, 0x28, 0x6b, 3, 0, 49, 81, 48]); // print
    return this;
  }

  /// A black and white image, one bit per pixel, rows padded to whole bytes.
  /// Used for Malayalam and logos, which the printer's own fonts cannot draw.
  EscPos raster({
    required int widthPx,
    required int heightPx,
    required List<int> bits,
  }) {
    final bytesPerRow = (widthPx + 7) ~/ 8;
    if (bits.length != bytesPerRow * heightPx) {
      throw ArgumentError('bits length does not match the image size');
    }
    _bytes.addAll([
      0x1d, 0x76, 0x30, 0, //
      bytesPerRow & 0xff, bytesPerRow >> 8,
      heightPx & 0xff, heightPx >> 8,
      ...bits,
    ]);
    return this;
  }

  EscPos cut() {
    feed(3);
    _bytes.addAll([0x1d, 0x56, 0x42, 0]); // partial cut
    return this;
  }

  /// Pulse the cash drawer connected to the printer.
  EscPos openDrawer() {
    _bytes.addAll([0x1b, 0x70, 0, 25, 250]);
    return this;
  }

  /// Printer-safe bytes: anything outside printable ASCII becomes '?'.
  static List<int> latin(String s) => [
    for (final c in utf8.decode(utf8.encode(s)).runes)
      (c >= 0x20 && c < 0x7f) ? c : (c == 0x0a ? 0x0a : 0x3f),
  ];
}

/// Splits [s] into lines no longer than [width], breaking at spaces.
List<String> wrapText(String s, int width) {
  final out = <String>[];
  for (final para in s.split('\n')) {
    var line = '';
    for (final word in para.split(' ')) {
      var w = word;
      while (w.length > width) {
        if (line.isNotEmpty) {
          out.add(line);
          line = '';
        }
        out.add(w.substring(0, width));
        w = w.substring(width);
      }
      if (line.isEmpty) {
        line = w;
      } else if (line.length + 1 + w.length <= width) {
        line = '$line $w';
      } else {
        out.add(line);
        line = w;
      }
    }
    out.add(line);
  }
  return out;
}
