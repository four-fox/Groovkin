import 'package:groovkin/utils/json_parsers.dart';

/// Laravel organizer subscription routes. This layer does not grant Premium.
/// Advanced Analytics stays locked unless a later status read says
/// `can_access_premium` is true.
abstract final class OrganizerSubscriptionPaths {
  static const catalog = 'organizer/subscriptions/catalog';
  static const status = 'organizer/subscriptions/status';
  static const verifyGoogle = 'organizer/subscriptions/google/verify';
  static const verifyApple = 'organizer/subscriptions/apple/verify';
  static const restore = 'organizer/subscriptions/restore';
}

enum SubscriptionProblemKind {
  network,
  unauthorized,
  forbidden,
  validation,
  rateLimited,
  conflict,
  server,
  incomplete,
}

class SubscriptionProblem {
  const SubscriptionProblem({
    required this.kind,
    required this.statusCode,
    required this.message,
    this.errorCode,
    this.lifecycle,
    this.verificationStatus,
    this.entitledUntil,
  });

  final SubscriptionProblemKind kind;
  final int statusCode;
  final String message;
  final String? errorCode;
  final String? lifecycle;
  final String? verificationStatus;
  final String? entitledUntil;

  /// A failed or non-status response never approves Premium.
  bool get grantsPremium => false;
}

class SubscriptionHttpResult {
  const SubscriptionHttpResult({required this.statusCode, this.data});

  final int statusCode;
  final dynamic data;
}

class SubscriptionOutcome<T> {
  const SubscriptionOutcome.success(this.value) : problem = null;

  const SubscriptionOutcome.failure(this.problem) : value = null;

  final T? value;
  final SubscriptionProblem? problem;

  bool get isSuccess => problem == null && value != null;
}

class SubscriptionCatalogPlan {
  const SubscriptionCatalogPlan({
    this.code,
    this.period,
    this.name,
    this.googleProductId,
    this.googleBasePlanId,
    this.googleOfferId,
    this.appleProductId,
    this.googleAvailable = false,
    this.appleAvailable = false,
  });

  final String? code;
  final String? period;
  final String? name;
  final String? googleProductId;
  final String? googleBasePlanId;
  final String? googleOfferId;
  final String? appleProductId;
  final bool googleAvailable;
  final bool appleAvailable;

  static SubscriptionCatalogPlan fromJson(Map<String, dynamic> json) {
    return SubscriptionCatalogPlan(
      code: parseString(json['code']),
      period: parseString(json['period']),
      name: parseString(json['name']),
      googleProductId: parseString(json['google_product_id']),
      googleBasePlanId: parseString(json['google_base_plan_id']),
      googleOfferId: parseString(json['google_offer_id']),
      appleProductId: parseString(json['apple_product_id']),
      googleAvailable: json['google_available'] == true,
      appleAvailable: json['apple_available'] == true,
    );
  }
}

class SubscriptionCatalog {
  const SubscriptionCatalog({
    required this.plans,
    this.accessPhase,
    this.paidPurchasingAvailable = false,
    this.priceSource,
    this.note,
  });

  final List<SubscriptionCatalogPlan> plans;
  final String? accessPhase;
  final bool paidPurchasingAvailable;
  final String? priceSource;
  final String? note;

  static SubscriptionCatalog? tryParseEnvelope(dynamic body) {
    final data = _successData(body);
    if (data == null || data['plans'] is! List) return null;
    return SubscriptionCatalog(
      plans: [
        for (final item in data['plans'] as List)
          if (parseMap(item) != null)
            SubscriptionCatalogPlan.fromJson(parseMap(item)!),
      ],
      accessPhase: parseString(data['access_phase']),
      paidPurchasingAvailable: data['paid_purchasing_available'] == true,
      priceSource: parseString(data['price_source']),
      note: parseString(data['note']),
    );
  }
}

class SubscriptionSummary {
  const SubscriptionSummary({
    this.provider,
    this.environment,
    this.plan,
    this.lifecycle,
    this.entitledUntil,
    this.autoRenewing,
    this.canceledAt,
  });

  final String? provider;
  final String? environment;
  final String? plan;
  final String? lifecycle;
  final String? entitledUntil;
  final bool? autoRenewing;
  final String? canceledAt;

