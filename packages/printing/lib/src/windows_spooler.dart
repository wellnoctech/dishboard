import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// Sends raw bytes (ESC/POS) to a Windows printer queue through the print
/// spooler, bypassing the driver's own rendering. Works for USB, serial and
/// shared printers that are installed in Windows.
void windowsRawPrint(String printerName, List<int> bytes) {
  final handle = calloc<IntPtr>();
  final name = printerName.toNativeUtf16();
  final doc = calloc<DOC_INFO_1>();
  final docName = 'DishBoard'.toNativeUtf16();
  final dataType = 'RAW'.toNativeUtf16();
  final buffer = calloc<Uint8>(bytes.length);
  final written = calloc<Uint32>();
  var opened = false;
  try {
    if (OpenPrinter(name, handle, nullptr) == 0) {
      throw StateError(
        'Windows cannot open the printer "$printerName". Check that it is '
        'installed and switched on.',
      );
    }
    opened = true;
    doc.ref
      ..pDocName = docName
      ..pOutputFile = nullptr
      ..pDatatype = dataType;
    if (StartDocPrinter(handle.value, 1, doc) == 0) {
      throw StateError('Windows would not start a print job on "$printerName"');
    }
    try {
      StartPagePrinter(handle.value);
      buffer.asTypedList(bytes.length).setAll(0, bytes);
      final ok = WritePrinter(handle.value, buffer, bytes.length, written);
      EndPagePrinter(handle.value);
      if (ok == 0 || written.value != bytes.length) {
        throw StateError('Windows could not send everything to "$printerName"');
      }
    } finally {
      EndDocPrinter(handle.value);
    }
  } finally {
    if (opened) ClosePrinter(handle.value);
    free(handle);
    free(name);
    free(doc);
    free(docName);
    free(dataType);
    free(buffer);
    free(written);
  }
}
