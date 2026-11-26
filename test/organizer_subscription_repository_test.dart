import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:groovkin/analytics/organizer_analytics_models.dart';
import 'package:groovkin/billing/organizer_subscription_models.dart';
import 'package:groovkin/billing/organizer_subscription_repository.dart';

void main() {
  test('catalog keeps store product ids and does not invent a price', () async {
    final transport = _FakeTransport(
      statusCode: 200,
      data: {
        'status': true,
        'message': 'Subscription catalog retrieved.',
        'data': {
          'plans': [
            {
              'code': 'monthly',
              'period': 'month',
              'name': 'Premium Analytics monthly',
              'google_product_id': null,
              'google_base_plan_id': null,
              'apple_product_id': null,
              'google_available': false,
              'apple_available': false,
            },
          ],
          'price_source': 'store',
          'note': 'Display prices and currency must come from the store.',
        },
      },
    );
    final result =
        await OrganizerSubscriptionRepository(transport: transport).fetchCatalog();

    expect(result.isSuccess, isTrue);
    expect(result.value!.priceSource, 'store');
    expect(result.value!.plans.single.code, 'monthly');
    expect(result.value!.plans.single.googleProductId, isNull);
    expect(result.value!.plans.single.googleAvailable, isFalse);
    expect(result.value!.plans.single.toString(), isNot(contains('\$')));
    expect(transport.gets, [OrganizerSubscriptionPaths.catalog]);
  });

  test('status premium is true only when Laravel says so', () async {
    final transport = _FakeTransport(
      statusCode: 200,
      data: _statusBody(premium: false),
    );
    final repository = OrganizerSubscriptionRepository(transport: transport);
    final free = await repository.fetchStatus();

    expect(free.value!.canAccessBasic, isTrue);
    expect(free.value!.grantsPremium, isFalse);
    expect(free.value!.account!.obfuscatedAccountId, 'obf-account');
    expect(free.value!.account!.appAccountToken, 'apple-account-token');
    expect(free.value!.providers['google_play'], isFalse);
    expect(free.value!.providers['app_store'], isTrue);

    transport.data = _statusBody(premium: true);
    final premium = await repository.fetchStatus();
    expect(premium.value!.grantsPremium, isTrue);
    expect(premium.value!.subscription!.provider, 'google_play');
    expect(premium.value!.subscription!.lifecycle, 'active');
  });

  test('missing or failed status does not become Premium', () async {
    final transport = _FakeTransport(statusCode: 200, data: {
      'status': true,
      'data': {'tier': 'premium'},
    });
    final repository = OrganizerSubscriptionRepository(transport: transport);

    final incomplete = await repository.fetchStatus();
    expect(incomplete.problem!.kind, SubscriptionProblemKind.incomplete);
    expect(incomplete.problem!.grantsPremium, isFalse);
    expect(incomplete.value, isNull);

    for (final code in [0, 401, 403, 409, 422, 429, 500]) {
      transport.statusCode = code;
      transport.data = {
        'status': false,
        'message': 'denied',
        'error_code': 'PREMIUM_ENTITLEMENT_REQUIRED',
        'data': {'can_access_premium': true},
      };
      final failed = await repository.fetchStatus();
      expect(failed.value, isNull);
      expect(failed.problem!.grantsPremium, isFalse);
      expect(failed.problem!.statusCode, code);
    }
    expect(
      (await repository.fetchStatus()).problem!.kind,
      SubscriptionProblemKind.server,
    );
  });

  test('verify acknowledgement is not Premium approval', () async {
    final transport = _FakeTransport(statusCode: 200, data: {
      'status': true,
      'message': 'Subscription verified.',
      'error_code': null,
      'data': {
        'lifecycle': 'active',
        'entitled_until': '2026-12-01 00:00:00',
        'verification_status': 'verified',
      },
    });
    final repository = OrganizerSubscriptionRepository(transport: transport);
    final verified = await repository.verifyGoogle(
      const GoogleVerifyRequest(
        purchaseToken: 'dummy-play-token',
        productId: 'dummy.product',
      ),
    );

    expect(verified.isSuccess, isTrue);
    expect(verified.value!.grantsPremium, isFalse);
    expect(verified.value!.lifecycle, 'active');
    expect(transport.posts.single.path, OrganizerSubscriptionPaths.verifyGoogle);
    expect(transport.posts.single.body['purchase_token'], 'dummy-play-token');

    transport.statusCode = 409;
    transport.data = {
      'status': false,
      'message': 'The subscription is not entitled.',
      'error_code': 'SUBSCRIPTION_REVOKED',
      'data': {
        'lifecycle': 'revoked',
        'entitled_until': null,
        'verification_status': 'verified',
      },
    };
    final revoked = await repository.verifyApple(
      const AppleVerifyRequest(transactionId: 'dummy-apple-transaction'),
    );
    expect(revoked.value, isNull);
    expect(revoked.problem!.kind, SubscriptionProblemKind.conflict);
    expect(revoked.problem!.errorCode, 'SUBSCRIPTION_REVOKED');
    expect(revoked.problem!.lifecycle, 'revoked');
    expect(revoked.problem!.grantsPremium, isFalse);
  });

  test('restore uses the nested status and rejects an overlong batch', () async {
    final transport = _FakeTransport(statusCode: 200, data: {
      'status': true,
      'message': 'Subscriptions restored.',
      'data': {
        'subscriptions': [
          {
            'provider': 'app_store',
            'lifecycle': 'expired',
            'entitled_until': '2020-01-01 00:00:00',
          },
        ],
        'status': _statusBody(premium: false)['data'],
      },
    });
    final repository = OrganizerSubscriptionRepository(transport: transport);
    final restored = await repository.restore(
      const SubscriptionRestoreRequest(
        appleTransactionIds: ['dummy-apple-transaction'],
        appleEnvironment: 'sandbox',
      ),
    );

    expect(restored.value!.subscriptions.single.lifecycle, 'expired');
    expect(restored.value!.grantsPremium, isFalse);
    expect(
      transport.posts.single.body['apple_environment'],
      'sandbox',
    );

    final tooMany = await repository.restore(
      SubscriptionRestoreRequest(
        googlePurchaseTokens: List.filled(11, 'dummy-play-token'),
      ),
    );
    expect(tooMany.problem!.kind, SubscriptionProblemKind.validation);
    expect(tooMany.problem!.grantsPremium, isFalse);
    expect(transport.posts, hasLength(1));
  });

  test('local flags still cannot grant organizer Premium', () {
    expect(
      localSignalGrantsOrganizerAnalytics(
        legacyFreeSubscription: true,
        revenueCatActive: true,
      ),
      isFalse,
    );
    final access = AnalyticsAccess.fromJson({
      'can_access_basic': true,
      'can_access_premium': false,
      'eo_phase1_free_subscription': true,
      'entitlementIsActive': true,
    });
    expect(basicAnalyticsAllowed(access), isTrue);
    expect(advancedAnalyticsUnlocked(access), isFalse);
  });

  test('launch-free status grants only explicit server capabilities', () async {
    final body = _statusBody(premium: true);
    final data = body['data'] as Map<String, dynamic>;
    data.addAll({
      'access_phase': 'free_launch',
      'access_source': 'launch_free',
      'organizer_access_is_free': true,
      'paid_purchasing_available': false,
      'verified_subscription_exists': false,
      'verified_subscription_active': false,
      'verified_subscription_state': 'free',
      'billing_mode': 'disabled',
      'can_access_market_intelligence': true,
      'subscription': null,
    });
    (data['capabilities'] as Map<String, dynamic>)['analytics.market_intelligence'] = true;
    final transport = _FakeTransport(statusCode: 200, data: body);
    final status = (await OrganizerSubscriptionRepository(transport: transport)
        .fetchStatus()).value!;
    expect(status.isLaunchFree, isTrue);
    expect(status.grantsPremium, isTrue);
    expect(status.canAccessMarketIntelligence, isTrue);
    expect(status.verifiedSubscriptionExists, isFalse);
    expect(status.purchasingAllowed, isFalse);

    (data['capabilities'] as Map<String, dynamic>)['analytics.reports'] = false;
    final limited = (await OrganizerSubscriptionRepository(transport: transport)
        .fetchStatus()).value!;
    expect(limited.grantsPremium, isFalse);
    data['access_phase'] = 'surprise_phase';
    expect((await OrganizerSubscriptionRepository(transport: transport)
        .fetchStatus()).problem!.kind, SubscriptionProblemKind.incomplete);
    data['access_phase'] = 'free_launch';
    data.remove('paid_purchasing_available');
    expect((await OrganizerSubscriptionRepository(transport: transport)
        .fetchStatus()).problem!.kind, SubscriptionProblemKind.incomplete);
    data['paid_purchasing_available'] = false;
    data.remove('access_phase');
    expect((await OrganizerSubscriptionRepository(transport: transport)
        .fetchStatus()).problem!.kind, SubscriptionProblemKind.incomplete);
  });

  test('analytics access respects phase, role and explicit capabilities', () {
    final json = <String, dynamic>{
      'access_phase': 'free_launch',
      'access_source': 'launch_free',
      'organizer_access_is_free': true,
      'paid_purchasing_available': false,
      'verified_subscription_exists': false,
      'verified_subscription_active': false,
      'verified_subscription_state': 'free',
      'billing_mode': 'disabled',
      'can_access_basic': true,
      'can_access_premium': true,
      'can_access_market_intelligence': true,
      'capabilities': {
        'analytics.market_intelligence': true,
        'analytics.audience_advanced': true,
        'analytics.discovery_advanced': true,
        'analytics.reports': true,
      },
    };
    var access = AnalyticsAccess.fromJson(json);
    expect(advancedAnalyticsUnlocked(access), isTrue);
    expect(marketIntelligenceAllowed(access), isTrue);
    json['can_access_market_intelligence'] = false;
    expect(marketIntelligenceAllowed(AnalyticsAccess.fromJson(json)), isFalse);
    json['can_access_market_intelligence'] = true;
    json['access_phase'] = 'restricted';
    access = AnalyticsAccess.fromJson(json);
    expect(advancedAnalyticsUnlocked(access), isTrue);
    json['access_phase'] = 'paid_enforcement';
    access = AnalyticsAccess.fromJson(json);
    expect(advancedAnalyticsUnlocked(access), isFalse);
    json['verified_subscription_active'] = true;
    json['access_source'] = 'verified_store';
    access = AnalyticsAccess.fromJson(json);
    expect(advancedAnalyticsUnlocked(access), isTrue);
    json['access_phase'] = 'unknown';
    expect(advancedAnalyticsUnlocked(AnalyticsAccess.fromJson(json)), isFalse);
    json.remove('access_phase');
    expect(advancedAnalyticsUnlocked(AnalyticsAccess.fromJson(json)), isFalse);
    json['access_phase'] = 'free_launch';
    json['can_access_basic'] = false;
    access = AnalyticsAccess.fromJson(json);
    expect(advancedAnalyticsUnlocked(access), isFalse);
    expect(basicAnalyticsAllowed(access), isFalse);
  });

  test('the tracked key file and unused verifier are not app dependencies', () {
    final dartFiles = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    final sources = [
      for (final file in dartFiles) file.readAsStringSync(),
    ].join('\n');
    expect(sources, isNot(contains('.p8')));
    expect(sources, isNot(contains('SubscriptionKey_')));
    final callers = dartFiles.where((file) {
      return !file.path.replaceAll('\\', '/').endsWith(
            'lib/payment/in_app_purchased.dart',
          ) &&
          file.readAsStringSync().contains('InAppPurchased');
    });
    expect(callers, isEmpty);
  });
}

