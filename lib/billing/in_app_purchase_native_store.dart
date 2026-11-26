import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:groovkin/billing/native_billing_models.dart';
import 'package:groovkin/billing/organizer_subscription_models.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';

class InAppPurchaseNativeStore implements NativeBillingStore {
  InAppPurchaseNativeStore({InAppPurchase? client}) : _client = client;

  InAppPurchase? _client;

  InAppPurchase get _billing => _client ??= InAppPurchase.instance;

  @override
  NativeStorePlatform get platform {
    if (kIsWeb) return NativeStorePlatform.unsupported;
    if (Platform.isAndroid) return NativeStorePlatform.googlePlay;
    if (Platform.isIOS) return NativeStorePlatform.appStore;
    return NativeStorePlatform.unsupported;
  }

  @override
  Stream<List<NativePurchaseEvent>> get purchaseStream =>
      _billing.purchaseStream.map(
        (purchases) => purchases.map(_purchaseEvent).toList(growable: false),
      );

  @override
  Future<bool> isAvailable() async {
    if (platform == NativeStorePlatform.unsupported) return false;
    return _billing.isAvailable();
  }

  @override
  Future<List<NativeStoreProduct>> queryProducts(
    List<SubscriptionCatalogPlan> catalogPlans,
  ) async {
    final identifiers = <String>{};
    for (final plan in catalogPlans) {
      final id = platform == NativeStorePlatform.googlePlay
          ? plan.googleProductId
          : plan.appleProductId;
      if (id != null && id.isNotEmpty) identifiers.add(id);
    }
    if (identifiers.isEmpty) return const [];

    final response = await _billing.queryProductDetails(identifiers);
    if (response.error != null) {
      throw StateError(
        response.error!.message.isEmpty
            ? 'The store product catalog could not be loaded.'
            : response.error!.message,
      );
    }

    return switch (platform) {
      NativeStorePlatform.googlePlay =>
        _androidProducts(catalogPlans, response.productDetails),
      NativeStorePlatform.appStore =>
        _appleProducts(catalogPlans, response.productDetails),
      NativeStorePlatform.unsupported => const [],
    };
  }

  List<NativeStoreProduct> _androidProducts(
    List<SubscriptionCatalogPlan> plans,
    List<ProductDetails> details,
  ) {
    final products = <NativeStoreProduct>[];
    for (final plan in plans) {
      final productId = plan.googleProductId;
      final basePlanId = plan.googleBasePlanId;
      if (!plan.googleAvailable || productId == null || basePlanId == null) {
        continue;
      }
      final candidates = <AndroidOfferCandidate<GooglePlayProductDetails>>[];
      for (final detail in details.whereType<GooglePlayProductDetails>()) {
        if (detail.id != productId || detail.subscriptionIndex == null)
          continue;
        final offers = detail.productDetails.subscriptionOfferDetails;
        final index = detail.subscriptionIndex!;
        if (offers == null || index >= offers.length) continue;
        final offer = offers[index];
        candidates.add(
          AndroidOfferCandidate(
            basePlanId: offer.basePlanId,
            offerId: offer.offerId,
            value: detail,
          ),
        );
      }
      final selected = selectAndroidOffer(
        candidates,
        basePlanId: basePlanId,
        offerId: plan.googleOfferId,
      );
      if (selected == null) continue;
      final detail = selected.value;
      final offer = detail
          .productDetails.subscriptionOfferDetails![detail.subscriptionIndex!];
      products.add(
        NativeStoreProduct(
          planCode: plan.code ?? plan.period ?? productId,
          period: plan.period ?? '',
          name: plan.name ?? detail.title,
          productId: productId,
          localizedPrice: detail.price,
          currencyCode: detail.currencyCode,
          renewalDescription: _androidRenewalDescription(
            offer.pricingPhases,
            plan.period,
          ),
          basePlanId: offer.basePlanId,
          offerId: offer.offerId,
          offerToken: offer.offerIdToken,
          storeHandle: detail,
        ),
      );
    }
    return products;
  }

