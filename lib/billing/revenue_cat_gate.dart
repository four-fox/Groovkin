import 'package:groovkin/config/groovkin_environment.dart';

/// Decides whether a purchase-SDK entry point may run.
///
/// Staging and mock keep [GroovkinEnvironment.allowsRevenueCat] false.
/// Callers return immediately when [block] is true, before any
/// `Purchases` method. Recording is for tests and stays off in the app.
class RevenueCatGate {
  static bool recordAttempts = false;
  static final List<String> _attempts = <String>[];

  static List<String> get attempts => List<String>.unmodifiable(_attempts);

  static void resetForTests() {
    recordAttempts = false;
    _attempts.clear();
  }

  /// True when [entryPoint] must not call the RevenueCat SDK.
  static bool block(String entryPoint) {
    final blocked = !GroovkinEnvironment.current.allowsRevenueCat;
    if (recordAttempts) {
      _attempts.add(blocked ? 'blocked:$entryPoint' : 'allowed:$entryPoint');
    }
    return blocked;
  }
}
