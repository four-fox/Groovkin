import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/View/paymentMethod/subscriptionScreen.dart';
import 'package:groovkin/billing/native_billing_config.dart';
import 'package:groovkin/billing/native_billing_coordinator.dart';
import 'package:groovkin/billing/native_billing_models.dart';
import 'package:groovkin/billing/native_subscription_panel.dart';
import 'package:groovkin/billing/organizer_subscription_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return Directory.systemTemp.createTempSync('groovkin-launch-notice').path;
      }
      return null;
    });
    await GetStorage.init();
  });
  group('native billing configuration', () {
    test('defaults unknown values to disabled and requires explicit modes', () {
      expect(
        NativeBillingConfig.parse('native'),
        GroovkinBillingMode.native,
      );
      expect(
        NativeBillingConfig.parse('revenuecat_legacy'),
        GroovkinBillingMode.revenueCatLegacy,
      );
      expect(
        NativeBillingConfig.parse('anything-else'),
        GroovkinBillingMode.disabled,
      );
    });

    test('selects configured base plans and offers deterministically', () {
      const candidates = [
        AndroidOfferCandidate(
            basePlanId: 'monthly', offerId: 'trial', value: 1),
        AndroidOfferCandidate(basePlanId: 'monthly', offerId: null, value: 2),
        AndroidOfferCandidate(basePlanId: 'annual', offerId: null, value: 3),
      ];
      expect(
        selectAndroidOffer(candidates, basePlanId: 'monthly')?.value,
        2,
      );
      expect(
        selectAndroidOffer(
          candidates,
          basePlanId: 'monthly',
          offerId: 'trial',
        )?.value,
        1,
      );
      expect(
        selectAndroidOffer(
          candidates,
          basePlanId: 'monthly',
          offerId: 'missing',
        ),
        isNull,
      );
    });

    test('never labels an unsigned receipt as an Apple transaction JWS', () {
      expect(looksLikeCompactJws('header.payload.signature'), isTrue);
      expect(looksLikeCompactJws('base64-receipt-without-jws'), isFalse);
      expect(looksLikeCompactJws('one.two'), isFalse);
    });
  });

  group('native billing coordinator', () {
    late FakeNativeStore store;
    late FakeBillingBackend backend;
    late NativeBillingCoordinator coordinator;

    setUp(() {
      store = FakeNativeStore();
      backend = FakeBillingBackend();
      coordinator = NativeBillingCoordinator(
        store: store,
        backend: backend,
        billingEnabled: true,
      );
    });

    tearDown(() async {
      coordinator.dispose();
      await store.close();
    });

    test('maps monthly and yearly products and keeps localized prices',
        () async {
      await coordinator.bindAccount('7');

      expect(coordinator.products.map((item) => item.planCode), [
        'monthly',
        'annual',
      ]);
      expect(coordinator.products.first.localizedPrice, 'PKR 899.00');
      expect(coordinator.phase, NativeBillingPhase.ready);
    });

    test('missing store products fail closed', () async {
      store.products = const [];
      await coordinator.bindAccount('7');

      expect(coordinator.phase, NativeBillingPhase.unavailable);
      expect(coordinator.canPurchase, isFalse);
      expect(coordinator.message, 'Subscriptions are not available yet.');
    });

    test('pending and canceled purchases never call backend verification',
        () async {
      await coordinator.bindAccount('7');
      store.emit(_purchase(NativePurchaseState.pending));
      await _settle();
      expect(coordinator.phase, NativeBillingPhase.pending);
      expect(backend.googleVerifyCalls, 0);

      store.emit(_purchase(NativePurchaseState.canceled));
      await _settle();
      expect(coordinator.message, 'Purchase canceled.');
      expect(backend.googleVerifyCalls, 0);
    });

    test('verified callback reloads status and analytics before Premium',
        () async {
      await coordinator.bindAccount('7');
      store.emit(_purchase(NativePurchaseState.purchased));
      await _settle();

      expect(backend.googleVerifyCalls, 1);
      expect(backend.analyticsRefreshCalls, 1);
      expect(store.completeCalls, 1);
      expect(coordinator.status?.canAccessPremium, isTrue);
      expect(coordinator.phase, NativeBillingPhase.active);
    });

    test('backend failure retains unfinished transaction and stays locked',
        () async {
      backend.verifySucceeds = false;
      await coordinator.bindAccount('7');
      store.emit(_purchase(NativePurchaseState.purchased));
      await _settle();

      expect(store.completeCalls, 0);
      expect(coordinator.status?.canAccessPremium, isFalse);
      expect(coordinator.phase, NativeBillingPhase.failure);
    });

    test('duplicate callbacks deliver and complete only once', () async {
      await coordinator.bindAccount('7');
      final purchase = _purchase(NativePurchaseState.purchased);

      store.emit(purchase);
      store.emit(purchase);
      await _settle();

      expect(backend.googleVerifyCalls, 1);
      expect(store.completeCalls, 1);
      expect(coordinator.isPremium, isTrue);
    });

    test('logout and account switching clear and isolate Premium state',
        () async {
      await coordinator.bindAccount('7');
      store.emit(_purchase(NativePurchaseState.purchased));
      await _settle();
      expect(coordinator.isPremium, isTrue);

      await coordinator.clearSession();
      expect(coordinator.isPremium, isFalse);
      expect(coordinator.status, isNull);
      expect(coordinator.products, isEmpty);

      backend
        ..premium = false
        ..accountIdentifier = 'account-8';
      await coordinator.bindAccount('8');
      store.emit(_purchase(NativePurchaseState.restored));
      await _settle();

      expect(backend.googleVerifyCalls, 1);
      expect(coordinator.isPremium, isFalse);
      expect(coordinator.errorMessage, contains('different Groovkin account'));
    });

    test('restore verifies the store callback and refreshes status', () async {
      store.restoreEvent = _purchase(NativePurchaseState.restored);
      await coordinator.bindAccount('7');
      await coordinator.restorePurchases();
      await _settle();

      expect(backend.googleVerifyCalls, 1);
      expect(store.completeCalls, 1);
      expect(coordinator.status?.canAccessPremium, isTrue);
    });

    test('late status from the previous account is discarded', () async {
      await coordinator.bindAccount('7');
      backend.premium = true;
      final oldStatus = await backend.fetchStatus();
      final delayed = Completer<SubscriptionOutcome<SubscriptionStatus>>();
      backend.nextStatus = delayed;
      final pending = coordinator.refresh();
      backend.premium = false;
      backend.accountIdentifier = 'account-8';
      await coordinator.bindAccount('8');
      delayed.complete(oldStatus);
      await pending;
      expect(coordinator.status?.canAccessPremium, isFalse);
      expect(coordinator.canPurchase, isTrue);
    });

    testWidgets('displays the localized store price', (tester) async {
      await coordinator.bindAccount('7');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: NativeSubscriptionPanel(
                coordinator: coordinator,
                initialize: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('PKR 899.00'), findsOneWidget);
      expect(find.text(r'$39.99'), findsOneWidget);
    });

    testWidgets('launch-free status hides store products and purchase actions',
        (tester) async {
      backend.launchFree = true;
      await coordinator.bindAccount('7');
      expect(coordinator.status?.isLaunchFree, isTrue);
      expect(coordinator.canPurchase, isFalse);
      expect(coordinator.products, isEmpty);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: NativeSubscriptionPanel(
          coordinator: coordinator, initialize: false,
        )),
      ));
      await tester.pump();
      expect(find.text('FREE at launch for Event Organizers'), findsOneWidget);
      expect(find.text('Subscribe securely'), findsNothing);
      expect(find.text('Restore Purchases'), findsNothing);
      expect(find.text('PKR 899.00'), findsNothing);
      expect(find.textContaining('Renews'), findsNothing);
    });

    testWidgets('launch notice is dismissed once per organizer account',
        (tester) async {
      Get.testMode = true;
      API().sp.write('token', 'notice-test-token');
      API().sp.write('role', 'eventOrganizer');
      API().sp.write('userId', 'notice-test-account');
      API().sp.remove('launch_free_explained_notice-test-account');
      backend.launchFree = true;
      await tester.pumpWidget(GetMaterialApp(home: SubscriptionScreen(
        coordinator: coordinator,
      )));
      await tester.pumpAndSettle();
      expect(find.text('FREE at launch'), findsOneWidget);
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(API().sp.read('launch_free_explained_notice-test-account'), isTrue);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(GetMaterialApp(home: SubscriptionScreen(
        coordinator: coordinator,
      )));
      await tester.pumpAndSettle();
      expect(find.text('FREE at launch'), findsNothing);
      API().sp.remove('token');
      API().sp.remove('role');
      API().sp.remove('userId');
    });
  });
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

