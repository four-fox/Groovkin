import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/config/groovkin_environment.dart';

const _sessionSecret = 'session-secret-value';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late HttpClientAdapter previousTransport;

  setUpAll(() async {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return Directory.systemTemp.createTempSync('groovkin-env-api').path;
      }
      return null;
    });
    await GetStorage.init();
  });

  setUp(() {
    API.silenceToastsForTests = true;
    previousTransport = API().dio.httpClientAdapter;
    API().sp.write('token', _sessionSecret);
    GroovkinEnvironment.install(
      GroovkinEnvironment.resolve(
        releaseMode: false,
        environmentName: 'staging',
        stagingApiBase: 'http://10.0.2.2:8000/api/',
        stagingSocketOrigin: 'http://10.0.2.2:3000',
      ),
    );
  });

  tearDown(() {
    API.silenceToastsForTests = false;
    API().dio.httpClientAdapter = previousTransport;
    API.imageTransportForTests = null;
    GroovkinEnvironment.resetForTests();
  });

  test('a relative staging request stays on the configured origin', () async {
    final adapter = _ScriptedAdapter(200);
    API().dio.httpClientAdapter = adapter;

    final response = await API().getApi(url: 'login', isLoader: false);

    expect(response.statusCode, 200);
    expect(adapter.uris, hasLength(1));
    expect(adapter.uris.single.host, '10.0.2.2');
    expect(adapter.uris.single.port, 8000);
    expect(adapter.uris.single.scheme, 'http');
    expect(adapter.followRedirects.single, isFalse);
    expect(adapter.authorizations.single, 'Bearer $_sessionSecret');
    expect(response.data.toString(), isNot(contains(_sessionSecret)));
  });

  test('absolute fullUrl requests outside the staging origin are blocked',
      () async {
    final adapter = _ScriptedAdapter(200);
    API().dio.httpClientAdapter = adapter;
    const targets = [
      'https://groovkin.gologonow.app/api/login',
      'https://GROOVKIN.GOLOGONOW.APP/api/login',
      'https://www.groovkin.gologonow.app/api/login',
      'https://user:secret@groovkin.gologonow.app/api/login',
      'https://example.com/api/login',
      'http://10.0.2.2:8001/api/login',
      'http://10.0.2.2:3000/api/login',
      'https://10.0.2.2:8000/api/login',
    ];

    for (final target in targets) {
      final response = await API().getApi(
        url: 'login',
        fullUrl: target,
        isLoader: false,
      );
      expect(response.statusCode, 0, reason: target);
      expect(response.data['error_code'], 'ENVIRONMENT_BLOCKED', reason: target);
      expect(response.data.toString(), isNot(contains(_sessionSecret)));
    }
    expect(adapter.uris, isEmpty);

    final posted = await API().postApi(
      {'email': 'person@example.com'},
      'login',
      fullUrl: 'https://example.com/api/login',
      showProgress: false,
    );
    final removed = await API().delete(
      {},
      'login',
      fullUrl: 'https://maps.googleapis.com/maps',
      showProgress: false,
    );
    expect(posted.statusCode, 0);
    expect(removed.statusCode, 0);
    expect(adapter.uris, isEmpty);
  });

  test('a staging redirect to another host is not followed', () async {
    final adapter = _ScriptedAdapter(
      302,
      location: 'https://groovkin.gologonow.app/api/login',
    );
    API().dio.httpClientAdapter = adapter;

    final response = await API().getApi(url: 'login', isLoader: false);

    expect(response.statusCode, 0);
    expect(response.data['error_code'], 'ENVIRONMENT_BLOCKED');
    expect(adapter.uris, hasLength(1));
    expect(adapter.uris.single.host, '10.0.2.2');
    expect(adapter.uris.single.port, 8000);
    expect(response.data.toString(), isNot(contains(_sessionSecret)));
    expect(adapter.authorizations.single, 'Bearer $_sessionSecret');
  });

  test('a staging POST redirect is blocked before another host is opened',
      () async {
    final adapter = _ScriptedAdapter(
      302,
      location: 'https://example.com/capture',
    );
    API().dio.httpClientAdapter = adapter;

    final response = await API().postApi(
      {'name': 'stage'},
      'events',
      showProgress: false,
    );

    expect(response.statusCode, 0);
    expect(response.data['error_code'], 'ENVIRONMENT_BLOCKED');
    expect(adapter.uris.single.host, '10.0.2.2');
    expect(response.data.toString(), isNot(contains(_sessionSecret)));
  });

  test('an image upload cannot leave the staging origin', () async {
    final adapter = _ScriptedAdapter(
      302,
      location: 'https://groovkin.gologonow.app/upload',
    );
    API.imageTransportForTests = adapter;

    final response = await API().imagePostApi(
      <String, dynamic>{'banner': 'local'},
      'upload-banner',
      showProgress: false,
    );

    expect(response.statusCode, 0);
    expect(response.data['error_code'], 'ENVIRONMENT_BLOCKED');
    expect(adapter.uris.single.host, '10.0.2.2');
    expect(adapter.uris.single.port, 8000);
    expect(adapter.followRedirects.single, isFalse);
    expect(response.data.toString(), isNot(contains(_sessionSecret)));
  });

  test('mock mode rejects API calls before a client is used', () async {
    GroovkinEnvironment.install(
      GroovkinEnvironment.resolve(
        releaseMode: false,
        environmentName: 'mock',
      ),
    );
    final adapter = _ScriptedAdapter(200);
    API().dio.httpClientAdapter = adapter;

    final response = await API().getApi(
      url: 'login',
      fullUrl: 'https://groovkin.gologonow.app/api/login',
      isLoader: false,
    );
    final posted = await API().postApi({}, 'login', showProgress: false);
    final uploaded = await API().imagePostApi({}, 'upload', showProgress: false);

    expect(response.statusCode, 0);
    expect(posted.statusCode, 0);
    expect(uploaded.statusCode, 0);
    expect(response.data['error_code'], 'ENVIRONMENT_BLOCKED');
    expect(adapter.uris, isEmpty);
  });
}

class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this._status, {this.location});

  final int _status;
  final String? location;
  final uris = <Uri>[];
  final followRedirects = <bool>[];
  final authorizations = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    uris.add(options.uri);
    followRedirects.add(options.followRedirects);
    authorizations.add('${options.headers['Authorization']}');
    return ResponseBody.fromString(
      _status == 200 ? '{"status":true}' : '',
      _status,
      headers: {
        Headers.contentTypeHeader: [
          _status == 200 ? 'application/json' : 'text/plain',
        ],
        if (location != null) 'location': [location!],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
