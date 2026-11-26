import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:groovkin/View/authView/autController.dart';
import 'package:groovkin/analytics/advanced_analytics_controller.dart';
import 'package:groovkin/analytics/advanced_analytics_models.dart';
import 'package:groovkin/Components/colors.dart';
import 'package:groovkin/analytics/advanced_analytics_view.dart';
import 'package:groovkin/analytics/advanced_analytics_widgets.dart';
import 'package:syncfusion_flutter_charts/charts.dart';
import 'package:groovkin/analytics/organizer_analytics_controller.dart';
import 'package:groovkin/analytics/organizer_analytics_models.dart';
import 'package:groovkin/analytics/organizer_analytics_repository.dart';
import 'package:groovkin/analytics/organizer_analytics_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('advanced contract parsing', () {
    test('parses overview recorded counts, nulls, rates, and audience actions',
        () {
      final overview = AdvancedOverview.tryParseEnvelope(_envelope(_overviewData()))!;
      expect(overview.timezone, 'UTC');
      expect(overview.recorded.detailViews, 3);
      expect(overview.recorded.uniqueViewers, 2);
      expect(overview.recorded.searchImpressions, 0);
      expect(overview.recorded.searchOpens, isNull);
      expect(overview.recorded.recommendationRate, 0.5);
      expect(overview.recorded.searchRate, isNull);
      expect(
        overview.coverage['search_opens']!.status,
        CoverageStatus.awaitingMobileIntegration,
      );
      expect(overview.coverage['search_opens']!.trackingIntegrated, isFalse);
      expect(
        overview.coverage['search_impressions']!.status,
        CoverageStatus.noMeasuredActivity,
      );
      expect(overview.goingUsersCurrent, 1);
      expect(overview.interestedUsersCurrent, 4);
      expect(overview.unavailable.keys, contains('ticket_sales'));
      expect(AdvancedOverview.tryParseEnvelope({'status': true, 'data': null}),
          isNull);
    });

    test('null coverage is never shown as zero and zero stays a real zero', () {
      const awaiting = MetricCoverage(
        status: CoverageStatus.awaitingMobileIntegration,
        trackingIntegrated: false,
      );
      const idle = MetricCoverage(
        status: CoverageStatus.noMeasuredActivity,
        trackingIntegrated: true,
      );
      const measured = MetricCoverage(status: CoverageStatus.measured);

      final pending = describeAdvancedCount(null, awaiting);
      expect(pending.kind, MetricDisplayKind.trackingUnavailable);
      expect(pending.text, isNot('0'));
      expect(pending.caption, 'Tracking data not yet available');

      final zero = describeAdvancedCount(0, idle);
      expect(zero.kind, MetricDisplayKind.value);
      expect(zero.text, '0');
      expect(zero.caption, 'No activity in this range');

      expect(describeAdvancedCount(1234, measured).text, '1,234');
      expect(describeAdvancedCount(null, measured).hasValue, isFalse);
    });

    test('rates come from the backend and null rates are explained', () {
      expect(describeAdvancedRate(0.5).text, '50.0%');
      expect(describeAdvancedRate(0.1234).text, '12.3%');
      final pending = describeAdvancedRate(
        null,
        opensCoverage: const MetricCoverage(
          status: CoverageStatus.awaitingMobileIntegration,
        ),
      );
      expect(pending.kind, MetricDisplayKind.trackingUnavailable);
      final noImpressions = describeAdvancedRate(
        null,
        impressions: 0,
        impressionsCoverage:
            const MetricCoverage(status: CoverageStatus.noMeasuredActivity),
        opensCoverage:
            const MetricCoverage(status: CoverageStatus.noMeasuredActivity),
      );
      expect(noImpressions.hasValue, isFalse);
      expect(noImpressions.caption, 'No impressions in this range');
      expect(noImpressions.text, isNot(contains('%')));
    });

    test('trend dates stay on the backend calendar day in any time zone', () {
      const bucket = '2026-11-05';
      expect(trendCategoryLabel(bucket), bucket);
      expect(trendCategoryLabel('2026-11-05T00:00:00Z'), isNull);
      final chartDay = TrendPoint(bucket: bucket).day!;
      expect(chartDay.isUtc, isFalse);
      expect(
        [chartDay.year, chartDay.month, chartDay.day],
        [2026, 11, 5],
      );
      final rendered = DateTime.fromMillisecondsSinceEpoch(
        chartDay.millisecondsSinceEpoch,
      );
      expect(
        [rendered.year, rendered.month, rendered.day],
        [2026, 11, 5],
      );
      final utcMidnight = DateTime.parse('${bucket}T00:00:00Z');
      final shifted = DateTime.fromMillisecondsSinceEpoch(
        utcMidnight.millisecondsSinceEpoch,
      );
      final shiftedLabel =
          '${shifted.year.toString().padLeft(4, '0')}-'
          '${shifted.month.toString().padLeft(2, '0')}-'
          '${shifted.day.toString().padLeft(2, '0')}';
      expect(trendCategoryLabel(bucket), bucket);
      if (shiftedLabel != bucket) {
        expect(trendCategoryLabel(bucket), isNot(shiftedLabel));
      }
    });

    test('unique viewer summary never adds the daily counts', () {
      final trend = AdvancedTrend(
        metric: 'unique_viewers',
        periodValue: 6,
        coverage: const MetricCoverage(status: CoverageStatus.measured),
        series: const [
          TrendPoint(bucket: '2026-11-05', value: 5),
          TrendPoint(bucket: '2026-11-06', value: 4),
        ],
      );
      expect(trend.chartSummary, contains('from 2026-11-05 to 2026-11-06'));
      expect(trend.chartSummary, contains('Highest day 2026-11-05 with 5'));
      expect(trend.chartSummary, contains('6 distinct viewers'));
      expect(trend.chartSummary, isNot(contains('9')));
      expect(trend.chartSummary.toLowerCase(), isNot(contains('add up')));

      final withoutPeriod = AdvancedTrend(
        metric: 'unique_viewers',
        coverage: const MetricCoverage(status: CoverageStatus.measured),
        series: trend.series,
      );
      expect(withoutPeriod.chartSummary, contains('Highest day 2026-11-05'));
      expect(
        withoutPeriod.chartSummary,
        contains('not added into a range total'),
      );
      expect(withoutPeriod.chartSummary, isNot(contains('9')));
      expect(withoutPeriod.chartSummary, isNot(contains('distinct viewers')));
    });

    test('trend keeps period_value instead of summing daily uniques', () {
      final trend = AdvancedTrend.tryParseEnvelope(
        _envelope(_trendData('unique_viewers')),
      )!;
      final dailySum =
          trend.series.fold<int>(0, (sum, point) => sum + point.value!);
      expect(dailySum, 3);
      expect(trend.periodValue, 2);
      expect(trendCategoryLabel('2026-06-15'), '2026-06-15');
      expect(trend.series.first.day, DateTime(2026, 6, 15));
      expect(trend.series.first.day!.isUtc, isFalse);
      final rendered = DateTime.fromMillisecondsSinceEpoch(
        trend.series.first.day!.millisecondsSinceEpoch,
      );
      expect(rendered.year, 2026);
      expect(rendered.month, 6);
      expect(rendered.day, 15);
      expect(trend.chartSummary, contains('2026-06-15'));
      expect(trend.chartSummary, contains('2026-06-16'));
      expect(trend.chartSummary, contains('Highest day 2026-06-15 with 2'));
      expect(trend.chartSummary, contains('2 distinct viewers in this range'));
      expect(trend.chartSummary, contains('not added together'));
      expect(trend.chartSummary, isNot(contains('3')));
      expect(trend.chartSummary.toLowerCase(), isNot(contains('add up')));

      final awaiting = AdvancedTrend.tryParseEnvelope(
        _envelope({
          'timezone': 'UTC',
          'metric': 'search_opens',
          'bucket': 'day',
          'coverage': {
            'status': 'awaiting_mobile_integration',
            'tracking_integrated': false,
          },
          'period_value': null,
          'series': [],
        }),
      )!;
      expect(awaiting.coverage.awaitingTracking, isTrue);
      expect(awaiting.periodValue, isNull);
      expect(awaiting.series, isEmpty);
    });

    test('parses discovery, top events, event detail, and comparison', () {
      final discovery = AdvancedDiscovery.tryParseEnvelope(
        _envelope(_discoveryData()),
      )!;
      expect(discovery.recommendation.impressions, 2);
      expect(discovery.recommendation.opens, 1);
      expect(discovery.recommendation.rate, 0.5);
      expect(discovery.search.opens, isNull);
      expect(discovery.search.rate, isNull);

      final top = AdvancedTopEvents.tryParseEnvelope(_envelope(_topData()))!;
      expect(top.metric, 'detail_views');
      expect(top.events.map((e) => e.eventId), [4, 5]);
      expect(top.events.first.value, 3);

      final detail = AdvancedEventAnalytics.tryParseEnvelope(
        _envelope(_eventData(4, 'Jazz Night')),
      )!;
      expect(detail.eventId, 4);
      expect(detail.eventTimezone, 'America/Chicago');
      expect(detail.sources.map((s) => s.source), ['recommendation', 'search']);
      expect(detail.goingUsers, 1);
      expect(detail.recorded.recommendationRate, isNull);

      final comparison = EventComparison.tryParseEnvelope(
        _envelope(_comparisonData()),
      )!;
      expect(comparison.events.map((e) => e.eventId), [4, 5]);
      expect(comparison.note, contains('Rates are omitted'));
    });

    test('audience reads only labels and counts', () {
      final insufficient = AudienceInsights.tryParseEnvelope(
        _envelope(_audienceData(insufficient: true)),
      )!;
      expect(insufficient.isInsufficient, isTrue);
      expect(insufficient.minimumAudience, 5);
      expect(insufficient.music, isEmpty);

      final measured = AudienceInsights.tryParseEnvelope(
        _envelope(_audienceData()),
      )!;
      expect(measured.isInsufficient, isFalse);
      expect(measured.music.single.label, 'Jazz');
      expect(measured.music.single.users, 5);
      expect(measured.states.single.label, 'Texas');
    });

    test('custom ranges are validated client-side and encoded as Y-m-d', () {
      expect(
        validateAdvancedCustomRange(DateTime(2026, 1, 1), DateTime(2026, 4, 1)),
        isNull,
      );
      expect(
        validateAdvancedCustomRange(DateTime(2026, 1, 1), DateTime(2026, 4, 2)),
        contains('at most 90 days'),
      );
      expect(
        validateAdvancedCustomRange(DateTime(2026, 2, 2), DateTime(2026, 2, 1)),
        contains('on or after'),
      );
      expect(validateAdvancedCustomRange(null, DateTime(2026, 2, 1)),
          contains('Choose'));
      expect(AdvancedRange.last30Days.toQueryParameters(), {'range': '30d'});
      expect(
        AdvancedRange.custom(from: '2026-10-01', to: '2026-10-31')
            .toQueryParameters(),
        {'range': 'custom', 'from': '2026-10-01', 'to': '2026-10-31'},
      );
      expect(formatAnalyticsDay(DateTime(2026, 3, 7)), '2026-03-07');
    });

    test('premium-required 403 is distinct from organizer denial', () {
      final problem = classifyAnalyticsHttp(
        const AnalyticsHttpResult(
          statusCode: 403,
          data: {
            'status': false,
            'data': null,
            'message':
                'Premium analytics are not available until a verified store subscription exists.',
            'error_code': 'PREMIUM_ENTITLEMENT_REQUIRED',
          },
        ),
      )!;
      expect(problem.isPremiumRequired, isTrue);
      expect(problem.isOrganizerDenied, isFalse);
      final server = classifyAnalyticsHttp(
        const AnalyticsHttpResult(statusCode: 503, data: {'message': 'Down'}),
      )!;
      expect(server.kind, AnalyticsProblemKind.server);
    });

    test('repository calls only the verified advanced routes', () async {
      final transport = _MapTransport((path, query) {
        final data = switch (path) {
          AdvancedAnalyticsPaths.overview => _overviewData(),
          AdvancedAnalyticsPaths.trends => _trendData(query['metric'] as String),
          AdvancedAnalyticsPaths.discovery => _discoveryData(),
          AdvancedAnalyticsPaths.top => _topData(),
          AdvancedAnalyticsPaths.audience => _audienceData(),
          AdvancedAnalyticsPaths.compare => _comparisonData(),
          _ => _eventData(4, 'Jazz Night'),
        };
        return AnalyticsHttpResult(statusCode: 200, data: _envelope(data));
      });
      final repository = OrganizerAnalyticsRepository(transport: transport);
      final custom = AdvancedRange.custom(from: '2026-10-01', to: '2026-10-30');

      expect(
        (await repository.fetchAdvancedOverview(AdvancedRange.last7Days))
            .isSuccess,
        isTrue,
      );
      await repository.fetchAdvancedTrend(custom, 'unique_viewers');
      await repository.fetchAdvancedDiscovery(AdvancedRange.last90Days);
      await repository.fetchAdvancedTop(AdvancedRange.last30Days, 'search_opens');
      await repository.fetchAdvancedAudience();
      await repository.fetchAdvancedComparison([4, 5], AdvancedRange.last7Days);
      await repository.fetchAdvancedEvent(4, custom);

      expect(transport.paths, [
        'organizer/analytics/advanced/overview',
        'organizer/analytics/advanced/trends',
        'organizer/analytics/advanced/discovery',
        'organizer/analytics/advanced/top',
        'organizer/analytics/advanced/audience',
        'organizer/analytics/advanced/compare',
        'organizer/analytics/advanced/events/4',
      ]);
      expect(transport.queries[0], {'range': '7d'});
      expect(transport.queries[1], {
        'range': 'custom',
        'from': '2026-10-01',
        'to': '2026-10-30',
        'metric': 'unique_viewers',
      });
      expect(transport.queries[2], {'range': '90d'});
      expect(transport.queries[3], {'range': '30d', 'metric': 'search_opens'});
      expect(transport.queries[4], isEmpty);
      expect(transport.queries[5], {'range': '7d', 'event_ids': '4,5'});
      expect(transport.queries[6]['from'], '2026-10-01');
      expect(
        transport.paths.any((path) => path.endsWith('/premium')),
        isFalse,
      );
    });

    test('repository maps 404, 422, 429, and network failures', () async {
      final responses = <AnalyticsHttpResult>[
        const AnalyticsHttpResult(
          statusCode: 404,
          data: {
            'status': false,
            'data': null,
            'message': 'Event not found.',
            'error_code': 'EVENT_NOT_FOUND',
          },
        ),
        const AnalyticsHttpResult(
          statusCode: 422,
          data: {
            'status': false,
            'data': 'Custom ranges must be in order and no longer than 90 days.',
            'message':
                'Custom ranges must be in order and no longer than 90 days.',
            'error_code': 'VALIDATION_ERROR',
          },
        ),
        const AnalyticsHttpResult(
          statusCode: 429,
          data: {'message': 'Too Many Attempts.'},
        ),
        const AnalyticsHttpResult(statusCode: 0),
      ];
      final transport = _MapTransport((_, __) => responses.removeAt(0));
      final repository = OrganizerAnalyticsRepository(transport: transport);
      final missing = await repository.fetchAdvancedComparison(
        [4, 99],
        AdvancedRange.last7Days,
      );
      expect(missing.problem!.kind, AnalyticsProblemKind.notFound);
      expect(missing.problem!.errorCode, 'EVENT_NOT_FOUND');
      final invalid = await repository.fetchAdvancedOverview(
        AdvancedRange.custom(from: '2026-01-01', to: '2026-06-01'),
      );
      expect(invalid.problem!.kind, AnalyticsProblemKind.validation);
      final limited = await repository.fetchAdvancedAudience();
      expect(limited.problem!.kind, AnalyticsProblemKind.rateLimited);
      final offline = await repository.fetchAdvancedDiscovery(
        AdvancedRange.last7Days,
      );
      expect(offline.problem!.kind, AnalyticsProblemKind.network);
    });
  });

  group('advanced controller', () {
    test('premium false stays locked and never calls advanced routes', () async {
      final gateway = _FakeGateway(premium: false);
      final controller = AdvancedAnalyticsController(gateway: gateway);
      await controller.open();
      expect(controller.gate, AdvancedGate.locked);
      expect(controller.unlocked, isFalse);
      expect(gateway.calls, ['access']);
      await controller.loadCurrent();
      controller.selectSection(AdvancedSection.audience);
      await _settle();
      expect(gateway.calls.where((call) => call != 'access'), isEmpty);
      controller.dispose();
    });

    test('Basic Analytics loads while Advanced is locked', () async {
      final basic = OrganizerAnalyticsController(gateway: _BasicGateway());
      await basic.load();
      final advanced = AdvancedAnalyticsController(
        gateway: _FakeGateway(premium: false),
      );
      await advanced.open();
      expect(basic.phase, AnalyticsPhase.ready);
      expect(basic.showsBasic, isTrue);
      expect(basic.overview!.counts.totalEvents, 2);
      expect(advanced.gate, AdvancedGate.locked);
      basic.dispose();
      advanced.dispose();
    });

    test('premium true loads sections lazily and reuses the session cache',
        () async {
      final gateway = _FakeGateway();
      final controller = AdvancedAnalyticsController(gateway: gateway);
      await controller.open();
      expect(controller.gate, AdvancedGate.unlocked);
      expect(controller.overview.value!.recorded.detailViews, 3);
      expect(gateway.calls, ['access', 'overview']);

      controller.selectSection(AdvancedSection.trends);
      await _settle();
      expect(controller.trends.value!.metric, 'detail_views');
      controller.setTrendMetric('unique_viewers');
      await _settle();
      expect(controller.trends.value!.periodValue, 2);

      controller.selectSection(AdvancedSection.overview);
      await _settle();
      expect(gateway.calls, ['access', 'overview', 'trends', 'trends']);

      await controller.refresh();
      expect(gateway.calls.sublist(4), ['access', 'overview']);
      controller.dispose();
    });

    test('date range changes refetch only the visible section', () async {
      final gateway = _FakeGateway();
      final controller = AdvancedAnalyticsController(gateway: gateway);
      await controller.open();
      controller.setRange(AdvancedRange.last30Days);
      await _settle();
      controller.setRange(
        AdvancedRange.custom(from: '2026-10-01', to: '2026-10-30'),
      );
      await _settle();
      expect(gateway.calls, ['access', 'overview', 'overview', 'overview']);
      expect(gateway.ranges.map((range) => range.cacheKey), [
        '7d',
        '30d',
        'custom:2026-10-01:2026-10-30',
      ]);
      controller.selectSection(AdvancedSection.audience);
      await _settle();
      controller.setRange(AdvancedRange.last90Days);
      await _settle();
      expect(gateway.calls.where((call) => call == 'audience').length, 1);
      controller.dispose();
    });

    test('a slower response for an old range cannot replace the newer one',
        () async {
      final gateway = _FakeGateway();
      final controller = AdvancedAnalyticsController(gateway: gateway);
      await controller.open();
      final slow = Completer<AnalyticsOutcome<AdvancedOverview>>();
      gateway.overviewGate = slow;
      controller.setRange(AdvancedRange.last30Days);
      await _settle();
      expect(controller.overview.isLoading, isTrue);
      gateway.overviewGate = null;
      gateway.overview = AnalyticsOutcome.success(
        AdvancedOverview.tryParseEnvelope(
          _envelope({..._overviewData(), 'from': 'newer'}),
        ),
      );
      controller.setRange(AdvancedRange.last90Days);
      await _settle();
      slow.complete(
        AnalyticsOutcome.success(
          AdvancedOverview.tryParseEnvelope(
            _envelope({..._overviewData(), 'from': 'stale'}),
          ),
        ),
      );
      await _settle();
      expect(controller.overview.value!.from, 'newer');
      expect(controller.overview.phase, AnalyticsPhase.ready);
      controller.dispose();
    });

    test('PREMIUM_ENTITLEMENT_REQUIRED revokes, clears data, and can recover',
        () async {
      final gateway = _FakeGateway();
      final controller = AdvancedAnalyticsController(gateway: gateway);
      await controller.open();
      expect(controller.overview.value, isNotNull);

      gateway.trend = (_) => const AnalyticsOutcome.failure(_premiumRequired);
      controller.selectSection(AdvancedSection.trends);
      await _settle();
      expect(controller.gate, AdvancedGate.revoked);
      expect(controller.overview.value, isNull);
      expect(controller.trends.value, isNull);
      expect(controller.unlocked, isFalse);

      gateway.access = AnalyticsOutcome.success(
        AnalyticsAccess.fromJson(_accessJson(premium: false)),
      );
      await controller.refresh();
      expect(controller.gate, AdvancedGate.revoked);

      gateway.access = AnalyticsOutcome.success(
        AnalyticsAccess.fromJson(_accessJson(premium: true)),
      );
      gateway.trend = (metric) => AnalyticsOutcome.success(
            AdvancedTrend.tryParseEnvelope(_envelope(_trendData(metric))),
          );
      await controller.refresh();
      expect(controller.gate, AdvancedGate.unlocked);
      expect(controller.trends.value, isNotNull);
      controller.dispose();
    });

    test('expiry detected on app resume locks the dashboard and drops cache',
        () async {
      final gateway = _FakeGateway();
      final controller = AdvancedAnalyticsController(gateway: gateway);
      await controller.open();
      gateway.access = AnalyticsOutcome.success(
        AnalyticsAccess.fromJson(_accessJson(premium: false)),
      );
      await controller.onAppResumed();
      expect(controller.gate, AdvancedGate.revoked);
      expect(controller.overview.value, isNull);

      gateway.access = AnalyticsOutcome.success(
        AnalyticsAccess.fromJson(_accessJson(premium: true)),
      );
      await controller.onAppResumed();
      expect(controller.gate, AdvancedGate.unlocked);
      expect(gateway.calls.where((call) => call == 'overview').length, 2);
      controller.dispose();
    });

    test('premium authorization is re-checked after it goes stale', () async {
      var now = DateTime.utc(2026, 11, 12, 12);
      final gateway = _FakeGateway();
      final controller = AdvancedAnalyticsController(
        gateway: gateway,
        clock: () => now,
      );
      await controller.open();
      controller.selectSection(AdvancedSection.discovery);
      await _settle();
      expect(gateway.calls.where((call) => call == 'access').length, 1);
      now = now.add(const Duration(minutes: 6));
      controller.selectSection(AdvancedSection.top);
      await _settle();
      expect(gateway.calls.where((call) => call == 'access').length, 2);
      controller.dispose();
    });

    test('logout or account switch clears data and drops in-flight results',
        () async {
      final gateway = _FakeGateway();
      final controller = AdvancedAnalyticsController(gateway: gateway);
      await controller.open();
      final slow = Completer<AnalyticsOutcome<AdvancedOverview>>();
      gateway.overviewGate = slow;
      controller.setRange(AdvancedRange.last30Days);
      await _settle();
      clearCachedOrganizerAnalytics();
      expect(controller.gate, AdvancedGate.idle);
      expect(controller.access, isNull);
      expect(controller.overview.value, isNull);
      expect(controller.range, AdvancedRange.last7Days);
      slow.complete(
        AnalyticsOutcome.success(
          AdvancedOverview.tryParseEnvelope(_envelope(_overviewData())),
        ),
      );
      await _settle();
      expect(controller.overview.value, isNull);
      expect(controller.gate, AdvancedGate.idle);
      controller.dispose();
    });

    test('AuthController sign-out clears Advanced Analytics', () async {
      final controller = AdvancedAnalyticsController(gateway: _FakeGateway());
      await controller.open();
      controller.toggleCompareEvent(_ownedEvent(4, 'Jazz Night'));
      expect(controller.unlocked, isTrue);
      Get.testMode = true;
      final auth = Get.put(AuthController());
      auth.clearAuthenticatedProfile();
      expect(controller.gate, AdvancedGate.idle);
      expect(controller.overview.value, isNull);
      expect(controller.compareSelection, isEmpty);
      controller.dispose();
      Get.reset();
    });

    test('Basic refreshAccess picks up a lost entitlement without reloading',
        () async {
      final gateway = _SwitchableBasicGateway();
      final basic = OrganizerAnalyticsController(gateway: gateway);
      await basic.load();
      expect(basic.showsAdvanced, isTrue);
      gateway.premium = false;
      await basic.refreshAccess();
      expect(basic.showsAdvanced, isFalse);
      expect(basic.phase, AnalyticsPhase.ready);
      expect(basic.overview, isNotNull);
      expect(gateway.overviewCalls, 1);
      basic.dispose();
    });

    test('access failures map to network, expired session, and organizer denial',
        () async {
      final gateway = _FakeGateway()
        ..access = const AnalyticsOutcome.failure(
          AnalyticsProblem(
            kind: AnalyticsProblemKind.network,
            statusCode: 0,
            message: 'You appear to be offline. Check your connection and try again.',
          ),
        );
      final controller = AdvancedAnalyticsController(gateway: gateway);
      await controller.open();
      expect(controller.gate, AdvancedGate.failure);
      expect(controller.gateProblem!.kind, AnalyticsProblemKind.network);

      gateway.access = const AnalyticsOutcome.failure(
        AnalyticsProblem(
          kind: AnalyticsProblemKind.unauthorized,
          statusCode: 401,
          message: 'Your session has expired. Sign in again.',
        ),
      );
      await controller.open();
      expect(controller.gate, AdvancedGate.unauthorized);

      gateway.access = const AnalyticsOutcome.failure(
        AnalyticsProblem(
          kind: AnalyticsProblemKind.forbidden,
          statusCode: 403,
          errorCode: 'ORGANIZER_ANALYTICS_FORBIDDEN',
          message: 'Only Event Organizers can view these analytics.',
        ),
      );
      await controller.open();
      expect(controller.gate, AdvancedGate.forbidden);
      expect(gateway.calls.where((call) => call != 'access'), isEmpty);
      controller.dispose();
    });

    test('a throttled section fails locally and keeps Premium unlocked',
        () async {
      final gateway = _FakeGateway()
        ..discovery = const AnalyticsOutcome.failure(
          AnalyticsProblem(
            kind: AnalyticsProblemKind.rateLimited,
            statusCode: 429,
            message: 'Too Many Attempts.',
          ),
        );
      final controller = AdvancedAnalyticsController(gateway: gateway);
      await controller.open();
      controller.selectSection(AdvancedSection.discovery);
      await _settle();
      expect(controller.gate, AdvancedGate.unlocked);
      expect(controller.discovery.phase, AnalyticsPhase.failure);
      expect(controller.discovery.problem!.kind, AnalyticsProblemKind.rateLimited);
      expect(controller.overview.value, isNotNull);
      controller.dispose();
    });

    test('comparison validates 2 to 5 owned events and handles 404', () async {
      final gateway = _FakeGateway();
      final controller = AdvancedAnalyticsController(gateway: gateway);
      await controller.open();
      controller.selectSection(AdvancedSection.compare);
      await _settle();

      controller.toggleCompareEvent(_ownedEvent(4, 'Jazz Night'));
      await controller.runComparison();
      expect(controller.compareMessage, contains('at least 2'));
      expect(gateway.calls.contains('compare'), isFalse);

      for (var id = 5; id <= 9; id++) {
        controller.toggleCompareEvent(_ownedEvent(id, 'Event $id'));
      }
      expect(controller.compareSelection.length, kCompareMaxEvents);
      expect(controller.compareMessage, contains('up to 5'));
      expect(controller.isCompareSelected(9), isFalse);

      controller.removeCompareEvent(8);
      controller.removeCompareEvent(7);
      controller.removeCompareEvent(6);
      await controller.runComparison();
      expect(gateway.compareIds.single, [4, 5]);
      expect(controller.comparison.value!.events.length, 2);

      gateway.comparison = const AnalyticsOutcome.failure(
        AnalyticsProblem(
          kind: AnalyticsProblemKind.notFound,
          statusCode: 404,
          errorCode: 'EVENT_NOT_FOUND',
          message: 'Event not found.',
        ),
      );
      controller.toggleCompareEvent(_ownedEvent(99, 'Not mine'));
      await controller.runComparison();
      expect(controller.comparison.phase, AnalyticsPhase.failure);
      expect(controller.comparison.problem!.kind, AnalyticsProblemKind.notFound);
      expect(controller.gate, AdvancedGate.unlocked);
      controller.dispose();
    });

    test('owned event loads and an unowned event returns not found', () async {
      final gateway = _FakeGateway();
      final controller = AdvancedAnalyticsController(gateway: gateway);
      await controller.openEvent(4);
      expect(controller.event.value!.titleLabel, 'Jazz Night');
      expect(gateway.calls, ['access', 'event']);

      gateway.event = const AnalyticsOutcome.failure(
        AnalyticsProblem(
          kind: AnalyticsProblemKind.notFound,
          statusCode: 404,
          errorCode: 'EVENT_NOT_FOUND',
          message: 'Event not found.',
        ),
      );
      controller.closeEvent(4);
      await controller.openEvent(77);
      expect(controller.event.phase, AnalyticsPhase.failure);
      expect(controller.event.problem!.kind, AnalyticsProblemKind.notFound);
      controller.dispose();
    });
  });

  group('advanced widgets', () {
    testWidgets('locked state shows the boundary without a purchase button',
        (tester) async {
      final controller = AdvancedAnalyticsController(
        gateway: _FakeGateway(premium: false),
      );
      await tester.pumpWidget(_AdvancedHarness(controller: controller));
      await controller.open();
      await tester.pump();
      expect(find.byKey(const Key('advanced-locked')), findsOneWidget);
      expect(find.text('Advanced Analytics is locked'), findsOneWidget);
      expect(find.text('Purchases are currently unavailable.'), findsOneWidget);
      expect(find.byKey(const Key('advanced-check-again')), findsOneWidget);
      expect(find.byKey(const Key('analytics-open-advanced')), findsNothing);
      expect(find.textContaining('Subscribe'), findsNothing);
      expect(find.textContaining('Buy'), findsNothing);
    });

    testWidgets('revoked state explains the change and offers a re-check',
        (tester) async {
      final gateway = _FakeGateway();
      final controller = AdvancedAnalyticsController(gateway: gateway);
      await tester.pumpWidget(_AdvancedHarness(controller: controller));
      gateway.overview = const AnalyticsOutcome.failure(_premiumRequired);
      await controller.open();
      await tester.pump();
      expect(find.byKey(const Key('advanced-revoked')), findsOneWidget);
      expect(find.text('Premium Analytics is no longer active'), findsOneWidget);
      expect(find.textContaining('Basic Analytics stays available'),
          findsOneWidget);
    });

    testWidgets('overview separates tracking-unavailable from measured zero',
        (tester) async {
      _phone(tester, const Size(420, 2400));
      final controller = AdvancedAnalyticsController(gateway: _FakeGateway());
      await tester.pumpWidget(_AdvancedHarness(controller: controller));
      await controller.open();
      await tester.pump();

      expect(find.byKey(const Key('advanced-overview')), findsOneWidget);
      _expectIn('advanced-metric-detail_views', '3');
      _expectIn('advanced-metric-search_impressions', '0');
      _expectIn('advanced-metric-search_impressions', 'No activity in this range');
      _expectIn('advanced-metric-search_opens', 'Tracking data not yet available');
      expect(
        find.descendant(
          of: find.byKey(const Key('advanced-metric-search_opens')),
          matching: find.text('0'),
        ),
        findsNothing,
      );
      _expectIn('advanced-rate-recommendation', '50.0%');
      _expectIn('advanced-rate-search', 'Tracking data not yet available');
      expect(find.textContaining('not ticket sales, attendance, check-ins'),
          findsOneWidget);
      expect(find.text('Ticket sales'), findsOneWidget);
    });

    testWidgets('trends show period value, daily values, and the unique note',
        (tester) async {
      _phone(tester, const Size(420, 2000));
      final controller = AdvancedAnalyticsController(gateway: _FakeGateway());
      await tester.pumpWidget(_AdvancedHarness(controller: controller));
      await controller.open();
      await tester.pump();
      await tester.tap(find.byKey(const Key('advanced-section-trends')));
      await _pumpUi(tester);
      await tester.tap(find.byKey(const Key('advanced-trend-metric-unique_viewers')));
      await _pumpUi(tester);
      expect(find.byKey(const Key('advanced-trend')), findsOneWidget);
      _expectIn('advanced-trend-period', '2');
      expect(find.textContaining('not the sum of the days'), findsOneWidget);
      final chart = tester.widget<SfCartesianChart>(find.byType(SfCartesianChart));
      expect(chart.primaryXAxis, isA<CategoryAxis>());
      final series = chart.series.single as AreaSeries<TrendPoint, String>;
      expect(series.xValueMapper!(series.dataSource![0], 0), '2026-06-15');
      expect(series.xValueMapper!(series.dataSource![1], 0), '2026-06-16');
      final summary = tester.getSemantics(
        find.byKey(const Key('advanced-trend-chart')),
      );
      expect(summary.label, contains('2026-06-15'));
      expect(summary.label, contains('2026-06-16'));
      expect(summary.label, contains('2 distinct viewers in this range'));
      expect(summary.label, contains('not added together'));
      expect(summary.label, isNot(contains('3')));
      expect(summary.label.toLowerCase(), isNot(contains('add up')));
      await tester.tap(find.byKey(const Key('advanced-trend-daily')));
      await _pumpUi(tester);
      expect(find.text('2026-06-16'), findsOneWidget);
    });

    testWidgets('trends show the tracking state instead of a zero chart',
        (tester) async {
      final gateway = _FakeGateway()
        ..trend = (metric) => AnalyticsOutcome.success(
              AdvancedTrend.tryParseEnvelope(
                _envelope({
                  'metric': metric,
                  'coverage': {
                    'status': 'awaiting_mobile_integration',
                    'tracking_integrated': false,
                  },
                  'period_value': null,
                  'series': [],
                }),
              ),
            );
      final controller = AdvancedAnalyticsController(gateway: gateway);
      await tester.pumpWidget(_AdvancedHarness(controller: controller));
      await controller.open();
      controller.selectSection(AdvancedSection.trends);
      await _pumpUi(tester);
      expect(find.byKey(const Key('advanced-trend-awaiting')), findsOneWidget);
      expect(find.byKey(const Key('advanced-trend-period')), findsNothing);
    });

    testWidgets('discovery explains rates and keeps null rates honest',
        (tester) async {
      _phone(tester, const Size(420, 1800));
      final controller = AdvancedAnalyticsController(gateway: _FakeGateway());
      await tester.pumpWidget(_AdvancedHarness(controller: controller));
      await controller.open();
      controller.selectSection(AdvancedSection.discovery);
      await _pumpUi(tester);
      expect(find.byKey(const Key('advanced-discovery')), findsOneWidget);
      _expectIn('advanced-channel-recommendation', '50.0%');
      expect(
        find.descendant(
          of: find.byKey(const Key('advanced-channel-search')),
          matching: find.text('Tracking data not yet available'),
        ),
        findsNWidgets(2),
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('advanced-channel-search')),
          matching: find.textContaining('%'),
        ),
        findsNothing,
      );
      expect(find.textContaining('not a ticket purchase conversion'),
          findsOneWidget);
    });

    testWidgets('top events rank backend results and open an event',
        (tester) async {
      _phone(tester, const Size(420, 2000));
      final opened = <int>[];
      final controller = AdvancedAnalyticsController(gateway: _FakeGateway());
      await tester.pumpWidget(
        _AdvancedHarness(controller: controller, onEvent: opened.add),
      );
      await controller.open();
      controller.selectSection(AdvancedSection.top);
      await _pumpUi(tester);
      expect(find.byKey(const Key('advanced-top')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('advanced-top-5')));
      await tester.tap(find.byKey(const Key('advanced-top-5')));
      expect(opened, [5]);
    });

    testWidgets('top events show an empty state when nothing ranks',
        (tester) async {
      final gateway = _FakeGateway()
        ..top = AnalyticsOutcome.success(
          AdvancedTopEvents.tryParseEnvelope(
            _envelope({
              'metric': 'detail_views',
              'coverage': {'status': 'no_measured_activity'},
              'events': [],
            }),
          ),
        );
      final controller = AdvancedAnalyticsController(gateway: gateway);
      await tester.pumpWidget(_AdvancedHarness(controller: controller));
      await controller.open();
      controller.selectSection(AdvancedSection.top);
      await _pumpUi(tester);
      expect(find.byKey(const Key('advanced-top-empty')), findsOneWidget);
    });

    testWidgets('compare picks owned events, validates, and renders results',
        (tester) async {
      _phone(tester, const Size(420, 2400));
      final gateway = _FakeGateway();
      final controller = AdvancedAnalyticsController(gateway: gateway);
      await tester.pumpWidget(_AdvancedHarness(controller: controller));
      await controller.open();
      controller.selectSection(AdvancedSection.compare);
      await _pumpUi(tester);
      expect(find.byKey(const Key('advanced-compare-idle')), findsOneWidget);
      final run = tester.widget<ButtonStyleButton>(
        find.byKey(const Key('advanced-compare-run')),
      );
      expect(run.onPressed, isNull);

      await tester.tap(find.byKey(const Key('advanced-compare-choose')));
      await _pumpUi(tester);
      expect(gateway.calls.contains('events'), isTrue);
      await tester.tap(find.byKey(const Key('advanced-picker-4')));
      await tester.pump();
      expect(find.byKey(const Key('advanced-compare-message')), findsOneWidget);
      await tester.tap(find.byKey(const Key('advanced-picker-5')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('advanced-picker-done')));
      await _pumpUi(tester);

      expect(find.byKey(const Key('advanced-compare-chip-4')), findsOneWidget);
      expect(find.text('Selected 2 of 5'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('advanced-compare-run')));
      await tester.tap(find.byKey(const Key('advanced-compare-run')));
      await _pumpUi(tester);
      expect(gateway.compareIds.single, [4, 5]);
      expect(find.byKey(const Key('advanced-comparison')), findsOneWidget);
      expect(find.byKey(const Key('advanced-compare-row-5')), findsOneWidget);
    });

    testWidgets('compare shows unavailable-event copy for 404', (tester) async {
      _phone(tester, const Size(420, 1800));
      final gateway = _FakeGateway()
        ..comparison = const AnalyticsOutcome.failure(
          AnalyticsProblem(
            kind: AnalyticsProblemKind.notFound,
            statusCode: 404,
            errorCode: 'EVENT_NOT_FOUND',
            message: 'Event not found.',
          ),
        );
      final controller = AdvancedAnalyticsController(gateway: gateway);
      await tester.pumpWidget(_AdvancedHarness(controller: controller));
      await controller.open();
      controller.selectSection(AdvancedSection.compare);
      controller.toggleCompareEvent(_ownedEvent(4, 'Jazz Night'));
      controller.toggleCompareEvent(_ownedEvent(99, 'Not mine'));
      await controller.runComparison();
      await _pumpUi(tester);
      expect(find.text('Event unavailable'), findsOneWidget);
      expect(find.textContaining('no longer yours'), findsOneWidget);
    });

    testWidgets('audience insufficient data hides groups', (tester) async {
      final gateway = _FakeGateway()
        ..audience = AnalyticsOutcome.success(
          AudienceInsights.tryParseEnvelope(
            _envelope(_audienceData(insufficient: true)),
          ),
        );
      final controller = AdvancedAnalyticsController(gateway: gateway);
      await tester.pumpWidget(_AdvancedHarness(controller: controller));
      await controller.open();
      controller.selectSection(AdvancedSection.audience);
      await _pumpUi(tester);
      expect(find.byKey(const Key('advanced-audience-insufficient')),
          findsOneWidget);
      expect(find.textContaining('at least 5 people'), findsOneWidget);
      expect(find.byKey(const Key('advanced-audience-music')), findsNothing);
      expect(find.byKey(const Key('advanced-range-7d')), findsNothing);
    });

    testWidgets('audience shows privacy-safe groups only', (tester) async {
      _phone(tester, const Size(420, 2000));
      final controller = AdvancedAnalyticsController(gateway: _FakeGateway());
      await tester.pumpWidget(_AdvancedHarness(controller: controller));
      await controller.open();
      controller.selectSection(AdvancedSection.audience);
      await _pumpUi(tester);
      expect(find.byKey(const Key('advanced-audience')), findsOneWidget);
      expect(find.text('Jazz'), findsOneWidget);
      expect(find.text('Texas'), findsOneWidget);
      expect(find.textContaining('No group reaches 5 people'), findsOneWidget);
      expect(find.textContaining('78701'), findsNothing);
      expect(find.textContaining('555'), findsNothing);
      expect(find.textContaining('@'), findsNothing);
    });

    testWidgets('event performance shows sources and 404 copy', (tester) async {
      _phone(tester, const Size(420, 2000));
      final gateway = _FakeGateway();
      final controller = AdvancedAnalyticsController(gateway: gateway);
      await tester.pumpWidget(
        _AdvancedHarness(controller: controller, eventId: 4),
      );
      await controller.openEvent(4);
      await _pumpUi(tester);
      expect(find.byKey(const Key('advanced-event-performance')), findsOneWidget);
      expect(find.text('Jazz Night'), findsOneWidget);
      expect(find.text('Recommendations'), findsOneWidget);
      expect(find.textContaining('America/Chicago'), findsOneWidget);

      gateway.event = const AnalyticsOutcome.failure(
        AnalyticsProblem(
          kind: AnalyticsProblemKind.notFound,
          statusCode: 404,
          errorCode: 'EVENT_NOT_FOUND',
          message: 'Event not found.',
        ),
      );
      await controller.loadEvent(4, force: true);
      await _pumpUi(tester);
      expect(find.text('Event unavailable'), findsOneWidget);
      expect(find.textContaining('not one of your events'), findsOneWidget);
    });

    testWidgets('section loading and network failure with retry',
        (tester) async {
      final gateway = _FakeGateway();
      final controller = AdvancedAnalyticsController(gateway: gateway);
      await tester.pumpWidget(_AdvancedHarness(controller: controller));
      final slow = Completer<AnalyticsOutcome<AdvancedOverview>>();
      gateway.overviewGate = slow;
      final pending = controller.open();
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('advanced-section-loading')), findsOneWidget);
      slow.complete(
        const AnalyticsOutcome.failure(
          AnalyticsProblem(
            kind: AnalyticsProblemKind.network,
            statusCode: 0,
            message: 'You appear to be offline. Check your connection and try again.',
          ),
        ),
      );
      await pending;
      await tester.pump();
      expect(find.text('You appear to be offline'), findsOneWidget);
      gateway.overviewGate = null;
      await tester.tap(find.byKey(const Key('advanced-retry')));
      await _pumpUi(tester);
      expect(find.byKey(const Key('advanced-overview')), findsOneWidget);
    });

    testWidgets('small screen with large text renders without overflow',
        (tester) async {
      _phone(tester, const Size(320, 568));
      final controller = AdvancedAnalyticsController(gateway: _FakeGateway());
      await tester.pumpWidget(
        _AdvancedHarness(controller: controller, textScale: 1.6),
      );
      await controller.open();
      await _pumpUi(tester);
      expect(find.byKey(const Key('advanced-dashboard')), findsOneWidget);
      for (final section in [
        AdvancedSection.discovery,
        AdvancedSection.compare,
        AdvancedSection.audience,
      ]) {
        controller.selectSection(section);
        await _pumpUi(tester);
      }
      expect(tester.takeException(), isNull);
    });

    test('light analytics colors meet WCAG AA', () {
      expect(_contrast(kAnalyticsLightAccent, const Color(0xFFFFFFFF)),
          greaterThanOrEqualTo(4.5));
      expect(_contrast(kAnalyticsLightMuted, const Color(0xFFFFFFFF)),
          greaterThanOrEqualTo(4.5));
      expect(_contrast(kAnalyticsOnAccent, DynamicColor.yellowClr),
          greaterThanOrEqualTo(4.5));
      expect(_contrast(DynamicColor.yellowClr, const Color(0xFF000000)),
          greaterThanOrEqualTo(4.5));
      expect(_contrast(DynamicColor.grayClr, const Color(0xFF000000)),
          greaterThanOrEqualTo(4.5));
    });

    testWidgets('light theme uses darker text on the page and on gold controls',
        (tester) async {
      final controller = AdvancedAnalyticsController(gateway: _FakeGateway());
      await tester.pumpWidget(_AdvancedHarness(controller: controller));
      await controller.open();
      await _pumpUi(tester);
      final value = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const Key('advanced-metric-detail_views')),
          matching: find.text('3'),
        ),
      );
      expect(value.style?.color, kAnalyticsLightAccent);
      final helper = tester.widget<Text>(
        find.textContaining('not ticket sales'),
      );
      expect(helper.style?.color, kAnalyticsLightMuted);
      final chipLabel = find.descendant(
        of: find.byKey(const Key('advanced-range-7d')),
        matching: find.text('7D'),
      );
      expect(
        DefaultTextStyle.of(tester.element(chipLabel)).style.color,
        kAnalyticsOnAccent,
      );
    });

    testWidgets('dark theme keeps brand gold for metric values', (tester) async {
      final controller = AdvancedAnalyticsController(gateway: _FakeGateway());
      await tester.pumpWidget(
        _AdvancedHarness(controller: controller, brightness: Brightness.dark),
      );
      await controller.open();
      await _pumpUi(tester);
      final value = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const Key('advanced-metric-detail_views')),
          matching: find.text('3'),
        ),
      );
      expect(value.style?.color, DynamicColor.yellowClr);
    });

    testWidgets('basic event detail offers advanced performance only when unlocked',
        (tester) async {
      final basic = EventAnalyticsController(
        eventId: 4,
        gateway: _BasicGateway(),
      );
      await basic.load();
      var opened = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OrganizerEventAnalyticsView(
              controller: basic,
              onOpenAdvanced: () => opened++,
            ),
          ),
        ),
      );
      await tester.ensureVisible(
        find.byKey(const Key('event-analytics-open-advanced')),
      );
      await tester.tap(find.byKey(const Key('event-analytics-open-advanced')));
      expect(opened, 1);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: OrganizerEventAnalyticsView(controller: basic)),
        ),
      );
      expect(find.byKey(const Key('event-analytics-open-advanced')), findsNothing);
      basic.dispose();
    });
  });
}

