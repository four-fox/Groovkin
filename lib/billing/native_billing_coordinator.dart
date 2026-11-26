import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/analytics/organizer_analytics_controller.dart';
import 'package:groovkin/analytics/organizer_analytics_repository.dart';
import 'package:groovkin/billing/in_app_purchase_native_store.dart';
import 'package:groovkin/billing/native_billing_config.dart';
import 'package:groovkin/billing/native_billing_models.dart';
import 'package:groovkin/billing/organizer_subscription_models.dart';
import 'package:groovkin/billing/organizer_subscription_repository.dart';

abstract class NativeBillingBackend {
  Future<SubscriptionOutcome<SubscriptionCatalog>> fetchCatalog();

  Future<SubscriptionOutcome<SubscriptionStatus>> fetchStatus();

  Future<SubscriptionOutcome<SubscriptionVerification>> verifyGoogle(
    GoogleVerifyRequest request,
  );

  Future<SubscriptionOutcome<SubscriptionVerification>> verifyApple(
    AppleVerifyRequest request,
  );

  Future<void> refreshAnalyticsAccess();
}

class LaravelNativeBillingBackend implements NativeBillingBackend {
  LaravelNativeBillingBackend({
    OrganizerSubscriptionRepository? subscriptions,
    OrganizerAnalyticsRepository? analytics,
  })  : _subscriptions = subscriptions ?? OrganizerSubscriptionRepository(),
        _analytics = analytics ?? OrganizerAnalyticsRepository();

  final OrganizerSubscriptionRepository _subscriptions;
  final OrganizerAnalyticsRepository _analytics;

  @override
  Future<SubscriptionOutcome<SubscriptionCatalog>> fetchCatalog() =>
      _subscriptions.fetchCatalog();

  @override
  Future<SubscriptionOutcome<SubscriptionStatus>> fetchStatus() =>
      _subscriptions.fetchStatus();

  @override
  Future<SubscriptionOutcome<SubscriptionVerification>> verifyGoogle(
    GoogleVerifyRequest request,
  ) =>
      _subscriptions.verifyGoogle(request);

  @override
  Future<SubscriptionOutcome<SubscriptionVerification>> verifyApple(
    AppleVerifyRequest request,
  ) =>
      _subscriptions.verifyApple(request);

  @override
  Future<void> refreshAnalyticsAccess() async {
    clearCachedOrganizerAnalytics();
    await _analytics.fetchAccess();
  }
}

class NativeBillingCoordinator extends ChangeNotifier {
  NativeBillingCoordinator({
    NativeBillingStore? store,
    NativeBillingBackend? backend,
    bool? billingEnabled,
  })  : store = store ?? InAppPurchaseNativeStore(),
        backend = backend ?? LaravelNativeBillingBackend(),
        billingEnabled = billingEnabled ?? NativeBillingConfig.nativeSelected;

  static final NativeBillingCoordinator instance = NativeBillingCoordinator();

  final NativeBillingStore store;
  final NativeBillingBackend backend;
  final bool billingEnabled;

  NativeBillingPhase phase = NativeBillingPhase.disabled;
  SubscriptionStatus? status;
  List<NativeStoreProduct> products = const [];
  NativeStoreProduct? selectedProduct;
  String? message;
  String? errorMessage;

  StreamSubscription<List<NativePurchaseEvent>>? _purchaseSubscription;
  final Set<String> _deliveriesInFlight = <String>{};
  final Set<String> _deliveredThisSession = <String>{};
  final List<NativePurchaseEvent> _deferredPurchases = <NativePurchaseEvent>[];
  final Map<String, Future<void>> _deliveryFutures = <String, Future<void>>{};
  List<SubscriptionCatalogPlan> _catalogPlans = const [];
  String? _accountId;
  String? _sessionIdentity;
  int _session = 0;
  bool _disposed = false;

  bool get busy => switch (phase) {
        NativeBillingPhase.loading ||
        NativeBillingPhase.purchasing ||
        NativeBillingPhase.verifying =>
          true,
        _ => false,
      };

  bool get canPurchase =>
      billingEnabled &&
      status?.purchasingAllowed == true &&
      (phase == NativeBillingPhase.ready ||
          phase == NativeBillingPhase.active) &&
      selectedProduct != null &&
      _accountIdentifier != null;

  bool get canRestore =>
      billingEnabled &&
      status?.purchasingAllowed == true &&
      _accountIdentifier != null &&
      phase != NativeBillingPhase.loading &&
      phase != NativeBillingPhase.purchasing &&
      phase != NativeBillingPhase.verifying &&
      phase != NativeBillingPhase.disabled;

  bool get isPremium => status?.grantsPremium == true;