  static SubscriptionSummary? fromJson(dynamic raw) {
    final json = parseMap(raw);
    if (json == null) return null;
    return SubscriptionSummary(
      provider: parseString(json['provider']),
      environment: parseString(json['environment']),
      plan: parseString(json['plan']),
      lifecycle: parseString(json['lifecycle']),
      entitledUntil: parseString(json['entitled_until']),
      autoRenewing:
          json['auto_renewing'] == null ? null : json['auto_renewing'] == true,
      canceledAt: parseString(json['canceled_at']),
    );
  }
}

class SubscriptionAccountLink {
  const SubscriptionAccountLink({
    this.obfuscatedAccountId,
    this.appAccountToken,
  });

  final String? obfuscatedAccountId;
  final String? appAccountToken;

  static SubscriptionAccountLink? fromJson(dynamic raw) {
    final json = parseMap(raw);
    if (json == null) return null;
    return SubscriptionAccountLink(
      obfuscatedAccountId: parseString(json['obfuscated_account_id']),
      appAccountToken: parseString(json['app_account_token']),
    );
  }
}

class SubscriptionStatus {
  const SubscriptionStatus({
    required this.canAccessBasic,
    required this.canAccessPremium,
    required this.premiumPurchaseAvailable,
    this.accessPhase,
    this.accessSource,
    this.organizerAccessIsFree = false,
    this.paidPurchasingAvailable = false,
    this.verifiedSubscriptionExists = false,
    this.verifiedSubscriptionActive = false,
    this.verifiedSubscriptionState,
    this.billingMode,
    this.canAccessMarketIntelligence = false,
    this.tier,
    this.entitlementState,
    this.capabilities = const {},
    this.subscription,
    this.providers = const {},
    this.account,
    this.priceSource,
  });

  final bool canAccessBasic;
  final bool canAccessPremium;
  final bool premiumPurchaseAvailable;
  final String? accessPhase;
  final String? accessSource;
  final bool organizerAccessIsFree;
  final bool paidPurchasingAvailable;
  final bool verifiedSubscriptionExists;
  final bool verifiedSubscriptionActive;
  final String? verifiedSubscriptionState;
  final String? billingMode;
  final bool canAccessMarketIntelligence;
  bool get isLaunchFree => canAccessBasic && accessPhase == 'free_launch' &&
      accessSource == 'launch_free' && organizerAccessIsFree;
  bool get hasVerifiedAccess => verifiedSubscriptionActive &&
      accessSource == 'verified_store';
  bool get purchasingAllowed => accessPhase == 'paid_enforcement' &&
      billingMode == 'native' && paidPurchasingAvailable;
  final String? tier;
  final String? entitlementState;
  final Map<String, bool> capabilities;
  final SubscriptionSummary? subscription;
  final Map<String, bool> providers;
  final SubscriptionAccountLink? account;
  final String? priceSource;

  bool get grantsPremium => canAccessBasic && canAccessPremium &&
      (accessPhase == null ||
          ((isLaunchFree || hasVerifiedAccess) &&
              capabilities['analytics.audience_advanced'] == true &&
              capabilities['analytics.discovery_advanced'] == true &&
              capabilities['analytics.reports'] == true));

  static SubscriptionStatus? tryParseEnvelope(dynamic body) {
    final data = _successData(body);
    if (data == null) return null;
    if (data['can_access_basic'] is! bool ||
        data['can_access_premium'] is! bool) {
      return null;
    }
    final phase = data['access_phase'];
    if (phase == null && const [
      'access_source', 'organizer_access_is_free', 'paid_purchasing_available',
      'verified_subscription_exists', 'verified_subscription_active',
      'verified_subscription_state', 'billing_mode',
      'can_access_market_intelligence',
    ].any(data.containsKey)) return null;
    if (phase != null &&
        (phase is! String ||
            !const {'restricted', 'free_launch', 'paid_enforcement'}
                .contains(phase))) return null;
    if (phase != null &&
        (data['access_source'] is! String ||
            !const {'none', 'launch_free', 'verified_store'}
                .contains(data['access_source']) ||
            data['organizer_access_is_free'] is! bool ||
            data['paid_purchasing_available'] is! bool ||
            data['verified_subscription_exists'] is! bool ||
            data['verified_subscription_active'] is! bool ||
            data['verified_subscription_state'] is! String ||
            data['billing_mode'] is! String ||
            !const {'disabled', 'native'}.contains(data['billing_mode']) ||
            data['can_access_market_intelligence'] is! bool ||
            data['capabilities'] is! Map ||
            (data['subscription'] != null && data['subscription'] is! Map))) {
      return null;
    }
    return SubscriptionStatus(
      canAccessBasic: data['can_access_basic'] as bool,
      canAccessPremium: data['can_access_premium'] as bool,
      premiumPurchaseAvailable: data['premium_purchase_available'] == true,
      accessPhase: phase as String?,
      accessSource: parseString(data['access_source']),
      organizerAccessIsFree: data['organizer_access_is_free'] == true,
      paidPurchasingAvailable: data['paid_purchasing_available'] == true,
      verifiedSubscriptionExists: data['verified_subscription_exists'] == true,
      verifiedSubscriptionActive: data['verified_subscription_active'] == true,
      verifiedSubscriptionState: parseString(data['verified_subscription_state']),
      billingMode: parseString(data['billing_mode']),
      canAccessMarketIntelligence: data['can_access_market_intelligence'] == true,
      tier: parseString(data['tier']),
      entitlementState: parseString(data['entitlement_state']),
      capabilities: _boolMap(data['capabilities']),
      subscription: SubscriptionSummary.fromJson(data['subscription']),
      providers: _providerMap(data['providers']),
      account: SubscriptionAccountLink.fromJson(data['account']),
      priceSource: parseString(data['price_source']),
    );
  }
}

