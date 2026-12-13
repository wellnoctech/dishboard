import 'dart:async';
import 'dart:convert';

import 'package:dishboard_data/dishboard_data.dart';
import 'package:drift/drift.dart';

/// One queued change, ready to upload.
final class OutboxRecord {
  const OutboxRecord({
    required this.seq,
    required this.entity,
    required this.rowId,
    required this.op,
    required this.data,
    required this.changedAt,
  });
  final int seq;
  final String entity;
  final String rowId;

  /// `upsert` or `delete`.
  final String op;
  final Map<String, Object?> data;
  final DateTime changedAt;
  bool get isDelete => op == 'delete';
}

/// Where changes go. Implementations must be idempotent: uploading the same
/// record twice leaves the same result.
abstract interface class RemoteSink {
  Future<void> upload(List<OutboxRecord> records);
}

/// A snapshot of how sync is doing, for the Back Office status chip.
final class SyncStatus {
  const SyncStatus({
    required this.pending,
    required this.lastSuccess,
    required this.lastError,
    required this.consecutiveFailures,
  });
  final int pending;
  final DateTime? lastSuccess;
  final String? lastError;
  final int consecutiveFailures;
  bool get healthy => consecutiveFailures == 0;
}

/// Uploads the outbox in order, in batches, retrying with a growing delay
/// when the internet is down. The restaurant never waits for it.
class SyncWorker {
  SyncWorker({
    required this.db,
    required this.sink,
    this.batchSize = 100,
    this.baseDelay = const Duration(seconds: 5),
    this.maxDelay = const Duration(minutes: 5),
  });

  final HubDatabase db;
  final RemoteSink sink;
  final int batchSize;
  final Duration baseDelay;
  final Duration maxDelay;

  DateTime? _lastSuccess;
  String? _lastError;
  int _failures = 0;
  DateTime? _retryAt;
  bool _running = false;
  Timer? _timer;

  Future<SyncStatus> status() async {
    final pending =
        await (db.selectOnly(db.syncOutbox)
              ..addColumns([db.syncOutbox.seq.count()])
              ..where(db.syncOutbox.uploadedAt.isNull()))
            .map((r) => r.read(db.syncOutbox.seq.count()) ?? 0)
            .getSingle();
    return SyncStatus(
      pending: pending,
      lastSuccess: _lastSuccess,
      lastError: _lastError,
      consecutiveFailures: _failures,
    );
  }

  /// Uploads everything pending, batch by batch. Returns how many records
  /// were uploaded. Stops at the first failure and waits before trying again.
  Future<int> runOnce({bool ignoreBackoff = false}) async {
    if (_running) return 0;
    final now = db.clock();
    if (!ignoreBackoff && _retryAt != null && now.isBefore(_retryAt!)) {
      return 0;
    }
    _running = true;
    var uploaded = 0;
    try {
      while (true) {
        final rows =
            await (db.select(db.syncOutbox)
                  ..where((t) => t.uploadedAt.isNull())
                  ..orderBy([(t) => OrderingTerm.asc(t.seq)])
                  ..limit(batchSize))
                .get();
        if (rows.isEmpty) break;
        final records = [
          for (final r in rows)
            OutboxRecord(
              seq: r.seq,
              entity: r.entity,
              rowId: r.rowId,
              op: r.op,
              data: (jsonDecode(r.payload) as Map).cast<String, Object?>(),
              changedAt: r.createdAt,
            ),
        ];
        try {
          await sink.upload(_latestPerRow(records));
        } catch (e) {
          _failures++;
          _lastError = e.toString();
          final ms =
              baseDelay.inMilliseconds * (1 << (_failures - 1).clamp(0, 16));
          final capped = ms > maxDelay.inMilliseconds
              ? maxDelay.inMilliseconds
              : ms;
          _retryAt = db.clock().add(Duration(milliseconds: capped));
          await (db.update(db.syncOutbox)
                ..where((t) => t.seq.isIn([for (final r in rows) r.seq])))
              .write(SyncOutboxCompanion(lastError: Value(e.toString())));
          break;
        }
        await (db.update(
          db.syncOutbox,
        )..where((t) => t.seq.isIn([for (final r in rows) r.seq]))).write(
          SyncOutboxCompanion(
            uploadedAt: Value(db.clock()),
            lastError: const Value(null),
          ),
        );
        uploaded += rows.length;
        _failures = 0;
        _lastError = null;
        _retryAt = null;
        _lastSuccess = db.clock();
      }
    } finally {
      _running = false;
    }
    return uploaded;
  }

  /// Within one batch only the newest change of each row matters.
  List<OutboxRecord> _latestPerRow(List<OutboxRecord> records) {
    final latest = <String, OutboxRecord>{};
    for (final r in records) {
      latest['${r.entity}/${r.rowId}'] = r;
    }
    return latest.values.toList();
  }

  /// Deletes uploaded rows older than [keep] so the outbox stays small.
  Future<int> purgeUploaded({Duration keep = const Duration(days: 7)}) {
    final cutoff = db.clock().subtract(keep);
    return (db.delete(db.syncOutbox)..where(
          (t) =>
              t.uploadedAt.isNotNull() &
              t.uploadedAt.isSmallerThanValue(cutoff),
        ))
        .go();
  }

  void start({Duration every = const Duration(seconds: 15)}) {
    _timer?.cancel();
    _timer = Timer.periodic(every, (_) => unawaited(runOnce()));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