const _premiumRequired = AnalyticsProblem(
  kind: AnalyticsProblemKind.forbidden,
  statusCode: 403,
  errorCode: 'PREMIUM_ENTITLEMENT_REQUIRED',
  message:
      'Premium analytics are not available until a verified store subscription exists.',
);

Future<void> _settle() => Future<void>.delayed(Duration.zero);

Future<void> _pumpUi(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 600));
}

void _phone(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

double _contrast(Color foreground, Color background) {
  final lighter = math.max(foreground.computeLuminance(), background.computeLuminance());
  final darker = math.min(foreground.computeLuminance(), background.computeLuminance());
  return (lighter + 0.05) / (darker + 0.05);
}

void _expectIn(String key, String text) {
  expect(
    find.descendant(of: find.byKey(Key(key)), matching: find.text(text)),
    findsOneWidget,
    reason: '$text inside $key',
  );
}

OrganizerAnalyticsEvent _ownedEvent(int id, String title) {
  return OrganizerAnalyticsEvent.fromJson({
    'id': id,
    'event_title': title,
    'lifecycle': 'upcoming',
  })!;
}

Map<String, dynamic> _envelope(Map<String, dynamic> data) => {
      'status': true,
      'message': 'Retrieved.',
      'data': data,
    };

Map<String, dynamic> _cov(String status) => {
      'status': status,
      'tracking_integrated': status != 'awaiting_mobile_integration',
    };

Map<String, dynamic> _overviewData() => {
      'timezone': 'UTC',
      'from': '2026-11-05 12:00:00',
      'to': '2026-11-12 12:00:00',
      'coverage': {
        'detail_views': _cov('measured'),
        'unique_viewers': _cov('measured'),
        'recommendation_impressions': _cov('measured'),
        'search_impressions': _cov('no_measured_activity'),
        'recommendation_opens': _cov('measured'),
        'search_opens': _cov('awaiting_mobile_integration'),
      },
      'recorded': {
        'detail_views': 3,
        'unique_viewers': 2,
        'recommendation_impressions': 2,
        'search_impressions': 0,
        'recommendation_opens': 1,
        'search_opens': null,
        'recommendation_impression_to_open_rate': 0.5,
        'search_impression_to_open_rate': null,
      },
      'audience_actions': {
        'going_users_current': 1,
        'interested_users_current': 4,
        'label':
            'Going and interested are the current saved choices on non-draft events.',
      },
      'unavailable': {
        'ticket_sales': 'Unavailable. Groovkin has no ticket-sales ledger.',
        'check_ins': 'Unavailable. Going is not a check-in.',
      },
      'definitions': {'coverage': 'Each metric is judged on its own action.'},
    };

Map<String, dynamic> _trendData(String metric) => {
      'timezone': 'UTC',
      'metric': metric,
      'bucket': 'day',
      'coverage': _cov('measured'),
      'period_value': metric == 'unique_viewers' ? 2 : 4,
      'series': [
        {'bucket': '2026-06-15', 'value': metric == 'unique_viewers' ? 2 : 3},
        {'bucket': '2026-06-16', 'value': 1},
      ],
      'note': metric == 'unique_viewers'
          ? 'period_value is distinct actors across the whole window and is not the sum of the daily values.'
          : 'Daily values and period_value count stored facts.',
    };

Map<String, dynamic> _discoveryData() => {
      'timezone': 'UTC',
      'from': '2026-11-05 12:00:00',
      'to': '2026-11-12 12:00:00',
      'coverage': _overviewData()['coverage'],
      'recommendation': {
        'impressions': 2,
        'opens': 1,
        'impression_to_open_rate': 0.5,
      },
      'search': {'impressions': 0, 'opens': null, 'impression_to_open_rate': null},
      'note': 'Opens count only when the client reports them.',
    };

Map<String, dynamic> _topData() => {
      'metric': 'detail_views',
      'coverage': _cov('measured'),
      'events': [
        {'event_id': 4, 'event_title': 'Jazz Night', 'value': 3},
        {
          'event_id': 5,
          'event_title':
              'A very long event title that should wrap or truncate cleanly on small screens',
          'value': 1,
        },
      ],
    };

Map<String, dynamic> _audienceData({bool insufficient = false}) {
  if (insufficient) {
    return {
      'status': 'insufficient_data',
      'minimum_audience': 5,
      'music': [],
      'lifestyle': [],
      'states': [],
      'note': 'Audience groups smaller than the privacy threshold are not returned.',
    };
  }
  return {
    'status': 'measured',
    'minimum_audience': 5,
    'music': [
      {'name': 'Jazz', 'users': 5},
    ],
    'lifestyle': [],
    'states': [
      {'state': 'Texas', 'users': 5, 'zip_code': '78701', 'phone': '5550001'},
    ],
    'note': 'Groups smaller than the threshold are omitted.',
  };
}

Map<String, dynamic> _eventData(int id, String title) => {
      'timezone': 'UTC',
      'from': '2026-11-05 12:00:00',
      'to': '2026-11-12 12:00:00',
      'coverage': _overviewData()['coverage'],
      'event': {
        'id': id,
        'event_title': title,
        'event_timezone': 'America/Chicago',
      },
      'recorded': {
        'detail_views': 3,
        'unique_viewers': 2,
        'recommendation_impressions': 2,
        'search_impressions': 0,
        'recommendation_opens': 1,
        'search_opens': null,
      },
      'sources': [
        {'action': 'event_detail_view', 'source': 'recommendation', 'count': 1},
        {'action': 'event_detail_view', 'source': 'search', 'count': 1},
      ],
      'audience_actions': {'going_users': 1, 'interested_users': 2},
    };

Map<String, dynamic> _comparisonData() => {
      'timezone': 'UTC',
      'from': '2026-11-05 12:00:00',
      'to': '2026-11-12 12:00:00',
      'events': [_eventData(4, 'Jazz Night'), _eventData(5, 'Second')],
      'note':
          'Each event uses the same UTC window. Rates are omitted here; compare the recorded counts directly.',
    };

Map<String, dynamic> _accessJson({required bool premium}) => {
      'tier': premium ? 'premium' : 'free',
      'entitlement_state': premium ? 'premium' : 'free',
      'can_access_basic': true,
      'can_access_premium': premium,
      'premium_purchase_available': false,
      'premium_reason': premium
          ? 'Premium Analytics is active from a verified store subscription.'
          : 'Premium Analytics requires a verified Google Play or App Store subscription.',
    };

class _AdvancedHarness extends StatefulWidget {
  const _AdvancedHarness({
    required this.controller,
    this.onEvent,
    this.eventId,
    this.textScale = 1,
    this.brightness = Brightness.light,
  });

  final AdvancedAnalyticsController controller;
  final ValueChanged<int>? onEvent;
  final int? eventId;
  final double textScale;
  final Brightness brightness;

  @override
  State<_AdvancedHarness> createState() => _AdvancedHarnessState();
}

class _AdvancedHarnessState extends State<_AdvancedHarness> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_rebuild);
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_rebuild);
    widget.controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final today = DateTime.utc(2026, 11, 12);
    return MaterialApp(
      theme: widget.brightness == Brightness.dark
          ? ThemeData(brightness: Brightness.dark)
          : null,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(widget.textScale),
        ),
        child: child!,
      ),
      home: Scaffold(
        body: widget.eventId == null
            ? AdvancedAnalyticsView(
                controller: widget.controller,
                onEventSelected: widget.onEvent,
                today: today,
              )
            : AdvancedEventView(
                controller: widget.controller,
                eventId: widget.eventId!,
                today: today,
              ),
      ),
    );
  }
}

