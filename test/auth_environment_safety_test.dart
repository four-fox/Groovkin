import 'dart:convert';
import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide FormData;
import 'package:get_storage/get_storage.dart';
import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/View/authView/autController.dart';
import 'package:groovkin/auth/auth_platform.dart';
import 'package:groovkin/config/groovkin_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _RecordingAdapter adapter;
  late HttpClientAdapter previousTransport;
  late _AuthProbe probe;

  setUpAll(() async {
    HttpOverrides.global = _NoNetwork();
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return Directory.systemTemp.createTempSync('groovkin-auth-safety').path;
      }
      return null;
    });
    await GetStorage.init();
  });

  setUp(() {
    Get.testMode = true;
    API.silenceToastsForTests = true;
    AuthEnvironmentGuard.recordAttempts = true;
    previousTransport = API().dio.httpClientAdapter;
    adapter = _RecordingAdapter(400);
    API().dio.httpClientAdapter = adapter;
    probe = _AuthProbe();
    AuthPlatform.current = probe.platform;
    API().sp.remove('socialType');
  });

  tearDown(() {
    API.silenceToastsForTests = false;
    API().dio.httpClientAdapter = previousTransport;
    AuthPlatform.resetForTests();
    AuthEnvironmentGuard.resetForTests();
    GroovkinEnvironment.resetForTests();
    Get.reset();
  });

  for (final name in ['staging', 'mock']) {
    test('$name email login never puts a Firebase token in credentials',
        () async {
      installEnvironment(name);
      final auth = Get.put(AuthController());
      auth.loginEmailController.text = 'person@example.com';
      auth.loginPasswordController.text = 'unit-password';

      await auth.login();

      expect(adapter.bodies.any(containsDeviceToken), isFalse);
      if (name == 'mock') {
        expect(adapter.uris, isEmpty);
      } else {
        expect(adapter.uris, hasLength(1));
        expect(adapter.uris.single.host, '10.0.2.2');
        expect(adapter.uris.single.host, isNot('groovkin.gologonow.app'));
      }
    });

    test('$name signup does not request a Firebase device token', () async {
      installEnvironment(name);
      adapter.statusCode = 400;
      final auth = Get.put(AuthController());
      auth.emailController.text = 'person@example.com';
      auth.passwordController.text = 'unit-password';

      await auth.sigUp(null);

      expect(adapter.bodies.any(containsDeviceToken), isFalse);
      if (name == 'mock') {
        expect(adapter.uris, isEmpty);
      } else {
        expect(adapter.uris.single.host, '10.0.2.2');
      }
    });

    test('$name logout does not invoke FirebaseAuth or Google sign-out',
        () async {
      installEnvironment(name);
      API().sp.write('socialType', 'google');
      final auth = Get.put(AuthController());

      await auth.signOutLinkedProviders();
      await auth.logoutFromSettings();

      expect(probe.googleSignOuts, 0);
      expect(probe.firebaseSignOuts, 0);
      expect(
        AuthEnvironmentGuard.attempts,
        contains('blocked:firebaseSignOut'),
      );
      if (name == 'mock') {
        expect(adapter.uris, isEmpty);
      }
    });

    testWidgets('$name Google, Facebook, and Apple return before SDK entry',
        (tester) async {
      await pumpShell(tester);
      installEnvironment(name);
      final auth = Get.put(AuthController());

      await auth.googleSignIn();
      await auth.loginWithFacebook();
      await auth.appleSignIn();
      await flushToasts(tester);

      expect(probe.googleEntries, 0);
      expect(probe.facebookEntries, 0);
      expect(probe.appleEntries, 0);
      expect(
        AuthEnvironmentGuard.attempts,
        containsAll(['blocked:google', 'blocked:facebook', 'blocked:apple']),
      );
    });
  }

  test('production login does not send a token before authentication',
      () async {
    installEnvironment('production');
    final auth = Get.put(AuthController());
    auth.loginEmailController.text = 'person@example.com';
    auth.loginPasswordController.text = 'unit-password';

    await auth.login();

    expect(adapter.uris, hasLength(1));
    expect(adapter.uris.single.host, 'groovkin.gologonow.app');
    expect(containsDeviceToken(adapter.bodies.single), isFalse);
  });

  test('production signup does not send a token before authentication',
      () async {
    installEnvironment('production');
    adapter.statusCode = 400;
    final auth = Get.put(AuthController());
    auth.emailController.text = 'person@example.com';
    auth.passwordController.text = 'unit-password';

    await auth.sigUp(null);

    expect(containsDeviceToken(adapter.bodies.single), isFalse);
    expect(adapter.uris.single.host, 'groovkin.gologonow.app');
  });

  test('production Google logout still reaches FirebaseAuth and Google',
      () async {
    installEnvironment('production');
    API().sp.write('socialType', 'google');
    final auth = Get.put(AuthController());

    await auth.signOutLinkedProviders();

    expect(probe.googleSignOuts, 1);
    expect(probe.firebaseSignOuts, 1);
    expect(
      AuthEnvironmentGuard.attempts,
      contains('allowed:firebaseSignOut'),
    );
  });

  test('production email logout does not call FirebaseAuth', () async {
    installEnvironment('production');
    final auth = Get.put(AuthController());

    await auth.signOutLinkedProviders();

    expect(probe.googleSignOuts, 0);
    expect(probe.firebaseSignOuts, 0);
    expect(
      AuthEnvironmentGuard.attempts,
      isNot(contains('allowed:firebaseSignOut')),
    );
  });

  testWidgets('production social providers still reach their SDK boundary',
      (tester) async {
    await pumpShell(tester);
    installEnvironment('production');
    final auth = Get.put(AuthController());

    await auth.googleSignIn();
    await auth.loginWithFacebook();
    await auth.appleSignIn();
    await flushToasts(tester);

    expect(probe.googleEntries, 1);
    expect(probe.facebookEntries, 1);
    expect(probe.appleEntries, 1);
    expect(
      AuthEnvironmentGuard.attempts,
      containsAll(['allowed:google', 'allowed:facebook', 'allowed:apple']),
    );
  });
}