NativePurchaseEvent _purchase(NativePurchaseState state) {
  return NativePurchaseEvent(
    state: state,
    productId: 'premium.analytics',
    purchaseId: 'order-1',
    purchaseToken: 'play-token-1',
    accountIdentifier: 'account-7',
    pendingCompletePurchase: state != NativePurchaseState.pending,
    storeHandle: Object(),
  );
}

class FakeNativeStore implements NativeBillingStore {
  final StreamController<List<NativePurchaseEvent>> _controller =
      StreamController<List<NativePurchaseEvent>>.broadcast(sync: true);

  List<NativeStoreProduct> products = [
    NativeStoreProduct(
      planCode: 'monthly',
      period: 'month',
      name: 'Premium monthly',
      productId: 'premium.analytics',
      localizedPrice: 'PKR 899.00',
      currencyCode: 'PKR',
      renewalDescription: 'PKR 899.00 every month until canceled.',
      basePlanId: 'monthly',
      offerToken: 'offer-token-month',
      storeHandle: Object(),
    ),
    NativeStoreProduct(
      planCode: 'annual',
      period: 'year',
      name: 'Premium annual',
      productId: 'premium.analytics.year',
      localizedPrice: r'$39.99',
      currencyCode: 'USD',
      renewalDescription: r'$39.99 every year until canceled.',
      basePlanId: 'annual',
      offerToken: 'offer-token-year',
      storeHandle: Object(),
    ),
  ];
  NativePurchaseEvent? restoreEvent;
  int completeCalls = 0;