class _MapTransport implements OrganizerAnalyticsTransport {
  _MapTransport(this.handler);

  final AnalyticsHttpResult Function(String path, Map<String, dynamic> query)
      handler;
  final paths = <String>[];
  final queries = <Map<String, dynamic>>[];

  @override
  Future<AnalyticsHttpResult> get(String path, Map<String, dynamic> query) async {
    paths.add(path);
    queries.add(Map<String, dynamic>.from(query));
    return handler(path, query);
  }
}

class _FakeGateway implements AdvancedAnalyticsGateway {
  _FakeGateway({bool premium = true})
      : access = AnalyticsOutcome.success(
          AnalyticsAccess.fromJson(_accessJson(premium: premium)),
        );

  AnalyticsOutcome<AnalyticsAccess> access;
  AnalyticsOutcome<AdvancedOverview> overview = AnalyticsOutcome.success(
    AdvancedOverview.tryParseEnvelope(_envelope(_overviewData())),
  );
  Completer<AnalyticsOutcome<AdvancedOverview>>? overviewGate;
  AnalyticsOutcome<AdvancedTrend> Function(String metric) trend =
      (metric) => AnalyticsOutcome.success(
            AdvancedTrend.tryParseEnvelope(_envelope(_trendData(metric))),
          );
  AnalyticsOutcome<AdvancedDiscovery> discovery = AnalyticsOutcome.success(
    AdvancedDiscovery.tryParseEnvelope(_envelope(_discoveryData())),
  );
  AnalyticsOutcome<AdvancedTopEvents> top = AnalyticsOutcome.success(
    AdvancedTopEvents.tryParseEnvelope(_envelope(_topData())),
  );
  AnalyticsOutcome<AudienceInsights> audience = AnalyticsOutcome.success(
    AudienceInsights.tryParseEnvelope(_envelope(_audienceData())),
  );
  AnalyticsOutcome<AdvancedEventAnalytics> event = AnalyticsOutcome.success(
    AdvancedEventAnalytics.tryParseEnvelope(
      _envelope(_eventData(4, 'Jazz Night')),
    ),
  );
  AnalyticsOutcome<EventComparison> comparison = AnalyticsOutcome.success(
    EventComparison.tryParseEnvelope(_envelope(_comparisonData())),
  );
  AnalyticsOutcome<OrganizerAnalyticsEventPage> events =
      AnalyticsOutcome.success(
    OrganizerAnalyticsEventPage.fromJson(const {
      'events': [
        {'id': 4, 'event_title': 'Jazz Night', 'lifecycle': 'upcoming'},
        {'id': 5, 'event_title': 'Second', 'lifecycle': 'completed'},
      ],
      'pagination': {
        'current_page': 1,
        'per_page': 50,
        'total': 2,
        'last_page': 1,
      },
    }),
  );