  String? get _accountIdentifier {
    final account = status?.account;
    return switch (store.platform) {
      NativeStorePlatform.googlePlay => account?.obfuscatedAccountId,
      NativeStorePlatform.appStore => account?.appAccountToken,
      NativeStorePlatform.unsupported => null,
    };
  }

  Future<void> initializeFromStoredSession() async {
    if (billingEnabled) _listenToPurchases();
    await syncFromStoredSession();
  }

  Future<void> syncFromStoredSession() {
    final token = API().sp.read('token');
    final rawUserId = API().sp.read('userId');
    final role = API().sp.read('role')?.toString();
    final accountId = token == null || role != 'eventOrganizer'
        ? null
        : rawUserId?.toString();
    return bindAccount(
      accountId == null || accountId.isEmpty ? null : accountId,
      sessionIdentity: accountId == null ? null : '$accountId:$token',
    );
  }

  Future<void> bindAccount(String? accountId, {String? sessionIdentity}) async {
    if (billingEnabled) _listenToPurchases();
    final identity = accountId == null ? null : sessionIdentity;
    final changed = accountId != _accountId || identity != _sessionIdentity;
    if (changed) {
      _session++;
      _accountId = accountId;
      _sessionIdentity = identity;
      _deliveriesInFlight.clear();
      _deliveredThisSession.clear();
      _deferredPurchases.clear();
      _deliveryFutures.clear();
      _catalogPlans = const [];
      status = null;
      products = const [];
      selectedProduct = null;
      errorMessage = null;
    }
    if (accountId == null) {
      phase = NativeBillingPhase.disabled;
      message = 'Sign in to view subscription options.';
      _notify();
      return;
    }
    await refresh();
  }

  Future<void> clearSession() => bindAccount(null);

  Future<void> refresh() async {
    final accountId = _accountId;
    if (accountId == null) return;
    final session = _session;
    phase = NativeBillingPhase.loading;
    errorMessage = null;
    message = null;
    _notify();

    final statusOutcome = await backend.fetchStatus();
    if (!_isCurrent(session, accountId)) return;
    if (!statusOutcome.isSuccess) {
      status = null;
      products = const [];
      selectedProduct = null;
      _fail(statusOutcome.problem?.message ??
          'Subscription status could not be confirmed.');
      return;
    }
    status = statusOutcome.value;
    if (!billingEnabled || status?.purchasingAllowed != true) {
      products = const [];
      selectedProduct = null;
      phase = isPremium ? NativeBillingPhase.active : NativeBillingPhase.unavailable;
      message = status!.isLaunchFree
          ? 'Organizer analytics are FREE at launch.'
          : isPremium ? 'Verified subscription active.' : 'Subscriptions are not available yet.';
      _notify();
      return;
    }
    final catalogOutcome = await backend.fetchCatalog();
    if (!_isCurrent(session, accountId)) return;
    if (!catalogOutcome.isSuccess) {
      _fail(catalogOutcome.problem?.message ??
          'Subscription products could not be loaded.');
      return;
    }
    if (catalogOutcome.value!.accessPhase != null &&
        (catalogOutcome.value!.accessPhase != status!.accessPhase ||
            !catalogOutcome.value!.paidPurchasingAvailable)) {
      _fail('Purchasing is not currently available.');
      return;
    }
    _catalogPlans = catalogOutcome.value!.plans;

    final providerKey = store.platform == NativeStorePlatform.googlePlay
        ? 'google_play'
        : 'app_store';
    final providerReady = status!.providers[providerKey] == true;
    if (store.platform == NativeStorePlatform.unsupported ||
        !providerReady ||
        !status!.purchasingAllowed ||
        _platformCatalogPlans.isEmpty ||
        _accountIdentifier == null) {
      products = const [];
      selectedProduct = null;
      phase = isPremium
          ? NativeBillingPhase.active
          : NativeBillingPhase.unavailable;
      message = isPremium
          ? 'Premium Analytics is active.'
          : 'Subscriptions are not available yet.';
      _notify();
      return;
    }

    try {
      if (!await store.isAvailable()) {
        if (!_isCurrent(session, accountId)) return;
        phase = isPremium
            ? NativeBillingPhase.active
            : NativeBillingPhase.unavailable;
        message = 'Subscriptions are not available yet.';
        _notify();
        return;
      }
      final loaded = await store.queryProducts(_platformCatalogPlans);
      if (!_isCurrent(session, accountId)) return;
      products = List.unmodifiable(loaded..sort(_sortProducts));
      selectedProduct = products.isEmpty ? null : products.first;
      if (products.isEmpty) {
        phase = isPremium
            ? NativeBillingPhase.active
            : NativeBillingPhase.unavailable;
        message = 'Subscriptions are not available yet.';
      } else {
        phase =
            isPremium ? NativeBillingPhase.active : NativeBillingPhase.ready;
        message = isPremium ? 'Premium Analytics is active.' : null;
      }
      _notify();
      await _replayDeferred();
    } catch (error) {
      if (!_isCurrent(session, accountId)) return;
      _fail(_safeStoreError(error));
    }
  }

