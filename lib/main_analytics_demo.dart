import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:groovkin/analytics/demo/analytics_demo_app.dart';
import 'package:groovkin/analytics/demo/analytics_offline_demo.dart';

/// Debug-only entry point for the offline Analytics UI demo.
///
/// Launch on the emulator:
/// flutter run -d emulator-5554 -t lib/main_analytics_demo.dart
///   --dart-define=DISCOVERY_V2_ENABLED=true
///   --dart-define=ANALYTICS_OFFLINE_DEMO=true
///
/// This file does not call Firebase, RevenueCat, sockets, or the production
/// API client. Release builds and launches without the opt-in flag stop at
/// the blocked screen.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final allowed = analyticsOfflineDemoAllowed(
    debugMode: kDebugMode,
    optedIn: kAnalyticsOfflineDemo,
  );
  runApp(
    allowed ? const AnalyticsDemoApp() : const AnalyticsDemoBlockedApp(),
  );
}