  List<NativeStoreProduct> _appleProducts(
    List<SubscriptionCatalogPlan> plans,
    List<ProductDetails> details,
  ) {
    final products = <NativeStoreProduct>[];
    for (final plan in plans) {
      final productId = plan.appleProductId;
      if (!plan.appleAvailable || productId == null) continue;
      ProductDetails? detail;
      for (final candidate in details) {
        if (candidate.id == productId) {
          detail = candidate;
          break;
        }
      }
      if (detail == null) continue;
      products.add(
        NativeStoreProduct(
          planCode: plan.code ?? plan.period ?? productId,
          period: plan.period ?? '',
          name: plan.name ?? detail.title,
          productId: productId,
          localizedPrice: detail.price,
          currencyCode: detail.currencyCode,
          renewalDescription:
              '${detail.price} per ${_periodLabel(plan.period)}. Renews automatically until canceled.',
          storeHandle: detail,
        ),
      );
    }
    return products;
  }

  String _androidRenewalDescription(
    List<PricingPhaseWrapper> phases,
    String? fallbackPeriod,
  ) {
    if (phases.isEmpty) {
      return 'Renews every ${_periodLabel(fallbackPeriod)} until canceled.';
    }
    final descriptions = <String>[];
    for (final phase in phases) {
      final cycles = phase.billingCycleCount;
      final cycleText = cycles > 1 ? ' for $cycles cycles' : '';
      descriptions.add(
        '${phase.formattedPrice} every ${_isoPeriodLabel(phase.billingPeriod)}$cycleText',
      );
    }
    return '${descriptions.join(', then ')}. Renews automatically until canceled.';
  }

  String _isoPeriodLabel(String period) {
    return switch (period.toUpperCase()) {
      'P1W' => 'week',
      'P1M' => 'month',
      'P3M' => '3 months',
      'P6M' => '6 months',
      'P1Y' => 'year',
      _ => period,
    };
  }

  String _periodLabel(String? period) {
    return switch (period?.toLowerCase()) {
      'month' || 'monthly' => 'month',
      'year' || 'annual' || 'yearly' => 'year',
      final value when value != null && value.isNotEmpty => value,
      _ => 'billing period',
    };
  }

  @override
  Future<bool> buy(
    NativeStoreProduct product, {
    required String accountIdentifier,
  }) {
    final details = product.storeHandle as ProductDetails;
    final PurchaseParam purchaseParam;
    if (platform == NativeStorePlatform.googlePlay) {
      purchaseParam = GooglePlayPurchaseParam(
        productDetails: details,
        applicationUserName: accountIdentifier,
        offerToken: product.offerToken,
      );
    } else if (platform == NativeStorePlatform.appStore) {
      purchaseParam = Sk2PurchaseParam(
        productDetails: details,
        applicationUserName: accountIdentifier,
      );
    } else {
      return Future.value(false);
    }
    return _billing.buyNonConsumable(purchaseParam: purchaseParam);
  }

  @override
  Future<void> restore({required String accountIdentifier}) {
    return _billing.restorePurchases(applicationUserName: accountIdentifier);
  }

  @override
  Future<void> complete(NativePurchaseEvent purchase) {
    return _billing.completePurchase(purchase.storeHandle as PurchaseDetails);
  }

  NativePurchaseEvent _purchaseEvent(PurchaseDetails purchase) {
    final state = switch (purchase.status) {
      PurchaseStatus.pending => NativePurchaseState.pending,
      PurchaseStatus.purchased => NativePurchaseState.purchased,
      PurchaseStatus.restored => NativePurchaseState.restored,
      PurchaseStatus.canceled => NativePurchaseState.canceled,
      PurchaseStatus.error => NativePurchaseState.failed,
    };
    String? accountIdentifier;
    String? purchaseToken;
    String? signedTransaction;
    String? transactionId;
    if (purchase is GooglePlayPurchaseDetails) {
      purchaseToken = purchase.verificationData.serverVerificationData;
      accountIdentifier = purchase.billingClientPurchase.obfuscatedAccountId;
    } else {
      transactionId = purchase.purchaseID;
      final serverData = purchase.verificationData.serverVerificationData;
      if (purchase is SK2PurchaseDetails) {
        accountIdentifier = purchase.appAccountToken;
        if (looksLikeCompactJws(serverData)) signedTransaction = serverData;
      }
    }
    return NativePurchaseEvent(
      state: state,
      productId: purchase.productID,
      purchaseId: purchase.purchaseID,
      purchaseToken: purchaseToken,
      signedTransaction: signedTransaction,
      transactionId: transactionId,
      accountIdentifier: accountIdentifier,
      errorMessage: purchase.error?.message,
      pendingCompletePurchase: purchase.pendingCompletePurchase,
      storeHandle: purchase,
    );
  }
}
