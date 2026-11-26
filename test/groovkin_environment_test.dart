import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:groovkin/Components/Network/Url.dart';
import 'package:groovkin/analytics/demo/analytics_offline_demo.dart';
import 'package:groovkin/config/groovkin_environment.dart';
import 'package:groovkin/main.dart';

void main() {
  tearDown(GroovkinEnvironment.resetForTests);

  test('a non-release process starts fail-closed before install', () {
    GroovkinEnvironment.resetForTests();

    expect(
      GroovkinEnvironment.current.runtime,
      isNot(GroovkinRuntime.production),
    );
    expect(GroovkinEnvironment.current.networkEnabled, isFalse);
    expect(GroovkinEnvironment.current.allowsFirebase, isFalse);
    expect(GroovkinEnvironment.current.allowsRevenueCat, isFalse);
    expect(GroovkinEnvironment.current.allowsSockets, isFalse);
    expect(
      GroovkinEnvironment.current.apiBaseUrl,
      isNot(contains('gologonow')),
    );
  });

  test('an empty environment in a debug build is blocked', () {
    final startup = GroovkinEnvironment.installResolved(releaseMode: false);

    expect(startup.blocked, isTrue);
    expect(startup.blockMessage, contains('GROOVKIN_ENV'));
    expect(
      GroovkinEnvironment.current.runtime,
      isNot(GroovkinRuntime.production),
    );
    expect(GroovkinEnvironment.current.networkEnabled, isFalse);
    expect(
      () => GroovkinEnvironment.resolve(releaseMode: false),
      throwsA(isA<GroovkinEnvironmentException>()),
    );
  });

  test('an empty environment in a profile build is blocked', () {
    // Profile binaries report kReleaseMode == false, same as debug.
    final startup = GroovkinEnvironment.installResolved(releaseMode: false);

    expect(startup.blocked, isTrue);
    expect(
      GroovkinEnvironment.current.allowsFirebase,
      isFalse,
    );
    expect(GroovkinEnvironment.current.allowsRevenueCat, isFalse);
    expect(GroovkinEnvironment.current.allowsSockets, isFalse);
    expect(GroovkinEnvironment.current.allowsSpotify, isFalse);
    expect(GroovkinEnvironment.current.allowsProductionMail, isFalse);
    expect(
      Url().baseUrl,
      isNot(GroovkinEnvironment.productionApiBase),
    );
    expect(
      Url().socketUrl,
      isNot(GroovkinEnvironment.productionSocketOrigin),
    );
  });

  test('an empty environment in a release build stays on production', () {
    final release = GroovkinEnvironment.resolve(releaseMode: true);

    expect(release.runtime, GroovkinRuntime.production);
    expect(release.releaseBuild, isTrue);
    expect(release.apiBaseUrl, GroovkinEnvironment.productionApiBase);
    expect(release.socketOrigin, GroovkinEnvironment.productionSocketOrigin);
    expect(release.imageBaseUrl, GroovkinEnvironment.productionImageBase);
    expect(release.allowsFirebase, isTrue);
    expect(release.allowsRevenueCat, isTrue);
    expect(release.allowsSpotify, isTrue);
    expect(release.allowsSockets, isTrue);
    expect(release.allowsProductionMail, isTrue);
  });

  test('explicit production is production in debug and release', () {
    final debug = GroovkinEnvironment.resolve(
      releaseMode: false,
      environmentName: 'production',
    );
    final release = GroovkinEnvironment.resolve(
      releaseMode: true,
      environmentName: ' production ',
    );

    expect(debug.runtime, GroovkinRuntime.production);
    expect(debug.releaseBuild, isFalse);
    expect(debug.apiBaseUrl, GroovkinEnvironment.productionApiBase);
    expect(debug.allowsRevenueCat, isTrue);
    expect(release.runtime, GroovkinRuntime.production);
    expect(release.releaseBuild, isTrue);
    expect(release.socketOrigin, GroovkinEnvironment.productionSocketOrigin);
  });

  test('explicit mock disables API networking and production SDKs', () {
    final mock = GroovkinEnvironment.resolve(
      releaseMode: false,
      environmentName: 'mock',
    );
    GroovkinEnvironment.install(mock);

    expect(mock.networkEnabled, isFalse);
    expect(mock.allowsFirebase, isFalse);
    expect(mock.allowsRevenueCat, isFalse);
    expect(mock.allowsSpotify, isFalse);
    expect(mock.allowsSockets, isFalse);
    expect(mock.allowsProductionMail, isFalse);
    expect(mock.allowsRequest('https://groovkin.gologonow.app/api/login'), isFalse);
    expect(mock.allowsRequest('http://10.0.2.2:8000/api/login'), isFalse);
    expect(mock.allowsSocket('http://10.0.2.2:8000'), isFalse);
    expect(Url().baseUrl, isNot(GroovkinEnvironment.productionApiBase));
    expect(GroovkinEnvironment.current.allowsRequest(Url().baseUrl), isFalse);
  });

  test('staging without a usable API URL is blocked', () {
    expect(
      () => GroovkinEnvironment.resolve(
        releaseMode: false,
        environmentName: 'staging',
      ),
      throwsA(isA<GroovkinEnvironmentException>()),
    );
    expect(
      () => GroovkinEnvironment.resolve(
        releaseMode: false,
        environmentName: 'staging',
        stagingApiBase: '10.0.2.2:8000/api',
      ),
      throwsA(isA<GroovkinEnvironmentException>()),
    );
    expect(
      () => GroovkinEnvironment.resolve(
        releaseMode: false,
        environmentName: 'staging',
        stagingApiBase: 'ftp://10.0.2.2/api/',
      ),
      throwsA(isA<GroovkinEnvironmentException>()),
    );
  });

  test('staging cannot use a production API or socket host', () {
    const productionForms = [
      'https://groovkin.gologonow.app/api/',
      'https://GROOVKIN.GOLOGONOW.APP/api/',
      'https://www.groovkin.gologonow.app/api/',
      'https://api.groovkin.gologonow.app/api/',
      'https://user:secret@groovkin.gologonow.app/api/',
    ];
    for (final base in productionForms) {
      expect(
        () => GroovkinEnvironment.resolve(
          releaseMode: false,
          environmentName: 'staging',
          stagingApiBase: base,
        ),
        throwsA(isA<GroovkinEnvironmentException>()),
        reason: base,
      );
    }
    expect(
      () => GroovkinEnvironment.resolve(
        releaseMode: false,
        environmentName: 'staging',
        stagingApiBase: 'http://10.0.2.2:8000/api/',
        stagingSocketOrigin: 'https://WWW.groovkin.gologonow.app',
      ),
      throwsA(isA<GroovkinEnvironmentException>()),
    );
  });

  test('an unknown environment is blocked and does not install production', () {
    final startup = GroovkinEnvironment.installResolved(
      releaseMode: false,
      environmentName: 'lab',
    );

    expect(startup.blocked, isTrue);
    expect(
      GroovkinEnvironment.current.runtime,
      isNot(GroovkinRuntime.production),
    );
    expect(GroovkinEnvironment.current.allowsFirebase, isFalse);
    expect(GroovkinEnvironment.current.allowsRevenueCat, isFalse);
    expect(GroovkinEnvironment.current.allowsSockets, isFalse);
    expect(GroovkinEnvironment.current.networkEnabled, isFalse);
    expect(
      GroovkinEnvironment.current.apiBaseUrl,
      isNot(GroovkinEnvironment.productionApiBase),
    );
  });

  test('staging allows only its API origin, not the socket origin', () {
    final staging = GroovkinEnvironment.resolve(
      releaseMode: false,
      environmentName: 'staging',
      stagingApiBase: 'http://10.0.2.2:8000/api/',
      stagingSocketOrigin: 'http://10.0.2.2:3000',
    );

    expect(staging.apiBaseUrl, 'http://10.0.2.2:8000/api/');
    expect(staging.socketOrigin, 'http://10.0.2.2:3000');
    expect(staging.allowsFirebase, isFalse);
    expect(staging.allowsRevenueCat, isFalse);
    expect(staging.allowsSpotify, isFalse);
    expect(staging.allowsProductionMail, isFalse);
    expect(staging.allowsSockets, isTrue);
    expect(staging.allowsRequest('http://10.0.2.2:8000/api/login'), isTrue);
    expect(
      staging.allowsRequest('HTTP://10.0.2.2:8000/api/login'),
      isTrue,
    );
    expect(staging.allowsRequest('http://10.0.2.2:8001/api/login'), isFalse);
    expect(staging.allowsRequest('https://10.0.2.2:8000/api/login'), isFalse);
    expect(staging.allowsRequest('http://10.0.2.2:3000/socket.io/'), isFalse);
    expect(staging.allowsRequest('https://example.com/api/login'), isFalse);
    expect(
      staging.allowsRequest('https://groovkin.gologonow.app/api/login'),
      isFalse,
    );
    expect(
      staging.allowsRequest('https://Groovkin.GoLogoNow.app/api/login'),
      isFalse,
    );
    expect(staging.allowsSocket('http://10.0.2.2:3000'), isTrue);
    expect(staging.allowsSocket('http://10.0.2.2:8000'), isFalse);
    expect(
      staging.allowsSocket('https://groovkin.gologonow.app'),
      isFalse,
    );
    expect(
      staging.allowsCompletedExchange(
        statusCode: 302,
        redirectLocations: ['https://groovkin.gologonow.app/api/login'],
      ),
      isFalse,
    );
    expect(
      staging.allowsCompletedExchange(statusCode: 200),
      isTrue,
    );
  });

  testWidgets('the blocked screen explains the missing environment',
      (tester) async {
    await tester.pumpWidget(const ConfigurationBlockedApp(
      message: 'Debug and profile builds require GROOVKIN_ENV.',
    ));

    expect(find.text('Groovkin configuration blocked'), findsOneWidget);
    expect(find.textContaining('GROOVKIN_ENV'), findsWidgets);
    expect(find.textContaining('gologonow.app'), findsNothing);
  });

  test('the offline analytics demo stays independent', () async {
    final source = File('lib/main_analytics_demo.dart').readAsStringSync();
    expect(source, isNot(contains('GroovkinEnvironment')));
    expect(source, isNot(contains('gologonow')));

    final gateway = AnalyticsOfflineGateway(
      scenario: AnalyticsDemoScenario.basicFree,
      enabled: true,
    );
    final access = await gateway.fetchAccess();
    expect(access.value!.canAccessBasic, isTrue);
    expect(access.value!.canAccessPremium, isFalse);
  });
}