  List<SubscriptionCatalogPlan> get _platformCatalogPlans {
    return _catalogPlans.where((plan) {
      return switch (store.platform) {
        NativeStorePlatform.googlePlay => plan.googleAvailable &&
            plan.googleProductId != null &&
            plan.googleBasePlanId != null,
        NativeStorePlatform.appStore =>
          plan.appleAvailable && plan.appleProductId != null,
        NativeStorePlatform.unsupported => false,
      };
    }).toList(growable: false);
  }

  int _sortProducts(NativeStoreProduct left, NativeStoreProduct right) {
    int weight(NativeStoreProduct product) =>
        product.period.toLowerCase().contains('month') ? 0 : 1;
    return weight(left).compareTo(weight(right));
  }

  void selectProduct(NativeStoreProduct product) {
    if (!products.contains(product) || busy) return;
    selectedProduct = product;
    errorMessage = null;
    _notify();
  }

  Future<void> purchaseSelected() async {
    final product = selectedProduct;
    final accountIdentifier = _accountIdentifier;
    if (!canPurchase || product == null || accountIdentifier == null) return;
    final session = _session;
    final accountId = _accountId!;
    phase = NativeBillingPhase.purchasing;
    message = 'Opening the store purchase sheet...';
    errorMessage = null;
    _notify();
    try {
      final launched = await store.buy(
        product,
        accountIdentifier: accountIdentifier,
      );
      if (!_isCurrent(session, accountId)) return;
      if (!launched) {
        _fail('The store purchase sheet could not be opened.');
      }
    } catch (error) {
      if (!_isCurrent(session, accountId)) return;
      _fail(_safeStoreError(error));
    }
  }

  Future<void> restorePurchases() async {
    final accountIdentifier = _accountIdentifier;
    if (!canRestore || accountIdentifier == null) return;
    final session = _session;
    final accountId = _accountId!;
    phase = NativeBillingPhase.purchasing;
    message = 'Checking the store for previous purchases...';
    errorMessage = null;
    _notify();
    try {
      await store.restore(accountIdentifier: accountIdentifier);
      if (!_isCurrent(session, accountId)) return;
      final deliveries = List<Future<void>>.from(_deliveryFutures.values);
      if (deliveries.isNotEmpty) await Future.wait(deliveries);
      if (!_isCurrent(session, accountId)) return;
      await _refreshAuthoritativeState();
      if (!_isCurrent(session, accountId)) return;
      if (!isPremium && errorMessage == null) {
        message = 'No verified Premium subscription was found.';
      }
      _notify();
    } catch (error) {
      if (!_isCurrent(session, accountId)) return;
      _fail(_safeStoreError(error));
    }
  }

  void _listenToPurchases() {
    if (_purchaseSubscription != null) return;
    _purchaseSubscription = store.purchaseStream.listen(
      (events) {
        for (final event in events) {
          final future = _handlePurchase(event);
          _deliveryFutures[event.deliveryKey] = future;
          unawaited(future.whenComplete(() {
            _deliveryFutures.remove(event.deliveryKey);
          }));
        }
      },
      onError: (Object error) {
        _fail(_safeStoreError(error));
      },
    );
  }

