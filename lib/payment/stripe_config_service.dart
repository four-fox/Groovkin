import 'package:flutter/foundation.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:groovkin/payment/stripe_safety.dart';
import 'package:groovkin/payment/stripe_sdk.dart';

class StripeConfigService {
  static const returnUrl = 'groovkin://stripe-redirect';

  /// Cached locally because reading [Stripe.publishableKey] throws
  /// [StripeConfigException] when the key has never been set.
  String? _configuredPublishableKey;

  Future<void> configureStripe({
    required String publishableKey,
  }) async {
    final key = publishableKey.trim();
    // Reject live keys and every non-production runtime before the SDK.
    StripeSafety.ensureAllowed(publishableKey: key);
    if (!_isValidPublishableKey(key)) {
      throw StripeConfigException(
        'Publishable key is missing or invalid. Payment setup is temporarily unavailable.',
      );
    }

    // Skip applySettings only when this exact key is already configured.
    // Never compare against Stripe.publishableKey before it has been set —
    // the getter throws "Publishable key is not set".
    if (_configuredPublishableKey == key) {
      return;
    }

    StripeSafety.ensureAllowed(publishableKey: key);
    await StripeSdk.instance.applySettings(
      publishableKey: key,
      urlScheme: 'groovkin',
    );
    _configuredPublishableKey = key;

    if (kDebugMode) {
      debugPrint(
        '[Stripe] Configured publishable key '
        '${key.substring(0, key.length < 12 ? key.length : 12)}...',
      );
    }
  }

  /// Logout cleanup. Staging and mock skip the SDK so session reset
  /// cannot throw from an uninitialized PaymentSheet.
  Future<void> resetCustomer() async {
    if (!StripeSafety.allowed) return;
    StripeSafety.ensureAllowed();
    await StripeSdk.instance.resetPaymentSheetCustomer();
  }

  static bool _isValidPublishableKey(String key) {
    return key.startsWith('pk_test_') || key.startsWith('pk_live_');
  }
}