  final calls = <String>[];
  final ranges = <AdvancedRange>[];
  final compareIds = <List<int>>[];

  @override
  Future<AnalyticsOutcome<AnalyticsAccess>> fetchAccess() async {
    calls.add('access');
    return access;
  }

  @override
  Future<AnalyticsOutcome<OrganizerAnalyticsEventPage>> fetchEvents(
    OrganizerEventQuery query,
  ) async {
    calls.add('events');
    return events;
  }

  @override
  Future<AnalyticsOutcome<AdvancedOverview>> fetchAdvancedOverview(
    AdvancedRange range,
  ) {
    calls.add('overview');
    ranges.add(range);
    final gate = overviewGate;
    if (gate != null) return gate.future;
    return Future.value(overview);
  }

  @override
  Future<AnalyticsOutcome<AdvancedTrend>> fetchAdvancedTrend(
    AdvancedRange range,
    String metric,
  ) async {
    calls.add('trends');
    return trend(metric);
  }

  @override
  Future<AnalyticsOutcome<AdvancedDiscovery>> fetchAdvancedDiscovery(
    AdvancedRange range,
  ) async {
    calls.add('discovery');
    return discovery;
  }

  @override
  Future<AnalyticsOutcome<AdvancedTopEvents>> fetchAdvancedTop(
    AdvancedRange range,
    String metric,
  ) async {
    calls.add('top');
    return top;
  }