/// A store verify response. It does not include `can_access_premium`.
/// Premium stays off until a later status read says otherwise.
class SubscriptionVerification {
  const SubscriptionVerification({
    required this.lifecycle,
    required this.verificationStatus,
    this.entitledUntil,
  });

  final String lifecycle;
  final String verificationStatus;
  final String? entitledUntil;

  bool get grantsPremium => false;

  static SubscriptionVerification? tryParseEnvelope(dynamic body) {
    final data = _successData(body);
    if (data == null) return null;
    final lifecycle = parseString(data['lifecycle']);
    final verification = parseString(data['verification_status']);
    if (lifecycle == null || verification == null) return null;
    return SubscriptionVerification(
      lifecycle: lifecycle,
      verificationStatus: verification,
      entitledUntil: parseString(data['entitled_until']),
    );
  }
}

class RestoredSubscriptionRow {
  const RestoredSubscriptionRow({
    this.provider,
    this.lifecycle,
    this.entitledUntil,
  });

  final String? provider;
  final String? lifecycle;
  final String? entitledUntil;

  static RestoredSubscriptionRow fromJson(Map<String, dynamic> json) {
    return RestoredSubscriptionRow(
      provider: parseString(json['provider']),
      lifecycle: parseString(json['lifecycle']),
      entitledUntil: parseString(json['entitled_until']),
    );
  }
}

class SubscriptionRestore {
  const SubscriptionRestore({
    required this.subscriptions,
    this.status,
  });

  final List<RestoredSubscriptionRow> subscriptions;
  final SubscriptionStatus? status;

  bool get grantsPremium => status?.canAccessPremium == true;

  static SubscriptionRestore? tryParseEnvelope(dynamic body) {
    final data = _successData(body);
    if (data == null || data['subscriptions'] is! List) return null;
    final nested = data['status'];
    SubscriptionStatus? status;
    if (nested != null) {
      status = SubscriptionStatus.tryParseEnvelope({
        'status': true,
        'data': nested,
      });
      if (status == null) return null;
    }
    return SubscriptionRestore(
      subscriptions: [
        for (final item in data['subscriptions'] as List)
          if (parseMap(item) != null)
            RestoredSubscriptionRow.fromJson(parseMap(item)!),
      ],
      status: status,
    );
  }
}

class GoogleVerifyRequest {
  const GoogleVerifyRequest({
    required this.purchaseToken,
    required this.productId,
  });

  final String purchaseToken;
  final String productId;

  Map<String, dynamic> toJson() => {
        'purchase_token': purchaseToken,
        'product_id': productId,
      };
}

class AppleVerifyRequest {
  const AppleVerifyRequest({
    this.signedTransaction,
    this.transactionId,
    this.environment,
  });

  final String? signedTransaction;
  final String? transactionId;
  final String? environment;

  Map<String, dynamic> toJson() => {
        if (signedTransaction != null) 'signed_transaction': signedTransaction,
        if (transactionId != null) 'transaction_id': transactionId,
        if (environment != null) 'environment': environment,
      };
}

class SubscriptionRestoreRequest {
  const SubscriptionRestoreRequest({
    this.googlePurchaseTokens = const [],
    this.appleTransactionIds = const [],
    this.appleEnvironment,
  });

  final List<String> googlePurchaseTokens;
  final List<String> appleTransactionIds;
  final String? appleEnvironment;

