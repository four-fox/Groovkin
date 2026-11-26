import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:groovkin/config/groovkin_environment.dart';

/// Fail-closed Stripe policy for this process.
///
/// Production keeps the existing payment flow. Staging, mock, and the
/// debug/profile fail-closed environment never reach the Stripe SDK.
class StripeSafety {
  static const unavailableMessage = 'Unavailable in this test environment.';

  static bool get allowed =>
      GroovkinEnvironment.current.runtime == GroovkinRuntime.production;

  static bool isLivePublishableKey(String key) =>
      key.trim().startsWith('pk_live_');

  /// Throws [StripeConfigException] before any Stripe SDK work.
  ///
  /// A live publishable key is rejected in every non-production runtime,
  /// including when the rest of the key would otherwise be well formed.
  static void ensureAllowed({String? publishableKey}) {
    final key = publishableKey?.trim() ?? '';
    if (key.isNotEmpty && isLivePublishableKey(key) && !allowed) {
      throw const StripeConfigException(unavailableMessage);
    }
    if (!allowed) {
      throw const StripeConfigException(unavailableMessage);
    }
  }
}
