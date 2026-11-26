import 'package:groovkin/config/groovkin_environment.dart';

/// Shown when a social provider cannot run in staging or mock.
const unavailableInTestEnvironment = 'Unavailable in this test environment.';

/// Staging and mock keep [GroovkinEnvironment.allowsFirebase] false.
/// Callers return immediately when [block] is true, before any provider SDK.
class AuthEnvironmentGuard {
  static bool recordAttempts = false;
  static final List<String> _attempts = <String>[];

  static List<String> get attempts => List<String>.unmodifiable(_attempts);

  static void resetForTests() {
    recordAttempts = false;
    _attempts.clear();
  }

  /// True when [entryPoint] must not call Firebase or a social SDK.
  static bool block(String entryPoint) {
    final blocked = !GroovkinEnvironment.current.allowsFirebase;
    if (recordAttempts) {
      _attempts.add(blocked ? 'blocked:$entryPoint' : 'allowed:$entryPoint');
    }
    return blocked;
  }
}

/// Production leaves every callback null and uses the real SDKs.
/// Tests install callbacks that record entry and do not call those SDKs.
class AuthPlatform {
  AuthPlatform({
    this.onGoogle,
    this.onFacebook,
    this.onApple,
    this.onGoogleSignOut,
    this.onFirebaseSignOut,
  });

  static final AuthPlatform live = AuthPlatform();
  static AuthPlatform current = live;

  static void resetForTests() {
    current = live;
  }

  final Future<void> Function()? onGoogle;
  final Future<void> Function()? onFacebook;
  final Future<void> Function()? onApple;
  final Future<void> Function()? onGoogleSignOut;
  final Future<void> Function()? onFirebaseSignOut;
}
