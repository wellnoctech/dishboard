import 'dart:convert';

import 'package:dishboard_sync/dishboard_sync.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

CloudAccounts accounts(http.Response Function(http.Request) h) => CloudAccounts(
  url: 'https://x.supabase.co',
  anonKey: 'k',
  client: MockClient((r) async => h(r)),
);

void main() {
  test('sign up works when the cloud returns a session', () async {
    final a = accounts(
      (r) => http.Response(jsonEncode({'access_token': 't'}), 200),
    );
    await a.signUp('a@b.com', 'secret1');
  });

  test('sign up says when email confirmation is still on', () async {
    final a = accounts((r) => http.Response(jsonEncode({'id': '1'}), 200));
    await expectLater(
      a.signUp('a@b.com', 'secret1'),
      throwsA(
        isA<CloudException>().having((e) => e.code, 'code', 'confirm_email'),
      ),
    );
  });

  test('existing email and wrong password give plain messages', () async {
    final dup = accounts(
      (r) =>
          http.Response(jsonEncode({'error_code': 'user_already_exists'}), 422),
    );
    await expectLater(
      dup.signUp('a@b.com', 'secret1'),
      throwsA(
        isA<CloudException>().having(
          (e) => e.message,
          'm',
          contains('already has an account'),
        ),
      ),
    );
    final bad = accounts(
      (r) =>
          http.Response(jsonEncode({'error_code': 'invalid_credentials'}), 400),
    );
    await expectLater(
      bad.signIn('a@b.com', 'nope'),
      throwsA(
        isA<CloudException>().having(
          (e) => e.message,
          'm',
          'Wrong email or password',
        ),
      ),
    );
  });

  test('no internet is reported as such', () async {
    final a = CloudAccounts(
      url: 'https://x.supabase.co',
      anonKey: 'k',
      client: MockClient((r) async => throw Exception('offline')),
    );
    await expectLater(
      a.signIn('a@b.com', 'secret1'),
      throwsA(isA<CloudException>().having((e) => e.code, 'code', 'network')),
    );
  });
}
