import 'dart:async';
import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide FormData;
import 'package:get_storage/get_storage.dart';
import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/Routes/app_pages.dart';
import 'package:groovkin/View/authView/autController.dart';
import 'package:groovkin/auth/auth_platform.dart';
import 'package:groovkin/config/groovkin_environment.dart';
import 'package:groovkin/services/socket_io_class.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _ScriptedAdapter adapter;
  late HttpClientAdapter previousTransport;
  late Duration? previousReceiveTimeout;

  setUpAll(() async {
    HttpOverrides.global = _NoNetwork();
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return Directory.systemTemp.createTempSync('groovkin-login').path;
      }
      return null;
    });
    await GetStorage.init();
  });

  setUp(() {
    Get.testMode = true;
    API.silenceToastsForTests = true;
    previousTransport = API().dio.httpClientAdapter;
    previousReceiveTimeout = API().dio.options.receiveTimeout;
    adapter = _ScriptedAdapter();
    API().dio.httpClientAdapter = adapter;
    API().sp.remove('token');
    API().sp.remove('role');
    API().sp.remove('userId');
    installStaging();
  });

  tearDown(() {
    API.silenceToastsForTests = false;
    API().dio.httpClientAdapter = previousTransport;
    API().dio.options.receiveTimeout = previousReceiveTimeout;
    AuthPlatform.resetForTests();
    SocketIoClass.resetForTest();
    GroovkinEnvironment.resetForTests();
    Get.reset();
  });

  testWidgets('staging listener login stores the session and opens home',
      (tester) async {
    await pumpApp(tester);
    adapter.enqueue(statusCode: 200, body: listenerLoginBody());
    final auth = Get.put(AuthController());
    auth.loginEmailController.text = 'listener.stage@example.test';
    auth.loginPasswordController.text = 'unit-password';

    final pending = auth.login();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await pending;

    expect(API().sp.read('token'), 'stage-session');
    expect(API().sp.read('role'), 'User');
    expect(Get.currentRoute, Routes.userBottomNavigationNav);
    expect(auth.loginEmailController.text, isEmpty);
    expect(adapter.uris, hasLength(1));
    expect(adapter.uris.single.toString(), 'http://10.0.2.2:8000/api/login');
    expect(adapter.uris.single.host, isNot('groovkin.gologonow.app'));
    expect(find.byType(LoaderClass), findsNothing);
    SocketIoClass.resetForTest();
    BotToast.cleanAll();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a failed profile refresh does not block listener navigation',
      (tester) async {
    await pumpApp(tester);
    adapter
      ..enqueue(statusCode: 200, body: listenerLoginBody(zip: null))
      ..enqueue(statusCode: 503, body: '{"status":false,"message":"down"}');
    final auth = Get.put(AuthController());

    final pending = auth.login();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await pending;

    expect(Get.currentRoute, Routes.userBottomNavigationNav);
    expect(API().sp.read('token'), 'stage-session');
    expect(adapter.uris.map((uri) => uri.path), [
      '/api/login',
      '/api/user-profile/1',
    ]);
    expect(
      adapter.uris.every((uri) => uri.host == '10.0.2.2'),
      isTrue,
    );
    expect(find.byType(LoaderClass), findsNothing);
    SocketIoClass.resetForTest();
    BotToast.cleanAll();
    await tester.pump(const Duration(seconds: 1));
  });

  test('HTTP 401 does not create a session', () async {
    adapter.enqueue(
      statusCode: 401,
      body: '{"status":false,"message":"Incorrect email or password"}',
    );
    final auth = Get.put(AuthController());
    auth.loginEmailController.text = 'listener.stage@example.test';

    await auth.login();

    expect(API().sp.read('token'), isNull);
    expect(auth.loginEmailController.text, 'listener.stage@example.test');
  });

  test('HTTP 422 does not create a session', () async {
    adapter.enqueue(
      statusCode: 422,
      body: '{"status":false,"message":"Fields are required","data":"email"}',
    );
    final auth = Get.put(AuthController());

    await auth.login();

    expect(API().sp.read('token'), isNull);
  });

  test('a malformed login response does not create a session', () async {
    adapter.enqueue(statusCode: 200, body: '{"status":true}');
    final auth = Get.put(AuthController());
    auth.loginEmailController.text = 'listener.stage@example.test';

    await auth.login();

    expect(API().sp.read('token'), isNull);
    expect(auth.loginEmailController.text, 'listener.stage@example.test');
  });

  test('a receive timeout clears the attempt without a session', () async {
    API().dio.options.receiveTimeout = const Duration(milliseconds: 30);
    adapter.hangBody = true;
    final auth = Get.put(AuthController());

    await auth.login().timeout(const Duration(seconds: 2));

    expect(API().sp.read('token'), isNull);
  });
}

void installStaging() {
  GroovkinEnvironment.install(
    GroovkinEnvironment.resolve(
      releaseMode: false,
      environmentName: 'staging',
      stagingApiBase: 'http://10.0.2.2:8000/api/',
    ),
  );
}

String listenerLoginBody({String? zip = '00000'}) {
  final profile = zip == null
      ? '{"first_name":"Stage","last_name":"Listener"}'
      : '{"first_name":"Stage","last_name":"Listener","zip_code":"$zip","select_state":"NJ"}';
  return '''
{
  "status": true,
  "message": "Logged in successfully",
  "data": {
    "token_type": "Bearer",
    "token": "stage-session",
    "user_details": {
      "id": 1,
      "name": "Stage Listener",
      "email": "listener.stage@example.test",
      "active_role": "user",
      "current_role": "user",
      "signup_platform": "app",
      "is_user_created": 1,
      "is_event_created": 0,
      "is_complete_profile": 1,
      "requires_profile_completion": 0,
      "profile": $profile,
      "roles": [{"name": "user", "guard_name": "web"}]
    }
  }
}
''';
}

Future<void> pumpApp(WidgetTester tester) {
  return tester.pumpWidget(
    GetMaterialApp(
      builder: (context, child) => BotToastInit()(context, child),
      navigatorObservers: [BotToastNavigatorObserver()],
      initialRoute: Routes.loginScreen,
      getPages: [
        GetPage(name: Routes.loginScreen, page: () => const Text('login')),
        GetPage(
          name: Routes.userBottomNavigationNav,
          page: () => const Text('listener-home'),
        ),
        GetPage(
          name: Routes.createProfile,
          page: () => const Text('create-profile'),
        ),
        GetPage(
          name: Routes.surveyLifeStyleScreen,
          page: () => const Text('survey'),
        ),
      ],
    ),
  );
}

class _ScriptedAdapter implements HttpClientAdapter {
  final uris = <Uri>[];
  final _scripts = <_Script>[];
  bool hangBody = false;

  void enqueue({required int statusCode, required String body}) {
    _scripts.add(_Script(statusCode, body));
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    uris.add(options.uri);
    if (hangBody) {
      return ResponseBody(
        Stream<Uint8List>.fromFuture(Completer<Uint8List>().future),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    final script = _scripts.removeAt(0);
    return ResponseBody.fromString(
      script.body,
      script.statusCode,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _Script {
  _Script(this.statusCode, this.body);

  final int statusCode;
  final String body;
}

class _NoNetwork extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    throw StateError('This test tried to open a real HTTP client.');
  }
}
