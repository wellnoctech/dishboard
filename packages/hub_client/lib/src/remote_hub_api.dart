import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

/// Where a paired phone finds its hub.
final class HubAddress {
  const HubAddress(this.host, this.port);
  final String host;
  final int port;
  Uri uri(String path, [Map<String, String>? query]) => Uri(
    scheme: 'http',
    host: host,
    port: port,
    path: path,
    queryParameters: query,
  );
}

String _newCommandId() {
  final r = Random.secure();
  return List.generate(
    16,
    (_) => r.nextInt(256),
  ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// A phone's connection to the hub: pairing, then PIN login.
class HubConnection {
  HubConnection(this.address, {http.Client? client, this.deviceToken})
    : _client = client ?? http.Client();

  final HubAddress address;
  final http.Client _client;
  String? deviceToken;

  /// Checks the hub is reachable and speaks our protocol version.
  Future<PingResponse> ping() async {
    final r = await _send('GET', '/api/ping', auth: false);
    final p = PingResponse.fromJson(r);
    if (!p.isCompatible) {
      throw HubException(
        p.counterNeedsUpdate
            ? 'The counter app is too old for this phone. Update DishBoard on the counter computer.'
            : 'This phone app is too old for the counter. Update DishBoard from the app store.',
        code: 'version',
      );
    }
    return p;
  }

  /// Pairs this phone using the code from the counter's QR code.
  /// Name of the person this phone belongs to, set by [pair].
  String? pairedStaffName;

  Future<String> pair(String code, String deviceName) async {
    final r = await _send(
      'POST',
      '/api/pair',
      body: {'code': code, 'deviceName': deviceName},
      auth: false,
    );
    deviceToken = r['token'] as String;
    pairedStaffName = r['staffName'] as String?;
    return deviceToken!;
  }

  Future<RemoteHubApi> login(String pin) async {
    final r = await _send('POST', '/api/login', body: {'pin': pin});
    return RemoteHubApi._(this, SessionDto.fromJson(r));
  }

  Future<Map<String, Object?>> _send(
    String method,
    String path, {
    Map<String, Object?>? body,
    Map<String, String>? query,
    String? session,
    bool auth = true,
    String? commandId,
    int retries = 0,
  }) async {
    final req = http.Request(method, address.uri(path, query));
    req.headers['content-type'] = 'application/json';
    if (auth && deviceToken != null) {
      req.headers['authorization'] = 'Bearer $deviceToken';
    }
    if (session != null) req.headers['x-session'] = session;
    if (commandId != null) req.headers['x-command-id'] = commandId;
    if (body != null) req.body = jsonEncode(body);

    http.StreamedResponse streamed;
    try {
      streamed = await _client.send(req).timeout(const Duration(seconds: 8));
    } on Object {
      // Network trouble: retry with the same command id, so the hub never
      // applies the same action twice.
      if (retries > 0 && method != 'GET') {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        return _send(
          method,
          path,
          body: body,
          query: query,
          session: session,
          auth: auth,
          commandId: commandId,
          retries: retries - 1,
        );
      }
      throw HubException(
        'Cannot reach the counter. Check the WiFi.',
        code: 'network',
      );
    }
    final text = await streamed.stream.bytesToString();
    Map<String, Object?> json;
    try {
      json = (jsonDecode(text) as Map).cast<String, Object?>();
    } catch (_) {
      throw HubException(
        'The counter sent an unreadable answer',
        code: 'network',
      );
    }
    if (streamed.statusCode >= 400) {
      throw HubException(
        json['error'] as String? ?? 'Request failed',
        code: json['code'] as String? ?? 'rule',
      );
    }
    return json;
  }

  void close() => _client.close();
}

/// [HubApi] over HTTP for waiter phones.
class RemoteHubApi implements HubApi {
  RemoteHubApi._(this._conn, this.session);
  final HubConnection _conn;

  @override
  final SessionDto session;

  Future<Map<String, Object?>> _get(String path, [Map<String, String>? q]) =>
      _conn._send('GET', path, query: q, session: session.token);

  /// Writes carry a fresh command id and retry on network failure.
  Future<Map<String, Object?>> _post(
    String path, [
    Map<String, Object?>? body,
  ]) => _conn._send(
    'POST',
    path,
    body: body ?? const {},
    session: session.token,
    commandId: _newCommandId(),
    retries: 2,
  );

  Future<OrderDto> _order(Future<Map<String, Object?>> f) async =>
      OrderDto.fromJson(await f);

  @override
  Future<MenuDto> menu() async => MenuDto.fromJson(await _get('/api/menu'));

  @override
  Future<List<TableStateDto>> tables() async => [
    for (final t in (await _get('/api/tables'))['tables'] as List)
      TableStateDto.fromJson((t as Map).cast<String, Object?>()),
  ];

  @override
  Future<OrderDto> order(String id) => _order(_get('/api/orders/$id'));

  List<OrderDto> _orders(Map<String, Object?> r) => [
    for (final o in r['orders'] as List)
      OrderDto.fromJson((o as Map).cast<String, Object?>()),
  ];

  @override
  Future<List<OrderDto>> activeOrders({String? tableId}) async =>
      _orders(await _get('/api/orders', {'active': '1', 'table': ?tableId}));

  @override
  Future<List<OrderDto>> recentOrders({
    String? status,
    int limit = 100,
  }) async => _orders(
    await _get('/api/orders', {'status': ?status, 'limit': '$limit'}),
  );

  @override
  Future<OrderDto> openOrder({
    String? tableId,
    String type = 'dineIn',
    int? guestCount,
    String? note,
  }) => _order(
    _post('/api/orders', {
      'tableId': tableId,
      'type': type,
      'guestCount': guestCount,
      'note': note,
    }),
  );

  @override
  Future<OrderDto> addItem(
    String orderId,
    String menuItemId, {
    int quantity = 1,
    String? note,
  }) => _order(
    _post('/api/orders/$orderId/items', {
      'menuItemId': menuItemId,
      'quantity': quantity,
      'note': note,
    }),
  );

  @override
  Future<OrderDto> setQuantity(String orderId, String itemId, int quantity) =>
      _order(
        _conn._send(
          'PATCH',
          '/api/orders/$orderId/items/$itemId',
          body: {'quantity': quantity},
          session: session.token,
          commandId: _newCommandId(),
          retries: 2,
        ),
      );

  @override
  Future<OrderDto> setItemNote(String orderId, String itemId, String? note) =>
      _order(
        _conn._send(
          'PATCH',
          '/api/orders/$orderId/items/$itemId',
          body: {'note': note},
          session: session.token,
          commandId: _newCommandId(),
          retries: 2,
        ),
      );

  @override
  Future<OrderDto> cancelItem(String orderId, String itemId, String reason) =>
      _order(
        _post('/api/orders/$orderId/items/$itemId/cancel', {'reason': reason}),
      );

  @override
  Future<OrderDto> sendKot(String orderId) =>
      _order(_post('/api/orders/$orderId/kot'));

  @override
  Future<OrderDto> setDiscount(
    String orderId, {
    int? percentBp,
    int? flatPaise,
  }) => _order(
    _post('/api/orders/$orderId/discount', {
      'percentBp': percentBp,
      'flatPaise': flatPaise,
    }),
  );

  @override
  Future<OrderDto> setCustomer(String orderId, String? customerId) => _order(
    _post('/api/orders/$orderId/customer', {'customerId': customerId}),
  );

  @override
  Future<OrderDto> moveToTable(String orderId, String tableId) =>
      _order(_post('/api/orders/$orderId/move', {'tableId': tableId}));

  @override
  Future<OrderDto> merge(String sourceId, String targetId) =>
      _order(_post('/api/orders/$targetId/merge', {'sourceId': sourceId}));

  @override
  Future<OrderDto> split(String orderId, Map<String, int> parts) =>
      _order(_post('/api/orders/$orderId/split', {'parts': parts}));

  @override
  Future<OrderDto> bill(String orderId, {bool print = true}) =>
      _order(_post('/api/orders/$orderId/bill', {'print': print}));

  @override
  Future<OrderDto> reopen(String orderId) =>
      _order(_post('/api/orders/$orderId/reopen'));

  @override
  Future<OrderDto> pay(
    String orderId,
    List<PaymentDto> payments, {
    bool printBill = true,
  }) => _order(
    _post('/api/orders/$orderId/pay', {
      'payments': [for (final p in payments) p.toJson()],
      'printBill': printBill,
    }),
  );

  @override
  Future<OrderDto> voidOrder(String orderId, String reason) =>
      _order(_post('/api/orders/$orderId/void', {'reason': reason}));

  @override
  Future<bool> discardIfEmpty(String orderId) async =>
      (await _post('/api/orders/$orderId/discard-empty'))['discarded'] == true;

  @override
  Future<void> printWaiterBill(String orderId) async {
    await _post('/api/orders/$orderId/waiter-bill');
  }

  @override
  Future<void> reprintBill(String orderId) async {
    await _post('/api/orders/$orderId/reprint');
  }

  @override
  Future<List<CustomerDto>> searchCustomers(String query) async => [
    for (final c
        in (await _get('/api/customers', {'q': query}))['customers'] as List)
      CustomerDto.fromJson((c as Map).cast<String, Object?>()),
  ];

  @override
  Future<CustomerDto> addCustomer(
    String name, {
    String? phone,
    String? place,
  }) async => CustomerDto.fromJson(
    await _post('/api/customers', {
      'name': name,
      'phone': phone,
      'place': place,
    }),
  );

  /// Live events over a WebSocket that reconnects by itself if the WiFi
  /// drops. Listeners should also refetch when it reconnects.
  @override
  Stream<HubEvent> events() {
    late StreamController<HubEvent> controller;
    WebSocketChannel? channel;
    var closed = false;

    Future<void> connect() async {
      while (!closed) {
        try {
          final uri = Uri(
            scheme: 'ws',
            host: _conn.address.host,
            port: _conn.address.port,
            path: '/ws',
            queryParameters: {'session': session.token},
          );
          channel = WebSocketChannel.connect(uri);
          await channel!.ready;
          await for (final m in channel!.stream) {
            controller.add(
              HubEvent.fromJson(
                (jsonDecode(m as String) as Map).cast<String, Object?>(),
              ),
            );
          }
        } on Object {
          // fall through to retry
        }
        if (closed) break;
        controller.add(const HubEvent('reconnecting'));
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }

    controller = StreamController<HubEvent>(
      onListen: () => unawaited(connect()),
      onCancel: () {
        closed = true;
        channel?.sink.close();
      },
    );
    return controller.stream;
  }
}