void installEnvironment(String name) {
  final environment = switch (name) {
    'mock' => GroovkinEnvironment.resolve(
        releaseMode: false,
        environmentName: 'mock',
      ),
    'production' => GroovkinEnvironment.resolve(
        releaseMode: true,
        environmentName: 'production',
      ),
    _ => GroovkinEnvironment.resolve(
        releaseMode: false,
        environmentName: 'staging',
        stagingApiBase: 'http://10.0.2.2:8000/api/',
      ),
  };
  GroovkinEnvironment.install(environment);
}

Future<void> pumpShell(WidgetTester tester) {
  return tester.pumpWidget(
    GetMaterialApp(
      builder: BotToastInit(),
      navigatorObservers: [BotToastNavigatorObserver()],
      home: const Scaffold(body: SizedBox.shrink()),
    ),
  );
}

Future<void> flushToasts(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  BotToast.cleanAll();
  await tester.pump();
}

bool containsDeviceToken(Object? data) {
  if (data is Map) return data.containsKey('device_token');
  if (data is String && data.isNotEmpty) {
    final decoded = jsonDecode(data);
    if (decoded is Map) return decoded.containsKey('device_token');
  }
  if (data is FormData) {
    return data.fields.any((field) => field.key == 'device_token');
  }
  return false;
}

class _AuthProbe {
  int googleEntries = 0;
  int facebookEntries = 0;
  int appleEntries = 0;
  int googleSignOuts = 0;
  int firebaseSignOuts = 0;

  late final AuthPlatform platform = AuthPlatform(
    onGoogle: () async {
      googleEntries++;
    },
    onFacebook: () async {
      facebookEntries++;
    },
    onApple: () async {
      appleEntries++;
    },
    onGoogleSignOut: () async {
      googleSignOuts++;
    },
    onFirebaseSignOut: () async {
      firebaseSignOuts++;
    },
  );
}

class _NoNetwork extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    throw StateError('This test tried to open a real HTTP client.');
  }
}

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.statusCode);

  int statusCode;
  final uris = <Uri>[];
  final bodies = <Object?>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    uris.add(options.uri);
    bodies.add(options.data);
    return ResponseBody.fromString(
      '{"status":false,"message":"no"}',
      statusCode,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