  @override
  Future<AnalyticsOutcome<AudienceInsights>> fetchAdvancedAudience() async {
    calls.add('audience');
    return audience;
  }

  @override
  Future<AnalyticsOutcome<AdvancedEventAnalytics>> fetchAdvancedEvent(
    int eventId,
    AdvancedRange range,
  ) async {
    calls.add('event');
    return event;
  }

  @override
  Future<AnalyticsOutcome<EventComparison>> fetchAdvancedComparison(
    List<int> eventIds,
    AdvancedRange range,
  ) async {
    calls.add('compare');
    compareIds.add(List<int>.from(eventIds));
    return comparison;
  }
}

class _SwitchableBasicGateway extends _BasicGateway {
  bool premium = true;
  int overviewCalls = 0;

  @override
  Future<AnalyticsOutcome<AnalyticsAccess>> fetchAccess() async =>
      AnalyticsOutcome.success(
        AnalyticsAccess.fromJson(_accessJson(premium: premium)),
      );

  @override
  Future<AnalyticsOutcome<AnalyticsOverview>> fetchOverview() {
    overviewCalls++;
    return super.fetchOverview();
  }
}

class _BasicGateway implements OrganizerAnalyticsGateway {
  @override
  Future<AnalyticsOutcome<AnalyticsAccess>> fetchAccess() async =>
      AnalyticsOutcome.success(
        AnalyticsAccess.fromJson(_accessJson(premium: false)),
      );

