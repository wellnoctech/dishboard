import 'dart:convert';

import 'package:http/http.dart' as http;

import 'sync_worker.dart';

/// Signs in to Supabase with email and password and keeps the access token
/// fresh. The hub signs in as the restaurant owner's cloud account.
class SupabaseAuth {
  SupabaseAuth({
    required this.url,
    required this.anonKey,
    required this.email,
    required this.password,
    http.Client? client,
    DateTime Function()? clock,
  }) : _client = client ?? http.Client(),
       _clock = clock ?? DateTime.now;

  final String url;
  final String anonKey;
  final String email;
  final String password;
  final http.Client _client;
  final DateTime Function() _clock;

  String? _token;
  String? _refresh;
  DateTime _expires = DateTime.fromMillisecondsSinceEpoch(0);

  Future<String> accessToken() async {
    if (_token != null && _clock().isBefore(_expires)) return _token!;
    if (_refresh != null) {
      try {
        await _grant('refresh_token', {'refresh_token': _refresh});
        return _token!;
      } catch (_) {
        // fall back to a fresh sign in
      }
    }
    await _grant('password', {'email': email, 'password': password});
    return _token!;
  }

  Future<void> _grant(String type, Map<String, Object?> body) async {
    final r = await _client.post(
      Uri.parse('$url/auth/v1/token?grant_type=$type'),
      headers: {'apikey': anonKey, 'content-type': 'application/json'},
      body: jsonEncode(body),
    );
    if (r.statusCode != 200) {
      throw Exception('Cloud sign in failed (${r.statusCode})');
    }
    final j = jsonDecode(r.body) as Map<String, Object?>;
    _token = j['access_token'] as String;
    _refresh = j['refresh_token'] as String?;
    final secs = (j['expires_in'] as int?) ?? 3600;
    _expires = _clock().add(Duration(seconds: secs - 60));
  }
}

/// Creates (or finds) the signed-in owner's restaurant in the cloud and
/// returns its id. Safe to call again: the same name gives the same id.
Future<String> registerRestaurant({
  required String url,
  required String anonKey,
  required SupabaseAuth auth,
  required String name,
  http.Client? client,
}) async {
  final c = client ?? http.Client();
  final token = await auth.accessToken();
  final res = await c.post(
    Uri.parse('$url/rest/v1/rpc/register_restaurant'),
    headers: {
      'apikey': anonKey,
      'authorization': 'Bearer $token',
      'content-type': 'application/json',
    },
    body: jsonEncode({'restaurant_name': name}),
  );
  if (res.statusCode != 200) {
    throw Exception(
      'Could not set up the cloud restaurant (${res.statusCode}): ${res.body}',
    );
  }
  return jsonDecode(res.body) as String;
}

/// Uploads changes to the `records` table through Supabase's REST API.
class SupabaseSink implements RemoteSink {
  SupabaseSink({
    required this.url,
    required this.anonKey,
    required this.restaurantId,
    required this.auth,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String url;
  final String anonKey;
  final String restaurantId;
  final SupabaseAuth auth;
  final http.Client _client;

  @override
  Future<void> upload(List<OutboxRecord> records) async {
    if (records.isEmpty) return;
    final token = await auth.accessToken();
    final body = [
      for (final r in records)
        {
          'restaurant_id': restaurantId,
          'entity': r.entity,
          'id': r.rowId,
          'data': r.data,
          'deleted': r.isDelete,
          'changed_at': r.changedAt.toUtc().toIso8601String(),
        },
    ];
    final res = await _client.post(
      Uri.parse('$url/rest/v1/records?on_conflict=restaurant_id,entity,id'),
      headers: {
        'apikey': anonKey,
        'authorization': 'Bearer $token',
        'content-type': 'application/json',
        'prefer': 'resolution=merge-duplicates,return=minimal',
      },
      body: jsonEncode(body),
    );
    if (res.statusCode >= 300) {
      throw Exception('Cloud upload failed (${res.statusCode}): ${res.body}');
    }
  }
}