class _Posted {
  const _Posted(this.path, this.body);

  final String path;
  final Map<String, dynamic> body;
}

class _FakeTransport implements OrganizerSubscriptionTransport {
  _FakeTransport({required this.statusCode, required this.data});

  int statusCode;
  dynamic data;
  final gets = <String>[];
  final posts = <_Posted>[];

  @override
  Future<SubscriptionHttpResult> get(String path) async {
    gets.add(path);
    return SubscriptionHttpResult(statusCode: statusCode, data: data);
  }

  @override
  Future<SubscriptionHttpResult> post(
    String path,
    Map<String, dynamic> body,
  ) async {
    posts.add(_Posted(path, body));
    return SubscriptionHttpResult(statusCode: statusCode, data: data);
  }
}

Map<String, dynamic> _statusBody({required bool premium}) {
  return {
    'status': true,
    'message': 'Subscription status retrieved.',
    'data': {
      'tier': premium ? 'premium' : 'free',
      'entitlement_state': premium ? 'premium' : 'free',
      'can_access_basic': true,
      'can_access_premium': premium,
      'premium_purchase_available': false,
      'capabilities': {
        'analytics.basic': true,
        'analytics.event_detail': true,
        'analytics.audience_advanced': premium,
        'analytics.discovery_advanced': premium,
        'analytics.reports': premium,
      },
      'subscription': premium
          ? {
              'provider': 'google_play',
              'environment': 'production',
              'plan': 'monthly',
              'lifecycle': 'active',
              'entitled_until': '2026-12-01 00:00:00',
              'auto_renewing': true,
              'canceled_at': null,
            }
          : null,
      'providers': {
        'google_play': {'configured': false},
        'app_store': {'configured': true},
      },
      'account': {
        'obfuscated_account_id': 'obf-account',
        'app_account_token': 'apple-account-token',
      },
      'price_source': 'store',
    },
  };
}
