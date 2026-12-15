import 'dart:convert';

import 'package:http/http.dart' as http;

import 'sync_worker.dart';

/// A cloud problem with a message that can be shown to the restaurant owner.
class CloudException implements Exception {
  CloudException(this.message, {this.code});
  final String message;
  final String? code;
  @override
  String toString() => message;
}

String _friendly(int status, String body) {
  String? code, msg;
  try {
    final j = jsonDecode(body);
    if (j is Map) {
      code = (j['error_code'] ?? j['code'])?.toString();
      msg = (j['msg'] ?? j['message'] ?? j['error_description'])?.toString();
    }
  } catch (_) {}
  switch (code) {
    case 'invalid_credentials':
      return 'Wrong email or password';
    case 'user_already_exists':
    case 'email_exists':
      return 'This email already has an account. Choose "I already have an account".';
    case 'weak_password':
      return 'Choose a stronger password (at least 6 characters)';
    case 'validation_failed':
    case 'email_address_invalid':
      return 'Enter a valid email address';
    case 'over_request_rate_limit':
    case 'over_email_send_rate_limit':
      return 'Too many attempts. Wait a few minutes and try again';
    case 'signup_disabled':
      return 'New accounts are switched off for this project';
  }
  return msg ?? 'The cloud answered with an error ($status)';
}

/// Creating and checking cloud accounts.
class CloudAccounts {
  CloudAccounts({required this.url, required this.anonKey, http.Client? client})
    : _client = client ?? http.Client();
  final String url;
  final String anonKey;
  final http.Client _client;

  Future<http.Response> _post(String path, Map<String, Object?> body) async {
    try {
      return await _client
          .post(
            Uri.parse('$url$path'),
            headers: {'apikey': anonKey, 'content-type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));
    } on Object {
      throw CloudException(
        'Cannot reach the internet. Check the connection, or set up without cloud copy for now.',
        code: 'network',
      );
    }
  }

  /// Creates a new account. Needs "Confirm email" switched off in Supabase.
  Future<void> signUp(String email, String password) async {
    final r = await _post('/auth/v1/signup', {
      'email': email,
      'password': password,
    });
    if (r.statusCode >= 300) {
      throw CloudException(_friendly(r.statusCode, r.body));
    }
    final j = jsonDecode(r.body);
    // Without a session the project still wants the email confirmed.
    if (j is Map && j['access_token'] == null) {
      throw CloudException(
        'The account needs email confirmation, which is not switched off yet',
        code: 'confirm_email',
      );
    }
  }

  /// Checks an email and password. Throws [CloudException] when wrong.
  Future<void> signIn(String email, String password) async {
    await signInForToken(email, password);
  }

  /// Signs in and returns the access token for follow-up requests.
  Future<String> signInForToken(String email, String password) async {
    final r = await _post('/auth/v1/token?grant_type=password', {
      'email': email,
      'password': password,
    });
    if (r.statusCode != 200) {
      throw CloudException(_friendly(r.statusCode, r.body));
    }
    return (jsonDecode(r.body) as Map)['access_token'] as String;
  }

  Map<String, String> _auth(String token) => {
    'apikey': anonKey,
    'authorization': 'Bearer $token',
  };

  /// The restaurants this account belongs to, oldest first.
  Future<List<CloudRestaurant>> restaurants(String token) async {
    http.Response r;
    try {
      r = await _client
          .get(
            Uri.parse(
              '$url/rest/v1/members?select=role,restaurants(id,name,created_at)',
            ),
            headers: _auth(token),
          )
          .timeout(const Duration(seconds: 20));
    } on Object {
      throw CloudException(
        'Cannot reach the internet. Check the connection and try again.',
        code: 'network',
      );
    }
    if (r.statusCode != 200) {
      throw CloudException(_friendly(r.statusCode, r.body));
    }
    final list = <CloudRestaurant>[
      for (final m in jsonDecode(utf8.decode(r.bodyBytes)) as List)
        if ((m as Map)['restaurants'] is Map)
          CloudRestaurant(
            (m['restaurants'] as Map)['id'] as String,
            (m['restaurants'] as Map)['name'] as String,
            created: DateTime.tryParse(
              '${(m['restaurants'] as Map)['created_at']}',
            ),
          ),
    ];
    list.sort(
      (a, b) =>
          (a.created ?? DateTime(2000)).compareTo(b.created ?? DateTime(2000)),
    );
    return list;
  }

  /// Every record of a restaurant, a page at a time. [onProgress] gets the
  /// number fetched so far.
  Future<List<CloudRecord>> fetchRecords(
    String token,
    String restaurantId, {
    int pageSize = 1000,
    void Function(int)? onProgress,
  }) async {
    final out = <CloudRecord>[];
    while (true) {
      http.Response r;
      try {
        r = await _client
            .get(
              Uri.parse(
                '$url/rest/v1/records?restaurant_id=eq.$restaurantId'
                '&select=entity,id,data,deleted&order=entity.asc,id.asc'
                '&limit=$pageSize&offset=${out.length}',
              ),
              headers: _auth(token),
            )
            .timeout(const Duration(seconds: 60));
      } on Object {
        throw CloudException(
          'The connection dropped while restoring. Try again.',
          code: 'network',
        );
      }
      if (r.statusCode != 200) {
        throw CloudException(_friendly(r.statusCode, r.body));
      }
      final page = jsonDecode(utf8.decode(r.bodyBytes)) as List;
      for (final e in page) {
        final m = e as Map;
        out.add(
          CloudRecord(
            m['entity'] as String,
            m['id'] as String,
            (m['data'] as Map).cast<String, Object?>(),
            deleted: m['deleted'] == true,
          ),
        );
      }
      onProgress?.call(out.length);
      if (page.length < pageSize) return out;
    }
  }
}

/// A restaurant in the cloud that an account belongs to.
class CloudRestaurant {
  const CloudRestaurant(this.id, this.name, {this.created});
  final String id;
  final String name;
  final DateTime? created;
}

/// One synced row as stored in the cloud.
class CloudRecord {
  const CloudRecord(this.entity, this.id, this.data, {this.deleted = false});
  final String entity;
  final String id;
  final Map<String, Object?> data;
  final bool deleted;
}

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
      throw CloudException(_friendly(r.statusCode, r.body));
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