  Map<String, dynamic> toJson() => {
        'google_purchase_tokens': googlePurchaseTokens,
        'apple_transaction_ids': appleTransactionIds,
        if (appleEnvironment != null) 'apple_environment': appleEnvironment,
      };
}

Map<String, dynamic>? _successData(dynamic body) {
  final root = parseMap(body);
  if (root == null || root['status'] != true) return null;
  return parseMap(root['data']);
}

Map<String, bool> _boolMap(dynamic raw) {
  final json = parseMap(raw);
  if (json == null) return const {};
  return {
    for (final entry in json.entries)
      if (entry.value == true || entry.value == false)
        entry.key.toString(): entry.value == true,
  };
}

Map<String, bool> _providerMap(dynamic raw) {
  final json = parseMap(raw);
  if (json == null) return const {};
  final result = <String, bool>{};
  for (final entry in json.entries) {
    final provider = parseMap(entry.value);
    if (provider != null && provider['configured'] is bool) {
      result[entry.key.toString()] = provider['configured'] as bool;
    }
  }
  return result;
}

SubscriptionProblem? classifySubscriptionHttp(SubscriptionHttpResult http) {
  final code = http.statusCode;
  if (code == 200 || code == 201) {
    final root = parseMap(http.data);
    if (root == null) {
      return SubscriptionProblem(
        kind: SubscriptionProblemKind.incomplete,
        statusCode: code,
        message: 'Subscription response was incomplete.',
      );
    }
    if (root['status'] == false) {
      return _problem(code, http.data);
    }
    return null;
  }
  return _problem(code, http.data);
}

SubscriptionProblem _problem(int statusCode, dynamic data) {
  final root = parseMap(data);
  final payload = parseMap(root?['data']);
  final kind = switch (statusCode) {
    0 => SubscriptionProblemKind.network,
    401 => SubscriptionProblemKind.unauthorized,
    403 => SubscriptionProblemKind.forbidden,
    409 => SubscriptionProblemKind.conflict,
    422 => SubscriptionProblemKind.validation,
    429 => SubscriptionProblemKind.rateLimited,
    >= 500 => SubscriptionProblemKind.server,
    _ => SubscriptionProblemKind.server,
  };
  final serverMessage = parseString(root?['message']);
  final message = switch (kind) {
    SubscriptionProblemKind.unauthorized =>
      'Your session has expired. Sign in again.',
    SubscriptionProblemKind.network =>
      'You appear to be offline. Check your connection and try again.',
    _ => serverMessage ?? 'Subscription status could not be confirmed.',
  };
  return SubscriptionProblem(
    kind: kind,
    statusCode: statusCode,
    message: message,
    errorCode: parseString(root?['error_code']),
    lifecycle: parseString(payload?['lifecycle']),
    verificationStatus: parseString(payload?['verification_status']),
    entitledUntil: parseString(payload?['entitled_until']),
  );
}

String? validateGoogleVerify(GoogleVerifyRequest request) {
  if (request.purchaseToken.trim().isEmpty ||
      request.purchaseToken.length > 4096) {
    return 'A Google purchase token is required.';
  }
  if (request.productId.trim().isEmpty || request.productId.length > 128) {
    return 'A Google product id is required.';
  }
  return null;
}

String? validateAppleVerify(AppleVerifyRequest request) {
  final signed = request.signedTransaction?.trim() ?? '';
  final transaction = request.transactionId?.trim() ?? '';
  if (signed.isEmpty && transaction.isEmpty) {
    return 'An Apple signed transaction or transaction id is required.';
  }
  if (transaction.length > 128) {
    return 'The Apple transaction id is too long.';
  }
  final environment = request.environment;
  if (environment != null &&
      environment != 'sandbox' &&
      environment != 'production') {
    return 'Apple environment must be sandbox or production.';
  }
  return null;
}

String? validateRestore(SubscriptionRestoreRequest request) {
  if (request.googlePurchaseTokens.length > 10 ||
      request.appleTransactionIds.length > 10) {
    return 'Restore accepts at most 10 purchases per store.';
  }
  if (request.googlePurchaseTokens.any((token) => token.length > 4096) ||
      request.appleTransactionIds.any((token) => token.length > 128)) {
    return 'A restore identifier is too long.';
  }
  final environment = request.appleEnvironment;
  if (environment != null &&
      environment != 'sandbox' &&
      environment != 'production') {
    return 'Apple environment must be sandbox or production.';
  }
  return null;
}
