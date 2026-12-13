import 'package:dishboard_hub_client/dishboard_hub_client.dart';
import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What the phone remembers about its counter.
class SavedHub {
  const SavedHub(this.host, this.port, this.token);
  final String host;
  final int port;
  final String token;
}

class HubStore {
  static const _host = 'hub.host';
  static const _port = 'hub.port';
  static const _token = 'hub.token';

  Future<SavedHub?> load() async {
    final p = await SharedPreferences.getInstance();
    final h = p.getString(_host);
    final t = p.getString(_token);
    final port = p.getInt(_port);
    if (h == null || t == null || port == null) return null;
    return SavedHub(h, port, t);
  }

  Future<void> save(SavedHub s) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_host, s.host);
    await p.setInt(_port, s.port);
    await p.setString(_token, s.token);
  }

  Future<void> clear() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_host);
    await p.remove(_port);
    await p.remove(_token);
  }
}

enum Stage { loading, unpaired, signedOut, signedIn }

class WaiterState {
  const WaiterState(this.stage, {this.conn, this.api, this.notice});
  final Stage stage;
  final HubConnection? conn;
  final RemoteHubApi? api;
  final String? notice;
}

/// Drives pairing, PIN login and sign out for the phone.
class WaiterController extends Notifier<WaiterState> {
  HubStore store = HubStore();

  @override
  WaiterState build() {
    _init();
    return const WaiterState(Stage.loading);
  }

  Future<void> _init() async {
    final saved = await store.load();
    if (saved == null) {
      state = const WaiterState(Stage.unpaired);
      return;
    }
    state = WaiterState(
      Stage.signedOut,
      conn: HubConnection(
        HubAddress(saved.host, saved.port),
        deviceToken: saved.token,
      ),
    );
  }

  /// Pairs with the counter using the code from its QR. Returns an error
  /// message, or null when it worked.
  Future<String?> pair(
    String host,
    int port,
    String code,
    String deviceName,
  ) async {
    final conn = HubConnection(HubAddress(host, port));
    try {
      await conn.ping();
      final token = await conn.pair(code, deviceName);
      await store.save(SavedHub(host, port, token));
      state = WaiterState(Stage.signedOut, conn: conn);
      return null;
    } on HubException catch (e) {
      return e.message;
    }
  }

  Future<String?> login(String pin) async {
    final conn = state.conn;
    if (conn == null) return 'Not paired';
    try {
      final api = await conn.login(pin);
      state = WaiterState(Stage.signedIn, conn: conn, api: api);
      return null;
    } on HubException catch (e) {
      if (e.code == 'device') {
        // The counter removed this phone, so pair again.
        await store.clear();
        state = const WaiterState(
          Stage.unpaired,
          notice: 'This phone was removed from the counter. Pair it again.',
        );
        return null;
      }
      return e.message;
    }
  }

  void signOut() {
    state = WaiterState(Stage.signedOut, conn: state.conn);
  }

  Future<void> unpair() async {
    await store.clear();
    state = const WaiterState(Stage.unpaired);
  }
}

final waiterProvider = NotifierProvider<WaiterController, WaiterState>(
  WaiterController.new,
);
