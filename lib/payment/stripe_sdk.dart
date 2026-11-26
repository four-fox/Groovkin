import 'package:flutter/foundation.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:groovkin/payment/stripe_safety.dart';

/// Boundary in front of `flutter_stripe`.
///
/// The app uses [FlutterStripeSdk]. Tests replace [instance] so a payment
/// flow can be observed without configuring Stripe or contacting it.
abstract class StripeSdk {
  static StripeSdk _instance = FlutterStripeSdk();

  static StripeSdk get instance => _instance;

  @visibleForTesting
  static void replaceForTests(StripeSdk sdk) {
    _instance = sdk;
  }

  @visibleForTesting
  static void resetForTests() {
    _instance = FlutterStripeSdk();
  }

  Future<void> applySettings({
    required String publishableKey,
    required String urlScheme,
  });

  Future<void> initPaymentSheet({
    required SetupPaymentSheetParameters parameters,
  });

  Future<void> presentPaymentSheet();

  Future<void> handleNextAction(
    String clientSecret, {
    required String returnURL,
  });

  Future<void> resetPaymentSheetCustomer();
}

class FlutterStripeSdk implements StripeSdk {
  @override
  Future<void> applySettings({
    required String publishableKey,
    required String urlScheme,
  }) async {
    StripeSafety.ensureAllowed(publishableKey: publishableKey);
    Stripe.publishableKey = publishableKey;
    Stripe.urlScheme = urlScheme;
    await Stripe.instance.applySettings();
  }

  @override
  Future<void> initPaymentSheet({
    required SetupPaymentSheetParameters parameters,
  }) {
    StripeSafety.ensureAllowed();
    return Stripe.instance.initPaymentSheet(
      paymentSheetParameters: parameters,
    );
  }

  @override
  Future<void> presentPaymentSheet() {
    StripeSafety.ensureAllowed();
    return Stripe.instance.presentPaymentSheet();
  }

  @override
  Future<void> handleNextAction(
    String clientSecret, {
    required String returnURL,
  }) {
    StripeSafety.ensureAllowed();
    return Stripe.instance.handleNextAction(
      clientSecret,
      returnURL: returnURL,
    );
  }

  @override
  Future<void> resetPaymentSheetCustomer() {
    StripeSafety.ensureAllowed();
    return Stripe.instance.resetPaymentSheetCustomer();
  }
}