  @override
  NativeStorePlatform get platform => NativeStorePlatform.googlePlay;

  @override
  Stream<List<NativePurchaseEvent>> get purchaseStream => _controller.stream;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<List<NativeStoreProduct>> queryProducts(
    List<SubscriptionCatalogPlan> catalogPlans,
  ) async =>
      List<NativeStoreProduct>.from(products);

  @override
  Future<bool> buy(
    NativeStoreProduct product, {
    required String accountIdentifier,
  }) async =>
      true;

  @override
  Future<void> restore({required String accountIdentifier}) async {
    final event = restoreEvent;
    if (event != null) emit(event);
  }

  @override
  Future<void> complete(NativePurchaseEvent purchase) async {
    completeCalls++;
  }

  void emit(NativePurchaseEvent event) => _controller.add([event]);

  Future<void> close() => _controller.close();
}

class FakeBillingBackend implements NativeBillingBackend {
  bool premium = false;
  bool launchFree = false;
  bool verifySucceeds = true;
  String accountIdentifier = 'account-7';
  int googleVerifyCalls = 0;
  int analyticsRefreshCalls = 0;
  Completer<SubscriptionOutcome<SubscriptionStatus>>? nextStatus;

  @override
  Future<SubscriptionOutcome<SubscriptionCatalog>> fetchCatalog() async {
    return const SubscriptionOutcome.success(
      SubscriptionCatalog(
        plans: [
          SubscriptionCatalogPlan(
            code: 'monthly',
            period: 'month',
            name: 'Premium monthly',
            googleProductId: 'premium.analytics',
            googleBasePlanId: 'monthly',
            googleAvailable: true,
          ),
          SubscriptionCatalogPlan(
            code: 'annual',
            period: 'year',
            name: 'Premium annual',
            googleProductId: 'premium.analytics.year',
            googleBasePlanId: 'annual',
            googleAvailable: true,
          ),
        ],
      ),
    );
  }

  @override
  Future<SubscriptionOutcome<SubscriptionStatus>> fetchStatus() async {
    final delayed = nextStatus;
    if (delayed != null) {
      nextStatus = null;
      return delayed.future;
    }
    return SubscriptionOutcome.success(
      SubscriptionStatus(
        canAccessBasic: true,
        canAccessPremium: premium || launchFree,
        premiumPurchaseAvailable: true,
        accessPhase: launchFree ? 'free_launch' : 'paid_enforcement',
        accessSource: launchFree ? 'launch_free' : premium ? 'verified_store' : 'none',
        organizerAccessIsFree: launchFree,
        paidPurchasingAvailable: !launchFree,
        verifiedSubscriptionExists: premium,
        verifiedSubscriptionActive: premium,
        billingMode: launchFree ? 'disabled' : 'native',
        capabilities: {
          'analytics.audience_advanced': premium || launchFree,
          'analytics.discovery_advanced': premium || launchFree,
          'analytics.reports': premium || launchFree,
        },
        tier: premium ? 'premium' : 'free',
        providers: const {'google_play': true, 'app_store': false},
        account: SubscriptionAccountLink(
          obfuscatedAccountId: accountIdentifier,
          appAccountToken: '11111111-1111-4111-8111-111111111111',
        ),
      ),
    );
  }

  @override
  Future<SubscriptionOutcome<SubscriptionVerification>> verifyGoogle(
    GoogleVerifyRequest request,
  ) async {
    googleVerifyCalls++;
    if (!verifySucceeds) {
      return const SubscriptionOutcome.failure(
        SubscriptionProblem(
          kind: SubscriptionProblemKind.server,
          statusCode: 503,
          message: 'Verification unavailable.',
        ),
      );
    }
    premium = true;
    return const SubscriptionOutcome.success(
      SubscriptionVerification(
        lifecycle: 'active',
        verificationStatus: 'verified',
      ),
    );
  }

  @override
  Future<SubscriptionOutcome<SubscriptionVerification>> verifyApple(
    AppleVerifyRequest request,
  ) =>
      throw UnimplementedError();

  @override
  Future<void> refreshAnalyticsAccess() async {
    analyticsRefreshCalls++;
  }
}
