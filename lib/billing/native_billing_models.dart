import 'package:flutter/foundation.dart';
import 'package:groovkin/billing/organizer_subscription_models.dart';

enum NativeStorePlatform { googlePlay, appStore, unsupported }

enum NativePurchaseState { pending, purchased, restored, canceled, failed }

enum NativeBillingPhase {
  disabled,
  loading,
  unavailable,
  ready,
  purchasing,
  pending,
  verifying,
  active,
  failure,
}

@immutable
class AndroidOfferCandidate<T> {
  const AndroidOfferCandidate({
    required this.basePlanId,
    required this.offerId,
    required this.value,
  });

  final String basePlanId;
  final String? offerId;
  final T value;
}

/// Selects only the configured base plan. An explicitly configured offer must
/// match exactly; otherwise the regular base plan is preferred. If Google only
/// returns eligible discounted offers, the first eligible offer is used.
AndroidOfferCandidate<T>? selectAndroidOffer<T>(
  Iterable<AndroidOfferCandidate<T>> candidates, {
  required String basePlanId,
  String? offerId,
}) {
  final matches = candidates
      .where((candidate) => candidate.basePlanId == basePlanId)
      .toList(growable: false);
  if (matches.isEmpty) return null;
  if (offerId != null && offerId.isNotEmpty) {
    for (final candidate in matches) {
      if (candidate.offerId == offerId) return candidate;
    }
    return null;
  }
  for (final candidate in matches) {
    if (candidate.offerId == null || candidate.offerId!.isEmpty) {
      return candidate;
    }
  }
  return matches.first;
}

bool looksLikeCompactJws(String value) {
  final parts = value.trim().split('.');
  return parts.length == 3 && parts.every((part) => part.isNotEmpty);
}

@immutable
class NativeStoreProduct {
  const NativeStoreProduct({
    required this.planCode,
    required this.period,
    required this.name,
    required this.productId,
    required this.localizedPrice,
    required this.currencyCode,
    required this.renewalDescription,
    required this.storeHandle,
    this.basePlanId,
    this.offerId,
    this.offerToken,
  });

  final String planCode;
  final String period;
  final String name;
  final String productId;
  final String localizedPrice;
  final String currencyCode;
  final String renewalDescription;
  final Object storeHandle;
  final String? basePlanId;
  final String? offerId;
  final String? offerToken;
}

@immutable
class NativePurchaseEvent {
  const NativePurchaseEvent({
    required this.state,
    required this.productId,
    required this.storeHandle,
    required this.pendingCompletePurchase,
    this.purchaseId,
    this.purchaseToken,
    this.signedTransaction,
    this.transactionId,
    this.accountIdentifier,
    this.errorMessage,
  });

  final NativePurchaseState state;
  final String productId;
  final String? purchaseId;
  final String? purchaseToken;
  final String? signedTransaction;
  final String? transactionId;
  final String? accountIdentifier;
  final String? errorMessage;
  final bool pendingCompletePurchase;
  final Object storeHandle;

  String get deliveryKey {
    final identity = purchaseToken ?? transactionId ?? purchaseId ?? '';
    return '${state.name}:$productId:$identity';
  }
}

abstract class NativeBillingStore {
  NativeStorePlatform get platform;

  Stream<List<NativePurchaseEvent>> get purchaseStream;

  Future<bool> isAvailable();

  Future<List<NativeStoreProduct>> queryProducts(
    List<SubscriptionCatalogPlan> catalogPlans,
  );

  Future<bool> buy(
    NativeStoreProduct product, {
    required String accountIdentifier,
  });

  Future<void> restore({required String accountIdentifier});

  Future<void> complete(NativePurchaseEvent purchase);
}
