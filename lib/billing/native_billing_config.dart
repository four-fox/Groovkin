enum GroovkinBillingMode { disabled, native, revenueCatLegacy }

abstract final class NativeBillingConfig {
  static const defineName = 'GROOVKIN_BILLING_MODE';

  static GroovkinBillingMode get mode => parse(
        const String.fromEnvironment(defineName, defaultValue: 'disabled'),
      );

  static bool get nativeSelected => mode == GroovkinBillingMode.native;

  static bool get legacyRevenueCatSelected =>
      mode == GroovkinBillingMode.revenueCatLegacy;

  static GroovkinBillingMode parse(String value) {
    return switch (value.trim().toLowerCase()) {
      'native' => GroovkinBillingMode.native,
      'revenuecat_legacy' => GroovkinBillingMode.revenueCatLegacy,
      _ => GroovkinBillingMode.disabled,
    };
  }
}
