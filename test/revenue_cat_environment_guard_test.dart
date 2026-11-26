import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:groovkin/View/authView/autController.dart';
import 'package:groovkin/analytics/organizer_analytics_models.dart';
import 'package:groovkin/billing/revenue_cat_gate.dart';
import 'package:groovkin/config/groovkin_environment.dart';
import 'package:groovkin/main.dart';
import 'package:groovkin/model/single_ton_data.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    Get.testMode = true;
    RevenueCatGate.resetForTests();
    RevenueCatGate.recordAttempts = true;
    appData.entitlementIsActive = false;
  });

  tearDown(() {
    RevenueCatGate.resetForTests();
    GroovkinEnvironment.resetForTests();
    appData.entitlementIsActive = false;
    Get.reset();
  });

  test('explicit production leaves the store gate open without calling it', () {
    GroovkinEnvironment.install(
      GroovkinEnvironment.resolve(
        releaseMode: true,
        environmentName: 'production',
      ),
    );

    expect(RevenueCatGate.block('configure'), isFalse);
    expect(RevenueCatGate.block('purchase'), isFalse);
    expect(RevenueCatGate.attempts, ['allowed:configure', 'allowed:purchase']);
    expect(
      localSignalGrantsOrganizerAnalytics(revenueCatActive: true),
      isFalse,
    );
  });

  for (final name in ['staging', 'mock']) {
    test('$name login, logout, and session sync do not call RevenueCat',
        () async {
      GroovkinEnvironment.install(_environment(name));
      final auth = Get.put(AuthController());
      appData.entitlementIsActive = true;

      await configureSDK();
      auth.syncStoreAfterLogin();
      await auth.logInWithRevenueCat();
      await auth.restore();
      await checkUserSubscriptionIsActive();
      await auth.initPlatformState();
      await auth.logOutRevenuecat();

      expect(appData.entitlementIsActive, isFalse);
      expect(RevenueCatGate.attempts, isNot(contains('allowed:configure')));
      expect(
        RevenueCatGate.attempts.where((call) => call.startsWith('allowed:')),
        isEmpty,
      );
      expect(
        RevenueCatGate.attempts,
        containsAll([
          'blocked:configure',
          'blocked:logIn',
          'blocked:restore',
          'blocked:getCustomerInfo',
          'blocked:logOut',
        ]),
      );
    });
  }
}

GroovkinEnvironment _environment(String name) {
  if (name == 'mock') {
    return GroovkinEnvironment.resolve(
      releaseMode: false,
      environmentName: 'mock',
    );
  }
  return GroovkinEnvironment.resolve(
    releaseMode: false,
    environmentName: 'staging',
    stagingApiBase: 'http://10.0.2.2:8000/api/',
  );
}
