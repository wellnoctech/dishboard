import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:drift/drift.dart' show Value;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'hub.dart';
import 'local_hub_api.dart';

class _Ctx {
  _Ctx(this.request, this.body, this.api, this.deviceId);
  final Request request;
  final Map<String, Object?> body;
  final LocalHubApi? api;
  final String deviceId;

  LocalHubApi get a => api!;
  String? str(String k) => body[k] as String?;
  int? integer(String k) => body[k] as int?;
}

/// Exposes a [Hub] to waiter phones over HTTP and WebSocket on the local
/// network.
class HubServer {
  HubServer._(this.hub, this._server);

  final Hub hub;
  final HttpServer _server;
  final _sockets = <WebSocketChannel>{};

  int get port => _server.port;

  static Future<HubServer> start(
    Hub hub, {
    int port = defaultHubPort,
    Object address = '0.0.0.0',
  }) async {
    late HubServer self;
    final handler = const Pipeline()
        .addMiddleware(_errors())
        .addHandler((req) => self._router(req));
    final server = await io.serve(handler, address, port);
    self = HubServer._(hub, server);
    return self;
  }

  Future<void> stop() async {
    for (final s in _sockets.toList()) {
      await s.sink.close();
    }
    await _server.close(force: true);
  }

  // ---- routing -------------------------------------------------------

  late final Handler _router = _buildRouter().call;

