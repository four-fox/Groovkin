import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/View/authView/autController.dart';
import 'package:groovkin/billing/revenue_cat_gate.dart';
import 'package:groovkin/config/groovkin_environment.dart';
import 'package:groovkin/payment/payment_controller.dart';
import 'package:groovkin/payment/payment_models.dart';
import 'package:groovkin/payment/payment_repository.dart';
import 'package:groovkin/payment/stripe_config_service.dart';
import 'package:groovkin/payment/stripe_connect_controller.dart';
import 'package:groovkin/payment/stripe_connect_models.dart';
import 'package:groovkin/payment/stripe_safety.dart';
import 'package:groovkin/payment/stripe_sdk.dart';

const _testKey = 'pk_test_unit_only';
const _liveKey = 'pk_live_unit_only';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RecordingStripeSdk sdk;
  late HttpClientAdapter previousTransport;

  setUpAll(() async {
    HttpOverrides.global = _NoNetwork();
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return Directory.systemTemp.createTempSync('groovkin-stripe-safety').path;
      }
      return null;
    });
    await GetStorage.init();
  });

  setUp(() {
    Get.testMode = true;
    API.silenceToastsForTests = true;
    previousTransport = API().dio.httpClientAdapter;
    sdk = RecordingStripeSdk();
    StripeSdk.replaceForTests(sdk);
  });

  tearDown(() {
    expectStripeUnconfigured();
    API.silenceToastsForTests = false;
    API().dio.httpClientAdapter = previousTransport;
    StripeSdk.resetForTests();
    GroovkinEnvironment.resetForTests();
    RevenueCatGate.resetForTests();
    Get.reset();
  });

  test('staging and mock reject Stripe configuration before the SDK', () async {
    final service = StripeConfigService();
    for (final name in ['staging', 'mock']) {
      installEnvironment(name);
      sdk.calls.clear();
      for (final key in [_testKey, _liveKey, '']) {
        expect(
          () => service.configureStripe(publishableKey: key),
          throwsA(
            isA<StripeConfigException>().having(
              (error) => error.message,
              'message',
              StripeSafety.unavailableMessage,
            ),
          ),
          reason: '$name $key',
        );
      }
      expect(sdk.calls, isEmpty, reason: name);
    }
  });

  test('a live key is rejected in non-production before SDK initialization',
      () async {
    installEnvironment('staging');
    await expectLater(
      StripeConfigService().configureStripe(publishableKey: _liveKey),
      throwsA(isA<StripeConfigException>()),
    );
    expect(sdk.calls, isEmpty);
    expectStripeUnconfigured();
  });

  test('production still configures test and live keys through the SDK boundary',
      () async {
    installEnvironment('production');
    final service = StripeConfigService();

    await service.configureStripe(publishableKey: _testKey);
    await service.configureStripe(publishableKey: _liveKey);

    expect(sdk.calls, ['applySettings', 'applySettings']);
    expect(sdk.lastKey, _liveKey);
    expectStripeUnconfigured();

    sdk.calls.clear();
    expect(
      () => service.configureStripe(publishableKey: 'not-a-key'),
      throwsA(
        isA<StripeConfigException>().having(
          (error) => error.message,
          'message',
          contains('Publishable key'),
        ),
      ),
    );
    expect(sdk.calls, isEmpty);
  });

  for (final name in ['staging', 'mock']) {
    testWidgets('$name cannot init or present a PaymentSheet', (tester) async {
      await pumpShell(tester);
      installEnvironment(name);
      final payments = RecordingPayments();
      final controller = PaymentController(repository: payments);

      expect(await controller.addPaymentMethod(), isFalse);
      await controller.acceptEvent(11, paymentMethodId: 'pm_unit');
      controller.onClose();
      await flushToasts(tester);

      expect(payments.calls, isEmpty);
      expect(sdk.calls, isEmpty);
      expect(controller.errorMessage, StripeSafety.unavailableMessage);
    });

    testWidgets('$name blocks both handleNextAction paths', (tester) async {
      await pumpShell(tester);
      installEnvironment(name);
      final payments = RecordingPayments();
      final controller = PaymentController(repository: payments);

      await controller.resumeAuthentication(4);
      await controller.resumeCancellationPayment(8);
      controller.onClose();
      await flushToasts(tester);

      expect(payments.calls, isEmpty);
      expect(sdk.calls, isNot(contains('handleNextAction')));
      expect(sdk.calls, isEmpty);
      expect(controller.errorMessage, StripeSafety.unavailableMessage);
    });

    test('$name resetCustomer skips the SDK', () async {
      installEnvironment(name);
      await StripeConfigService().resetCustomer();
      expect(sdk.calls, isEmpty);
    });

    test('$name logout cleanup skips Stripe resetCustomer', () async {
      installEnvironment(name);
      final recording = _RecordingAdapter(200);
      API().dio.httpClientAdapter = recording;
      final auth = Get.put(AuthController());

      await auth.logout();

      if (name == 'staging') {
        expect(recording.hits, 1);
      } else {
        expect(recording.hits, 0);
      }
      expect(sdk.calls, isNot(contains('resetCustomer')));
    });

    testWidgets('$name blocks Stripe Connect onboarding before launch',
        (tester) async {
      await pumpShell(tester);
      installEnvironment(name);
      final payments = RecordingPayments();
      final opened = <Uri>[];
      final connect = StripeConnectController(
        repository: payments,
        openUrl: (uri) async {
          opened.add(uri);
          return true;
        },
      );

      expect(await connect.launchConnectOnboarding(), isFalse);
      await flushToasts(tester);

      expect(payments.calls, isEmpty);
      expect(opened, isEmpty);
      expect(connect.errorMessage, StripeSafety.unavailableMessage);
    });
  }

  testWidgets('production still initializes and presents PaymentSheet',
      (tester) async {
    await pumpShell(tester);
    installEnvironment('production');
    API().sp.write('token', 'unit-session');
    final payments = RecordingPayments();
    final controller = PaymentController(repository: payments);

    expect(await controller.addPaymentMethod(), isTrue);
    await controller.acceptEvent(11, paymentMethodId: 'pm_unit');
    controller.onClose();
    await flushToasts(tester);

    expect(payments.calls, contains('createSetupIntent'));
    expect(payments.calls, contains('acceptEvent'));
    expect(
      sdk.calls.where((call) => call == 'initPaymentSheet').length,
      2,
    );
    expect(
      sdk.calls.where((call) => call == 'presentPaymentSheet').length,
      2,
    );
    expectStripeUnconfigured();
  });

  testWidgets('production still reaches both handleNextAction paths',
      (tester) async {
    await pumpShell(tester);
    installEnvironment('production');
    final payments = RecordingPayments();
    final controller = PaymentController(repository: payments);

    await controller.resumeAuthentication(4);
    await controller.resumeCancellationPayment(8);
    controller.onClose();
    await flushToasts(tester);

    expect(payments.calls, containsAll([
      'resumeAuthentication',
      'resumeCancellationPayment',
    ]));
    expect(
      sdk.calls.where((call) => call == 'handleNextAction').length,
      2,
    );
    expectStripeUnconfigured();
  });

  test('production logout still resets the Stripe customer', () async {
    installEnvironment('production');
    final recording = _RecordingAdapter(200);
    API().dio.httpClientAdapter = recording;
    final auth = Get.put(AuthController());

    await auth.logout();

    expect(recording.hits, 1);
    expect(sdk.calls, contains('resetCustomer'));
    expectStripeUnconfigured();
  });

  testWidgets('production Connect opens a normalized Stripe URL only',
      (tester) async {
    await pumpShell(tester);
    installEnvironment('production');
    final opened = <Uri>[];
    Future<StripeConnectController> controllerFor(String url) async {
      return StripeConnectController(
        repository: RecordingPayments(onboardingUrl: url),
        openUrl: (uri) async {
          opened.add(uri);
          return true;
        },
      );
    }

    final allowed = await controllerFor(
      'https://connect.stripe.com./setup/e/acct_unit/secret',
    );
    expect(await allowed.launchConnectOnboarding(), isTrue);
    expect(opened, hasLength(1));
    expect(opened.single.scheme, 'https');
    expect(opened.single.host, 'connect.stripe.com');
    expect(opened.single.userInfo, isEmpty);

    opened.clear();
    final phishing = await controllerFor('https://stripe.com.evil.com/onboard');
    expect(await phishing.launchConnectOnboarding(), isFalse);
    final spoofed = await controllerFor(
      'https://stripe.com@evil.com/onboard',
    );
    expect(await spoofed.launchConnectOnboarding(), isFalse);
    await flushToasts(tester);

    expect(opened, isEmpty);
  });

  test('Stripe host validation rejects phishing and accepts real subdomains',
      () {
    const rejected = <String>[
      'http://connect.stripe.com/x',
      'https://stripe.com.evil.com/onboard',
      'https://evilstripe.com',
      'https://notstripe.com',
      'https://evil.stripe.com.evil.com',
      'https://user:pass@connect.stripe.com/onboard',
      'https://stripe.com@evil.com/onboard',
      'https://stripe.com:443@evil.com/x',
      'https://stripe.com%2Eevil.com/onboard',
      'https://stripe.com%00.evil.com',
      'https://connect.stripe.com%2e.evil.com',
      'https://.stripe.com',
      'https://connect..stripe.com',
      'https://stripe.com.evil.com.stripe.com.evil.com',
      r'https://evil.com\.stripe.com',
      r'https://stripe.com\@evil.com',
    ];
    for (final url in rejected) {
      expect(isValidStripeOnboardingUrl(url), isFalse, reason: url);
      expect(stripeOnboardingUri(url), isNull, reason: url);
    }

    const accepted = <String>[
      'https://connect.stripe.com/setup/e/acct_123/abcdef',
      'https://stripe.com/onboard',
      'https://STRIPE.com/x',
      'https://js.stripe.com',
      'https://checkout.stripe.com/pay',
      'https://foo.bar.stripe.com/a',
      'https://connect.stripe.com.',
      'https://connect.stripe.com/path?email=a@b.com',
      'https://stripe.com:443/onboard',
    ];
    for (final url in accepted) {
      final uri = stripeOnboardingUri(url);
      expect(uri, isNotNull, reason: url);
      expect(uri!.scheme, 'https', reason: url);
      expect(uri.userInfo, isEmpty, reason: url);
      expect(
        uri.host == 'stripe.com' || uri.host.endsWith('.stripe.com'),
        isTrue,
        reason: url,
      );
      expect(uri.host.contains('..'), isFalse, reason: url);
    }
  });

  test('previously fixed environment gates stay closed', () {
    final startup = GroovkinEnvironment.installResolved(releaseMode: false);
    expect(startup.blocked, isTrue);
    expect(
      GroovkinEnvironment.current.runtime,
      isNot(GroovkinRuntime.production),
    );
    expect(GroovkinEnvironment.current.allowsFirebase, isFalse);
    expect(GroovkinEnvironment.current.allowsRevenueCat, isFalse);
    expect(GroovkinEnvironment.current.networkEnabled, isFalse);
    expect(RevenueCatGate.block('configure'), isTrue);

    installEnvironment('staging');
    expect(GroovkinEnvironment.current.allowsFirebase, isFalse);
    expect(GroovkinEnvironment.current.allowsRevenueCat, isFalse);
    expect(
      GroovkinEnvironment.current.allowsRequest(
        'https://groovkin.gologonow.app/api/login',
      ),
      isFalse,
    );
    expect(
      GroovkinEnvironment.current.allowsCompletedExchange(
        statusCode: 302,
        redirectLocations: ['https://groovkin.gologonow.app/api/login'],
      ),
      isFalse,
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

void expectStripeUnconfigured() {
  expect(
    () => Stripe.publishableKey,
    throwsA(
      isA<StripeConfigException>().having(
        (error) => error.message,
        'message',
        'Publishable key is not set',
      ),
    ),
  );
}

Future<void> pumpShell(WidgetTester tester) {
  return tester.pumpWidget(
    GetMaterialApp(
      builder: BotToastInit(),
      navigatorObservers: [BotToastNavigatorObserver()],
      getPages: [
        GetPage(
          name: '/LoginSelection',
          page: () => const Scaffold(body: SizedBox.shrink()),
        ),
      ],
      home: const Scaffold(body: SizedBox.shrink()),
    ),
  );
}

Future<void> flushToasts(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  BotToast.cleanAll();
  await tester.pump();
}

class RecordingStripeSdk implements StripeSdk {
  final calls = <String>[];
  String? lastKey;

  @override
  Future<void> applySettings({
    required String publishableKey,
    required String urlScheme,
  }) async {
    calls.add('applySettings');
    lastKey = publishableKey;
  }

  @override
  Future<void> initPaymentSheet({
    required SetupPaymentSheetParameters parameters,
  }) async {
    calls.add('initPaymentSheet');
  }

  @override
  Future<void> presentPaymentSheet() async {
    calls.add('presentPaymentSheet');
  }

  @override
  Future<void> handleNextAction(
    String clientSecret, {
    required String returnURL,
  }) async {
    calls.add('handleNextAction');
  }

  @override
  Future<void> resetPaymentSheetCustomer() async {
    calls.add('resetCustomer');
  }
}

class RecordingPayments extends PaymentRepository {
  RecordingPayments({this.onboardingUrl});

  final calls = <String>[];
  final String? onboardingUrl;

  @override
  Future<SetupIntentResponse> createSetupIntent() async {
    calls.add('createSetupIntent');
    return SetupIntentResponse(
      id: 'seti_unit',
      clientSecret: 'seti_unit_secret',
      publishableKey: _testKey,
    );
  }

  @override
  Future<List<PaymentMethodCard>> getPaymentMethods() async {
    calls.add('getPaymentMethods');
    return [
      PaymentMethodCard(
        id: 1,
        paymentMethodId: 'pm_unit',
        brand: 'visa',
        last4: '4242',
        expMonth: 12,
        expYear: 2030,
        isDefault: true,
      ),
    ];
  }

  @override
  Future<EventAcceptanceResult> acceptEvent(
    int eventId, {
    String? paymentMethodId,
    String? idempotencyKey,
  }) async {
    calls.add('acceptEvent');
    return EventAcceptanceResult(
      paymentRequired: true,
      clientSecret: 'pi_unit_secret',
      publishableKey: _testKey,
      payment: PaymentRecord(
        id: 11,
        status: GroovkinPaymentStatus.requiresAction,
      ),
    );
  }

  @override
  Future<ResumeAuthenticationResult> resumeAuthentication(int paymentId) async {
    calls.add('resumeAuthentication');
    return ResumeAuthenticationResult(
      paymentId: paymentId,
      clientSecret: 'pi_unit_secret',
      publishableKey: _testKey,
    );
  }

  @override
  Future<ResumeAuthenticationResult> resumeCancellationPayment(
    int cancellationId,
  ) async {
    calls.add('resumeCancellationPayment');
    return ResumeAuthenticationResult(
      paymentId: cancellationId,
      clientSecret: 'pi_unit_secret',
      publishableKey: _testKey,
    );
  }

  @override
  Future<PaymentRecord> getPayment(int paymentId) async {
    calls.add('getPayment');
    return PaymentRecord(id: paymentId, status: GroovkinPaymentStatus.succeeded);
  }

  @override
  Future<StripeOnboardingLink> createConnectOnboardingLink() async {
    calls.add('createConnectOnboardingLink');
    return StripeOnboardingLink(
      accountId: 'acct_unit',
      url: onboardingUrl ?? 'https://connect.stripe.com/setup/e/acct_unit/secret',
    );
  }
}

class _NoNetwork extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    throw StateError('This test tried to open a real HTTP client.');
  }
}

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this._status);

  final int _status;
  int hits = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    hits++;
    return ResponseBody.fromString(
      '{"status":true,"data":{}}',
      _status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
