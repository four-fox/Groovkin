import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovkin/analytics/advanced_analytics_models.dart';
import 'package:groovkin/analytics/demo/analytics_demo_app.dart';
import 'package:groovkin/analytics/demo/analytics_offline_demo.dart';
import 'package:syncfusion_flutter_charts/charts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('offline demo stays closed unless a debug build opts in', () {
    expect(kAnalyticsOfflineDemo, isFalse);
    expect(
      analyticsOfflineDemoAllowed(debugMode: false, optedIn: true),
      isFalse,
    );
    expect(
      analyticsOfflineDemoAllowed(debugMode: true, optedIn: false),
      isFalse,
    );
    expect(
      analyticsOfflineDemoAllowed(debugMode: true, optedIn: true),
      isTrue,
    );
    expect(
      () => AnalyticsOfflineGateway(
        scenario: AnalyticsDemoScenario.basicFree,
      ),
      throwsUnsupportedError,
    );
  });

  test('demo sources do not call production network, auth, or billing', () {
    const paths = [
      'lib/main_analytics_demo.dart',
      'lib/analytics/demo/analytics_demo_app.dart',
      'lib/analytics/demo/analytics_offline_demo.dart',
    ];
    for (final path in paths) {
      final source = File(path).readAsStringSync();
      expect(source, isNot(contains('API(')), reason: path);
      expect(source, isNot(contains('firebase')), reason: path);
      expect(source, isNot(contains('purchases_flutter')), reason: path);
      expect(source, isNot(contains('package:groovkin/main.dart')), reason: path);
      expect(source, isNot(contains('OrganizerAnalyticsRepository(')), reason: path);
      expect(source, isNot(contains('groovkin.gologonow.app')), reason: path);
      expect(source, isNot(contains('https://')), reason: path);
    }
  });

  test('premium is a fake access field and trend dates are not summed', () async {
    final locked = AnalyticsOfflineGateway(
      scenario: AnalyticsDemoScenario.advancedLocked,
      enabled: true,
    );
    final lockedAccess = await locked.fetchAccess();
    expect(lockedAccess.value!.canAccessPremium, isFalse);
    expect(locked.calls, ['access']);

    final allowed = AnalyticsOfflineGateway(
      scenario: AnalyticsDemoScenario.trendsRecorded,
      enabled: true,
    );
    final access = await allowed.fetchAccess();
    expect(access.value!.canAccessBasic, isTrue);
    expect(access.value!.canAccessPremium, isTrue);
    expect(access.value!.premiumPurchaseAvailable, isFalse);

    final trend = await allowed.fetchAdvancedTrend(
      AdvancedRange.last7Days,
      'unique_viewers',
    );
    final value = trend.value!;
    final daily = value.series.fold<int>(0, (sum, point) => sum + point.value!);
    expect(daily, 27);
    expect(value.periodValue, 11);
    expect(value.series.first.bucket, '2026-11-07');
    expect(value.series.last.bucket, '2026-11-13');
    expect(value.chartSummary, contains('2026-11-07'));
    expect(value.chartSummary, contains('2026-11-13'));
    expect(value.chartSummary, contains('11 distinct viewers'));
    expect(value.chartSummary, isNot(contains('27')));
    expect(value.chartSummary.toLowerCase(), isNot(contains('add up')));
  });

  testWidgets('the demo is blocked without the opt-in flag', (tester) async {
    await tester.pumpWidget(const AnalyticsDemoApp());
    expect(find.textContaining('Analytics offline demo is disabled'), findsOneWidget);
    expect(find.byKey(const Key('analytics-demo-banner')), findsNothing);
    expect(find.text('Basic analytics'), findsNothing);
  });

  testWidgets('free basic screen is labeled test data and has no purchase',
      (tester) async {
    _tall(tester);
    await tester.pumpWidget(const AnalyticsDemoApp(enabled: true));
    await tester.pump();
    expect(find.text('TEST DATA / OFFLINE DEMO'), findsOneWidget);
    await tester.tap(find.byKey(const Key('demo-scenario-basicFree')));
    await _settleCharts(tester);
    expect(find.text('Basic analytics'), findsOneWidget);
    expect(find.text('Purchases are currently unavailable.'), findsOneWidget);
    expect(find.text('Jazz Night at The Lantern'), findsOneWidget);
    expect(find.textContaining('Subscribe'), findsNothing);
    expect(find.textContaining('Buy Premium'), findsNothing);
  });

  testWidgets('recorded trends keep the backend calendar dates', (tester) async {
    _tall(tester);
    await tester.pumpWidget(const AnalyticsDemoApp(enabled: true));
    await tester.pump();
    await tester.scrollUntilVisible(
      find.byKey(const Key('demo-scenario-trendsRecorded')),
      300,
    );
    await tester.tap(find.byKey(const Key('demo-scenario-trendsRecorded')));
    await _settleCharts(tester);
    expect(find.text('TEST DATA / OFFLINE DEMO'), findsWidgets);
    expect(find.textContaining('not the sum of the days'), findsWidgets);
    final chart = tester.widget<SfCartesianChart>(find.byType(SfCartesianChart));
    expect(chart.primaryXAxis, isA<CategoryAxis>());
    final series = chart.series.single as AreaSeries<TrendPoint, String>;
    expect(series.xValueMapper!(series.dataSource!.first, 0), '2026-11-07');
    expect(series.xValueMapper!(series.dataSource!.last, 0), '2026-11-13');
    final summary = tester.getSemantics(find.byKey(const Key('advanced-trend-chart')));
    expect(summary.label, contains('2026-11-07'));
    expect(summary.label, contains('11 distinct viewers'));
    expect(summary.label, isNot(contains('27')));
  });

  testWidgets('light theme still shows the offline banner', (tester) async {
    await tester.pumpWidget(const AnalyticsDemoApp(enabled: true));
    await tester.pump();
    await tester.tap(find.byKey(const Key('demo-theme-light')));
    await tester.pump();
    expect(find.text('TEST DATA / OFFLINE DEMO'), findsOneWidget);
    final banner = tester.widget<Text>(find.text('TEST DATA / OFFLINE DEMO'));
    expect(banner.style?.color, const Color(0xFFFFF3A6));
  });
}

Future<void> _settleCharts(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(seconds: 2));
  await tester.pump();
}

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}