  Router _buildRouter() {
    final r = Router();
    r.get(
      '/api/ping',
      (Request req) => _json(
        PingResponse(
          commandId: 'ping',
          hubName: hub.hubName,
          protocolVersion: hubProtocolVersion,
          minPhoneProtocol: minPhoneProtocolVersion,
          serverTimeUtc: hub.now.toUtc(),
        ).toJson(),
      ),
    );

    r.post('/api/pair', (Request req) async {
      final body = await _body(req);
      final res = await hub.pairDevice(
        body['code'] as String? ?? '',
        body['deviceName'] as String? ?? '',
      );
      return _json({
        'deviceId': res.deviceId,
        'token': res.token,
        'hubName': hub.hubName,
        'staffName': res.staffName,
      });
    });

    r.post('/api/login', (Request req) async {
      final device = await _device(req);
      final body = await _body(req);
      final api = await hub.loginWithPin(
        body['pin'] as String? ?? '',
        deviceId: device,
        staffId: body['staffId'] as String?,
      );
      return _json(api.session.toJson());
    });

    r.post(
      '/api/logout',
      _h(auth: true, (c) async {
        hub.logout(c.a.session.token);
        return {'ok': true};
      }),
    );

    r.get(
      '/api/menu',
      _h(auth: true, (c) async => (await c.a.menu()).toJson()),
    );
    r.get(
      '/api/tables',
      _h(
        auth: true,
        (c) async => {
          'tables': [for (final t in await c.a.tables()) t.toJson()],
        },
      ),
    );

    r.get(
      '/api/orders',
      _h(auth: true, (c) async {
        final q = c.request.url.queryParameters;
        final list = q['active'] == '1'
            ? await c.a.activeOrders(tableId: q['table'])
            : await c.a.recentOrders(
                status: q['status'],
                limit: int.tryParse(q['limit'] ?? '') ?? 100,
              );
        return {
          'orders': [for (final o in list) o.toJson()],
        };
      }),
    );

    r.post(
      '/api/orders',
      _h(
        auth: true,
        (c) async => (await c.a.openOrder(
          tableId: c.str('tableId'),
          type: c.str('type') ?? 'dineIn',
          guestCount: c.integer('guestCount'),
          note: c.str('note'),
        )).toJson(),
      ),
    );

    r.get(
      '/api/orders/<id>',
      _p1(auth: true, (c, p) async => (await c.a.order(p[0])).toJson()),
    );

    r.post(
      '/api/orders/<id>/items',
      _p1(
        auth: true,
        (c, p) async => (await c.a.addItem(
          p[0],
          c.str('menuItemId') ?? '',
          quantity: c.integer('quantity') ?? 1,
          note: c.str('note'),
        )).toJson(),
      ),
    );

    r.patch(
      '/api/orders/<id>/items/<itemId>',
      _p2(auth: true, (c, p) async {
        OrderDto? last;
        if (c.body.containsKey('quantity')) {
          last = await c.a.setQuantity(p[0], p[1], c.integer('quantity') ?? 0);
        }
        if (c.body.containsKey('note')) {
          last = await c.a.setItemNote(p[0], p[1], c.str('note'));
        }
        return (last ?? await c.a.order(p[0])).toJson();
      }),
    );

    r.post(
      '/api/orders/<id>/items/<itemId>/cancel',
      _p2(
        auth: true,
        (c, p) async =>
            (await c.a.cancelItem(p[0], p[1], c.str('reason') ?? '')).toJson(),
      ),
    );

    r.post(
      '/api/orders/<id>/kot',
      _p1(auth: true, (c, p) async => (await c.a.sendKot(p[0])).toJson()),
    );
    r.post(
      '/api/orders/<id>/discount',
      _p1(
        auth: true,
        (c, p) async => (await c.a.setDiscount(
          p[0],
          percentBp: c.integer('percentBp'),
          flatPaise: c.integer('flatPaise'),
        )).toJson(),
      ),
    );
    r.post(
      '/api/orders/<id>/customer',
      _p1(
        auth: true,
        (c, p) async =>
            (await c.a.setCustomer(p[0], c.str('customerId'))).toJson(),
      ),
    );
    r.post(
      '/api/orders/<id>/move',
      _p1(
        auth: true,
        (c, p) async =>
            (await c.a.moveToTable(p[0], c.str('tableId') ?? '')).toJson(),
      ),
    );
    r.post(
      '/api/orders/<id>/merge',
      _p1(
        auth: true,
        (c, p) async =>
            (await c.a.merge(c.str('sourceId') ?? '', p[0])).toJson(),
      ),
    );
    r.post(
      '/api/orders/<id>/split',
      _p1(auth: true, (c, p) async {
        final parts = {
          for (final e in ((c.body['parts'] ?? const {}) as Map).entries)
            e.key as String: e.value as int,
        };
        return (await c.a.split(p[0], parts)).toJson();
      }),
    );
    r.post(
      '/api/orders/<id>/bill',
      _p1(
        auth: true,
        (c, p) async =>
            (await c.a.bill(p[0], print: c.body['print'] != false)).toJson(),
      ),
    );
    r.post(
      '/api/orders/<id>/reopen',
      _p1(auth: true, (c, p) async => (await c.a.reopen(p[0])).toJson()),
    );
    r.post(
      '/api/orders/<id>/pay',
      _p1(auth: true, (c, p) async {
        final payments = [
          for (final e in (c.body['payments'] as List? ?? const []))
            PaymentDto.fromJson((e as Map).cast<String, Object?>()),
        ];
        return (await c.a.pay(
          p[0],
          payments,
          printBill: c.body['printBill'] != false,
        )).toJson();
      }),
    );
    r.post(
      '/api/orders/<id>/void',
      _p1(
        auth: true,
        (c, p) async =>
            (await c.a.voidOrder(p[0], c.str('reason') ?? '')).toJson(),
      ),
    );
    r.post(
      '/api/orders/<id>/discard-empty',
      _p1(
        auth: true,
        (c, p) async => {'discarded': await c.a.discardIfEmpty(p[0])},
      ),
    );
    r.post(
      '/api/orders/<id>/waiter-bill',
      _p1(auth: true, (c, p) async {
        await c.a.printWaiterBill(p[0]);
        return {'ok': true};
      }),
    );
    r.post(
      '/api/orders/<id>/reprint',
      _p1(auth: true, (c, p) async {
        await c.a.reprintBill(p[0]);
        return {'ok': true};
      }),
    );

    r.get(
      '/api/customers',
      _h(
        auth: true,
        (c) async => {
          'customers': [
            for (final x in await c.a.searchCustomers(
              c.request.url.queryParameters['q'] ?? '',
            ))
              x.toJson(),
          ],
        },
      ),
    );
    r.post(
      '/api/customers',
      _h(
        auth: true,
        (c) async => (await c.a.addCustomer(
          c.str('name') ?? '',
          phone: c.str('phone'),
          place: c.str('place'),
        )).toJson(),
      ),
    );

    r.get('/ws', (Request req) async {
      final api = await hub.apiForSession(
        req.url.queryParameters['session'] ?? '',
      );
      if (api == null) {
        throw HubException('Sign in again', code: 'unauthorized');
      }
      return webSocketHandler((WebSocketChannel ch, String? _) {
        _sockets.add(ch);
        final sub = hub.events.listen(
          (e) => ch.sink.add(jsonEncode(e.toJson())),
        );
        ch.stream.listen(
          (_) {},
          onDone: () {
            sub.cancel();
            _sockets.remove(ch);
          },
          onError: (_) {
            sub.cancel();
            _sockets.remove(ch);
          },
        );
      })(req);
    });

    r.all(
      '/<ignored|.*>',
      (Request req) => _fail(404, 'Not found', 'notFound'),
    );
    return r;
  }