  Future<void> _handlePurchase(NativePurchaseEvent purchase) async {
    if (purchase.state == NativePurchaseState.pending) {
      phase = NativeBillingPhase.pending;
      message = 'The store is still processing this purchase.';
      errorMessage = null;
      _notify();
      return;
    }
    if (purchase.state == NativePurchaseState.canceled ||
        purchase.state == NativePurchaseState.failed) {
      if (purchase.pendingCompletePurchase) {
        try {
          await store.complete(purchase);
        } catch (_) {
          // No entitlement was delivered. StoreKit/Play can replay this update.
        }
      }
      phase = isPremium
          ? NativeBillingPhase.active
          : (products.isEmpty
              ? NativeBillingPhase.unavailable
              : NativeBillingPhase.ready);
      message = purchase.state == NativePurchaseState.canceled
          ? 'Purchase canceled.'
          : null;
      errorMessage = purchase.state == NativePurchaseState.failed
          ? (purchase.errorMessage ?? 'The purchase failed.')
          : null;
      _notify();
      return;
    }

    if (_accountId == null || status == null || _catalogPlans.isEmpty) {
      _defer(purchase);
      return;
    }
    if (!_isKnownProduct(purchase.productId)) {
      _fail('The store returned an unknown subscription product.');
      return;
    }
    final expectedAccount = _accountIdentifier;
    final reportedAccount = purchase.accountIdentifier;
    if (expectedAccount == null ||
        (reportedAccount != null &&
            reportedAccount.toLowerCase() != expectedAccount.toLowerCase())) {
      _fail('This purchase belongs to a different Groovkin account.');
      return;
    }
    final key = purchase.deliveryKey;
    if (_deliveredThisSession.contains(key) || !_deliveriesInFlight.add(key)) {
      return;
    }
    final session = _session;
    final accountId = _accountId!;
    phase = NativeBillingPhase.verifying;
    message = 'Verifying the purchase with Groovkin...';
    errorMessage = null;
    _notify();
    try {
      final outcome = await _verifyPurchase(purchase);
      if (!_isCurrent(session, accountId)) return;
      final delivered = outcome.isSuccess ||
          outcome.problem?.verificationStatus == 'verified';
      if (!delivered) {
        _fail(outcome.problem?.message ??
            'Groovkin could not verify this purchase.');
        return;
      }
      if (purchase.pendingCompletePurchase) {
        try {
          await store.complete(purchase);
        } catch (_) {
          if (!_isCurrent(session, accountId)) return;
          errorMessage =
              'The purchase was verified, but the store transaction still needs to be finalized.';
        }
      }
      _deliveredThisSession.add(key);
      await _refreshAuthoritativeState();
      if (!_isCurrent(session, accountId)) return;
      if (isPremium) {
        phase = NativeBillingPhase.active;
        message = 'Premium Analytics is active.';
      } else {
        phase = products.isEmpty
            ? NativeBillingPhase.unavailable
            : NativeBillingPhase.ready;
        message = outcome.isSuccess
            ? 'The purchase was verified, but Premium is not active.'
            : outcome.problem?.message;
      }
      _notify();
    } finally {
      _deliveriesInFlight.remove(key);
    }
  }

  Future<SubscriptionOutcome<SubscriptionVerification>> _verifyPurchase(
    NativePurchaseEvent purchase,
  ) {
    if (store.platform == NativeStorePlatform.googlePlay) {
      return backend.verifyGoogle(
        GoogleVerifyRequest(
          purchaseToken: purchase.purchaseToken ?? '',
          productId: purchase.productId,
        ),
      );
    }
    final signed = purchase.signedTransaction;
    return backend.verifyApple(
      AppleVerifyRequest(
        signedTransaction:
            signed != null && looksLikeCompactJws(signed) ? signed : null,
        transactionId: purchase.transactionId,
      ),
    );
  }

  Future<void> _refreshAuthoritativeState() async {
    final session = _session;
    final accountId = _accountId;
    if (accountId == null) return;
    final outcome = await backend.fetchStatus();
    if (!_isCurrent(session, accountId)) return;
    if (outcome.isSuccess) {
      status = outcome.value;
    } else {
      errorMessage = outcome.problem?.message ??
          'Subscription status could not be confirmed.';
    }
    await backend.refreshAnalyticsAccess();
  }

  bool _isKnownProduct(String productId) {
    return _platformCatalogPlans.any((plan) {
      return store.platform == NativeStorePlatform.googlePlay
          ? plan.googleProductId == productId
          : plan.appleProductId == productId;
    });
  }

  void _defer(NativePurchaseEvent purchase) {
    if (_deferredPurchases.any(
      (candidate) => candidate.deliveryKey == purchase.deliveryKey,
    )) {
      return;
    }
    _deferredPurchases.add(purchase);
  }

  Future<void> _replayDeferred() async {
    if (_deferredPurchases.isEmpty) return;
    final pending = List<NativePurchaseEvent>.from(_deferredPurchases);
    _deferredPurchases.clear();
    for (final purchase in pending) {
      await _handlePurchase(purchase);
    }
  }

  bool _isCurrent(int session, String accountId) =>
      session == _session && accountId == _accountId &&
      (_sessionIdentity == null ||
          (API().sp.read('role')?.toString() == 'eventOrganizer' &&
              _sessionIdentity == '$accountId:${API().sp.read('token')}'));

  String _safeStoreError(Object error) {
    final text = error.toString().trim();
    if (text.isEmpty || text.length > 240) {
      return 'The store could not complete this request.';
    }
    return text.replaceFirst(RegExp(r'^(Exception|StateError):\s*'), '');
  }

  void _fail(String error) {
    phase = NativeBillingPhase.failure;
    errorMessage = error;
    message = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_purchaseSubscription?.cancel());
    _purchaseSubscription = null;
    super.dispose();
  }
}
