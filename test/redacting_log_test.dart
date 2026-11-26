import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:groovkin/Components/Network/redacting_log.dart';

void main() {
  test('debug and release log lines omit tokens, passwords, and headers', () {
    const token = 'super-secret-session-token';
    const password = 'hunter2-password';
    const jwt = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.signaturevalue';
    final lines = redactedHttpLog(
      method: 'POST',
      uri: Uri.parse('https://example.test/api/login'),
      statusCode: 200,
      headers: {
        'Authorization': 'Bearer $token',
        'Cookie': 'session=$token',
        'Accept': 'application/json',
      },
      body: {
        'password': password,
        'otp': '449211',
        'data': {
          'access_token': token,
          'refresh_token': jwt,
          'name': 'Ada',
        },
        'note': 'Authorization: Bearer $token',
      },
    );
    final logged = lines.join('\n');

    expect(logged, isNot(contains(token)));
    expect(logged, isNot(contains(password)));
    expect(logged, isNot(contains(jwt)));
    expect(logged, isNot(contains('449211')));
    expect(logged, contains('[redacted]'));
    expect(logged, contains('Ada'));
    expect(logged, contains('application/json'));
  });

  test('a disabled logger writes nothing, including in release mode', () {
    final lines = <String>[];
    final logger = RedactingDioLogger(write: lines.add, enabled: false);
    logger.record(
      method: 'POST',
      uri: Uri.parse('https://example.test/api/login'),
      statusCode: 200,
      headers: {'Authorization': 'Bearer live-token'},
      body: {'password': 'secret-value', 'token': 'live-token'},
    );
    expect(lines, isEmpty);
  });

  test('a raw JSON body and a token query do not keep dummy secrets', () {
    const dummyToken = 'dummy-access-token';
    const dummyPassword = 'dummy-password';
    const dummyJwt = 'eyJhbGciOiJub25lIn0.eyJzdWIiOiJkdW1teSJ9.dummysignature';
    final logged = redactedHttpLog(
      method: 'GET',
      uri: Uri.parse(
        'https://example.test/callback?access_token=$dummyToken&page=2',
      ),
      statusCode: 200,
      body:
          '{"password":"$dummyPassword","access_token":"$dummyJwt","name":"Ada"}',
    ).join('\n');

    expect(logged, isNot(contains(dummyToken)));
    expect(logged, isNot(contains(dummyPassword)));
    expect(logged, isNot(contains(dummyJwt)));
    expect(logged, contains('page=2'));
    expect(logged, contains('Ada'));
    expect(logged, contains('[redacted]'));
  });

  test('legacy auth files do not print tokens or customer records', () {
    final sources = [
      File('lib/View/authView/social_sign_in.dart').readAsStringSync(),
      File('lib/View/spotify_login_view.dart').readAsStringSync(),
      File('lib/firebase/notification_services.dart').readAsStringSync(),
      File('lib/View/authView/autController.dart').readAsStringSync(),
      File('lib/main.dart').readAsStringSync(),
    ].join('\n');
    expect(sources, isNot(contains('Access Token')));
    expect(sources, isNot(contains('Device Token')));
    expect(sources, isNot(contains('print(userCredential)')));
    expect(sources, isNot(contains('customerInfo.toString()')));
  });

  test('an enabled logger still redacts credential fields', () {
    final lines = <String>[];
    final logger = RedactingDioLogger(write: lines.add, enabled: true);
    logger.record(
      method: 'POST',
      uri: Uri.parse('https://example.test/api/login'),
      statusCode: 200,
      headers: {'Authorization': 'Bearer live-token'},
      body: {'password': 'secret-value', 'email': 'ada@example.test'},
    );
    final logged = lines.join('\n');
    expect(logged, isNot(contains('live-token')));
    expect(logged, isNot(contains('secret-value')));
    expect(logged, contains('ada@example.test'));
    expect(logged, contains('[redacted]'));
  });
}