  // ---- plumbing ------------------------------------------------------

  Handler _h(
    Future<Map<String, Object?>> Function(_Ctx c) fn, {
    bool auth = false,
  }) {
    return (Request req) => _run(req, auth, (c, _) => fn(c), const []);
  }

  Future<Response> Function(Request, String) _p1(
    Future<Map<String, Object?>> Function(_Ctx c, List<String> p) fn, {
    bool auth = false,
  }) {
    return (Request req, String a) => _run(req, auth, fn, [a]);
  }

  Future<Response> Function(Request, String, String) _p2(
    Future<Map<String, Object?>> Function(_Ctx c, List<String> p) fn, {
    bool auth = false,
  }) {
    return (Request req, String a, String b) => _run(req, auth, fn, [a, b]);
  }

  Future<Response> _run(
    Request req,
    bool auth,
    Future<Map<String, Object?>> Function(_Ctx c, List<String> p) fn,
    List<String> params,
  ) async {
    final device = await _device(req);
    final body = await _body(req);
    LocalHubApi? api;
    if (auth) {
      api = await hub.apiForSession(req.headers['x-session'] ?? '');
      if (api == null) {
        throw HubException('Sign in again', code: 'unauthorized');
      }
    }
    final commandId = req.headers['x-command-id'];
    final mutating = req.method != 'GET';
    if (mutating && commandId != null) {
      final prior = await (hub.db.select(
        hub.db.processedCommands,
      )..where((t) => t.commandId.equals(commandId))).getSingleOrNull();
      if (prior != null) {
        final saved = jsonDecode(prior.response) as Map<String, Object?>;
        return Response(
          saved['status'] as int,
          body: saved['body'] as String,
          headers: {'content-type': 'application/json', 'x-replayed': '1'},
        );
      }
    }
    Response response;
    try {
      final result = await fn(_Ctx(req, body, api, device), params);
      response = _json(result);
    } on HubException catch (e) {
      response = _fail(_status(e.code), e.message, e.code);
    }
    if (mutating && commandId != null) {
      await hub.db
          .into(hub.db.processedCommands)
          .insertOnConflictUpdate(
            ProcessedCommandsCompanion(
              commandId: Value(commandId),
              response: Value(
                jsonEncode({
                  'status': response.statusCode,
                  'body': await response.readAsString(),
                }),
              ),
              createdAt: Value(hub.now),
            ),
          );
      // the body stream was consumed; rebuild the response
      final saved = await (hub.db.select(
        hub.db.processedCommands,
      )..where((t) => t.commandId.equals(commandId))).getSingle();
      final m = jsonDecode(saved.response) as Map<String, Object?>;
      return Response(
        m['status'] as int,
        body: m['body'] as String,
        headers: {'content-type': 'application/json'},
      );
    }
    return response;
  }

  Future<String> _device(Request req) async {
    final h = req.headers['authorization'] ?? '';
    final token = h.startsWith('Bearer ') ? h.substring(7) : '';
    final d = await hub.access.authenticateDevice(token);
    if (d == null) {
      throw HubException(
        'This phone was removed from the counter. Pair it again.',
        code: 'device',
      );
    }
    return d.id;
  }

  Future<Map<String, Object?>> _body(Request req) async {
    if (req.method == 'GET') return const {};
    final text = await req.readAsString();
    if (text.trim().isEmpty) return const {};
    try {
      return (jsonDecode(text) as Map).cast<String, Object?>();
    } catch (_) {
      throw HubException('Bad request body');
    }
  }

  static int _status(String code) => switch (code) {
    'unauthorized' || 'device' => 401,
    'locked' => 429,
    'forbidden' => 403,
    'notFound' => 404,
    _ => 409,
  };

  static Response _json(Object body, {int status = 200}) => Response(
    status,
    body: jsonEncode(body),
    headers: {'content-type': 'application/json'},
  );

  static Response _fail(int status, String message, String code) =>
      _json({'error': message, 'code': code}, status: status);

  static Middleware _errors() =>
      (inner) => (req) async {
        try {
          return await inner(req);
        } on HubException catch (e) {
          return _fail(_status(e.code), e.message, e.code);
        } on HijackException {
          rethrow;
        } on SocketException {
          rethrow;
        } catch (e) {
          return _fail(500, 'Something went wrong on the counter', 'server');
        }
      };
}
