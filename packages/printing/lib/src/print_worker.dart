import 'dart:async';

import 'package:dishboard_data/dishboard_data.dart';
import 'package:drift/drift.dart';

import 'receipts.dart';
import 'transport.dart';

/// Prints queued jobs, retrying with a growing delay when a printer is off
/// or the cable is unplugged, and never printing a job twice.
class PrintWorker {
  PrintWorker({
    required HubDatabase db,
    required this.transport,
    this.renderer = const TextReceiptRenderer(),
    this.maxAttempts = 6,
    this.baseDelay = const Duration(seconds: 2),
    this.maxDelay = const Duration(minutes: 1),
  }) : _db = db,
       _catalog = CatalogRepo(db),
       _settings = SettingsRepo(db);

  final HubDatabase _db;
  final CatalogRepo _catalog;
  final SettingsRepo _settings;
  final PrinterTransport transport;
  final ReceiptRenderer renderer;
  final int maxAttempts;
  final Duration baseDelay;
  final Duration maxDelay;

  Timer? _timer;
  bool _running = false;

  Duration _delayFor(int attempts) {
    final ms = baseDelay.inMilliseconds * (1 << (attempts - 1).clamp(0, 20));
    return Duration(
      milliseconds: ms > maxDelay.inMilliseconds ? maxDelay.inMilliseconds : ms,
    );
  }

  /// One pass over the queue. Returns how many jobs were printed.
  ///
  /// Jobs go oldest first. When a printer fails, its later jobs wait so
  /// slips never come out of order.
  Future<int> runOnce() async {
    if (_running) return 0;
    _running = true;
    try {
      final now = _db.clock();
      final jobs =
          await (_db.select(_db.printJobs)
                ..where((t) => t.status.equals('pending'))
                ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
              .get();
      final blocked = <String>{};
      final settings = await _settings.load();
      var printed = 0;
      for (final job in jobs) {
        if (blocked.contains(job.printerId)) continue;
        if (job.attempts > 0) {
          final due = job.updatedAt.add(_delayFor(job.attempts));
          if (now.isBefore(due)) {
            blocked.add(job.printerId);
            continue;
          }
        }
        final printer = await _catalog.getPrinter(job.printerId);
        try {
          if (printer == null || !printer.active) {
            throw StateError('Printer is not set up or switched off');
          }
          final bytes = await renderer.render(job, printer, settings);
          await transport.send(printer.host, printer.port, bytes);
          await _mark(job, status: 'printed', printedAt: now);
          printed++;
        } catch (e) {
          final attempts = job.attempts + 1;
          await _mark(
            job,
            status: attempts >= maxAttempts ? 'failed' : 'pending',
            attempts: attempts,
            error: e.toString(),
          );
          blocked.add(job.printerId);
        }
      }
      return printed;
    } finally {
      _running = false;
    }
  }

  Future<void> _mark(
    PrintJob job, {
    required String status,
    DateTime? printedAt,
    int? attempts,
    String? error,
  }) {
    return _db.transaction(() async {
      await (_db.update(
        _db.printJobs,
      )..where((t) => t.id.equals(job.id))).write(
        PrintJobsCompanion(
          status: Value(status),
          printedAt: Value(printedAt),
          attempts: Value.absentIfNull(attempts),
          lastError: Value(error),
          updatedAt: Value(_db.clock()),
        ),
      );
    });
  }

  /// Puts a failed job back in the queue.
  Future<void> retry(String jobId) async {
    await (_db.update(_db.printJobs)..where((t) => t.id.equals(jobId))).write(
      PrintJobsCompanion(
        status: const Value('pending'),
        attempts: const Value(0),
        lastError: const Value(null),
        updatedAt: Value(_db.clock()),
      ),
    );
  }

  Future<List<PrintJob>> failedJobs() =>
      (_db.select(_db.printJobs)
            ..where((t) => t.status.equals('failed'))
            ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
          .get();

  Future<int> pendingCount() async {
    final rows = await (_db.select(
      _db.printJobs,
    )..where((t) => t.status.equals('pending'))).get();
    return rows.length;
  }

  /// Queues a test slip for a printer, to check the connection.
  Future<void> queueTest(String printerId) async {
    final now = _db.clock();
    await _db
        .into(_db.printJobs)
        .insert(
          PrintJobsCompanion.insert(
            id: newId(),
            kind: 'test',
            printerId: printerId,
            payload: '{}',
            createdAt: now,
            updatedAt: now,
          ),
        );
  }

  void start({Duration every = const Duration(seconds: 1)}) {
    _timer?.cancel();
    _timer = Timer.periodic(every, (_) => unawaited(runOnce()));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
