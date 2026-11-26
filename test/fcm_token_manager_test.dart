import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovkin/config/groovkin_environment.dart';
import 'package:groovkin/firebase/fcm_token_manager.dart';

void main() {
  group('FCM token lifecycle', () {
    late _FakeTokenSource source;
    late _FakeDeviceTokenApi api;
    AuthSessionSnapshot? session;
    late FcmTokenManager manager;

    setUp(() {
      source = _FakeTokenSource(token: 'fcm-current');
      api = _FakeDeviceTokenApi();
      session = const AuthSessionSnapshot(
        userId: 'account-a',
        accessToken: 'session-a',
      );
      manager = FcmTokenManager(
        api: api,
        tokenSource: source,
        sessionReader: () => session,
      );
    });

    tearDown(() => manager.dispose());

    test('registers the initial token only after authentication', () async {
      await manager.onAuthenticated();

      expect(api.registrations, hasLength(1));
      expect(api.registrations.single.session.userId, 'account-a');
      expect(api.registrations.single.session.accessToken, 'session-a');
      expect(api.registrations.single.token, 'fcm-current');
    });

    test('token refresh updates the backend with the current session',
        () async {
      await manager.start();
      source.refreshes.add('fcm-refreshed');
      await pumpEventQueue();

      expect(api.registrations.last.token, 'fcm-refreshed');
      expect(api.registrations.last.session.accessToken, 'session-a');
    });

    test('account switching releases the old binding then claims the new one',
        () async {
      await manager.start();
      session = const AuthSessionSnapshot(
        userId: 'account-b',
        accessToken: 'session-b',
      );

      await manager.onAuthenticated();

      expect(api.deletions, hasLength(1));
      expect(api.deletions.single.session.userId, 'account-a');
      expect(api.deletions.single.session.accessToken, 'session-a');
      expect(api.registrations.last.session.userId, 'account-b');
      expect(api.registrations.last.session.accessToken, 'session-b');
    });

    test('logout is bounded offline and deletes the local Firebase token',
        () async {
      await manager.start();
      api.hangDeletion = true;

      await manager.beforeLogout(
        networkTimeout: const Duration(milliseconds: 10),
      );

      expect(source.deleteCalls, 1);
      expect(api.deletions.single.session.accessToken, 'session-a');
    });

    test('stalled registration is bounded and can be retried', () async {
      manager = FcmTokenManager(
        api: api,
        tokenSource: source,
        sessionReader: () => session,
        operationTimeout: const Duration(milliseconds: 10),
      );
      api.hangRegistration = true;
      await manager.start();
      expect(api.registrations, hasLength(1));

      api.hangRegistration = false;
      await manager.syncAuthenticatedSession();

      expect(api.registrations, hasLength(2));
      expect(api.registrations.last.session.accessToken, 'session-a');
    });

    test('permission denial does not read or register a token', () async {
      source.allowed = false;

      await manager.start();

      expect(source.tokenReads, 0);
      expect(api.registrations, isEmpty);
    });

    test('a replaced session is never used after token resolution', () async {
      final tokenGate = Completer<String?>();
      source.tokenFuture = tokenGate.future;
      final pending = manager.start();
      await pumpEventQueue();
      session = const AuthSessionSnapshot(
        userId: 'account-b',
        accessToken: 'session-b',
      );
      tokenGate.complete('fcm-after-switch');

      await pending;

      expect(api.registrations, hasLength(1));
      expect(api.registrations.single.session.accessToken, 'session-b');
      expect(
        api.registrations
            .any((call) => call.session.accessToken == 'session-a'),
        isFalse,
      );
    });

    test('session revocation prevents refresh from using expired credentials',
        () async {
      await manager.start();
      session = null;
      manager.onSessionRevoked();
      source.refreshes.add('fcm-after-expiry');
      await pumpEventQueue();

      expect(api.registrations, hasLength(1));
      expect(source.deleteCalls, 1);
    });
  });

  test('Laravel client uses the secured JSON PUT and DELETE contract',
      () async {
    GroovkinEnvironment.install(
      GroovkinEnvironment.resolve(
        releaseMode: true,
        environmentName: 'production',
      ),
    );
    final adapter = _ContractAdapter();
    final api = LaravelDeviceTokenApi(
      dio: Dio()..httpClientAdapter = adapter,
    );
    const session = AuthSessionSnapshot(
      userId: 'account-a',
      accessToken: 'captured-session',
    );

    expect(await api.register(session, 'fcm-contract-token'), isTrue);
    expect(await api.unregister(session, 'fcm-contract-token'), isTrue);

    expect(
        adapter.requests.map((request) => request.method), ['PUT', 'DELETE']);
    expect(
      adapter.requests.every(
        (request) => request.uri.path == '/api/notifications/device-token',
      ),
      isTrue,
    );
    expect(
      adapter.requests.every(
        (request) =>
            request.headers['Authorization'] == 'Bearer captured-session',
      ),
      isTrue,
    );
    expect(
      adapter.requests.every(
        (request) =>
            (request.data as Map<String, dynamic>)['device_token'] ==
            'fcm-contract-token',
      ),
      isTrue,
    );
    GroovkinEnvironment.resetForTests();
  });
}

class _TokenCall {
  const _TokenCall(this.session, this.token);

  final AuthSessionSnapshot session;
  final String token;
}

class _FakeDeviceTokenApi implements DeviceTokenApi {
  final registrations = <_TokenCall>[];
  final deletions = <_TokenCall>[];
  bool registerResult = true;
  bool deleteResult = true;
  bool hangRegistration = false;
  bool hangDeletion = false;

  @override
  Future<bool> register(
    AuthSessionSnapshot session,
    String deviceToken,
  ) async {
    registrations.add(_TokenCall(session, deviceToken));
    if (hangRegistration) return Completer<bool>().future;
    return registerResult;
  }

  @override
  Future<bool> unregister(
    AuthSessionSnapshot session,
    String deviceToken,
  ) {
    deletions.add(_TokenCall(session, deviceToken));
    if (hangDeletion) return Completer<bool>().future;
    return Future<bool>.value(deleteResult);
  }
}

class _FakeTokenSource implements FcmTokenSource {
  _FakeTokenSource({required this.token});

  final String token;
  final refreshes = StreamController<String>.broadcast();
  bool allowed = true;
  int tokenReads = 0;
  int deleteCalls = 0;
  Future<String?>? tokenFuture;

  @override
  Stream<String> get tokenRefreshes => refreshes.stream;

  @override
  Future<void> deleteToken() async {
    deleteCalls++;
  }

  @override
  Future<String?> getToken() {
    tokenReads++;
    return tokenFuture ?? Future<String?>.value(token);
  }

  @override
  Future<bool> permissionGranted() async => allowed;
}

class _ContractAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      '{"status":true,"data":null,"message":"ok"}',
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