  @override
  Future<AnalyticsOutcome<AnalyticsOverview>> fetchOverview() async =>
      AnalyticsOutcome.success(
        AnalyticsOverview.fromJson(const {
          'counts': {'total_events': 2, 'upcoming_count': 1},
          'audience': {'interested_users': 3, 'going_users': 1},
          'recent_events': [],
        }),
      );

  @override
  Future<AnalyticsOutcome<OrganizerAnalyticsEventPage>> fetchEvents(
    OrganizerEventQuery query,
  ) async =>
      AnalyticsOutcome.success(
        OrganizerAnalyticsEventPage.fromJson(const {
          'events': [],
          'pagination': {'current_page': 1, 'last_page': 1},
        }),
      );

  @override
  Future<AnalyticsOutcome<EventAnalyticsDetail>> fetchEvent(int eventId) async =>
      AnalyticsOutcome.success(
        EventAnalyticsDetail.tryParseEnvelope({
          'status': true,
          'data': {
            'event': {'id': eventId, 'event_title': 'Jazz Night'},
            'engagement': {'going_users': 1, 'interested_users': 2},
          },
        }),
      );

  @override
  Future<AnalyticsOutcome<MusicTagBreakdown>> fetchMusicTags() async =>
      const AnalyticsOutcome.success(MusicTagBreakdown());
}
