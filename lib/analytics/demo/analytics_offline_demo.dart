import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:groovkin/analytics/advanced_analytics_controller.dart';
import 'package:groovkin/analytics/advanced_analytics_models.dart';
import 'package:groovkin/analytics/organizer_analytics_models.dart';
import 'package:groovkin/analytics/organizer_analytics_repository.dart';

/// Compile-time opt-in. Absent unless the process is started with
/// `--dart-define=ANALYTICS_OFFLINE_DEMO=true`.
const bool kAnalyticsOfflineDemo = bool.fromEnvironment(
  'ANALYTICS_OFFLINE_DEMO',
);

/// Debug builds only, and only when the caller opted in.
bool analyticsOfflineDemoAllowed({
  required bool debugMode,
  required bool optedIn,
}) {
  return debugMode && optedIn;
}

enum AnalyticsDemoScenario {
  basicFree(
    'Basic Analytics — free organizer',
    'Premium stays locked. Basic numbers still load.',
  ),
  basicManyEvents(
    'Basic Analytics — several events',
    'A longer list, including a long event name.',
  ),
  basicEmpty(
    'Basic Analytics — no events',
    'Empty counts, an empty list, and no music tags.',
  ),
  advancedPremium(
    'Advanced Analytics — premium allowed',
    'The fake access response sets can_access_premium to true.',
  ),
  advancedLocked(
    'Advanced Analytics — premium locked',
    'The fake access response sets can_access_premium to false.',
  ),
  trendsRecorded(
    'Trends — recorded days',
    'Daily buckets use the backend date strings. Unique viewers are not summed.',
  ),
  trendsAwaiting(
    'Trends — tracking not integrated',
    'No chart and no zero. Tracking has not started.',
  ),
  compareEvents(
    'Compare 2–5 events',
    'Three owned events are already selected.',
  ),
  discovery(
    'Discovery performance',
    'Recommendation and search impression-to-open rates.',
  ),
  topEvents(
    'Top events',
    'Ranked from the fake response, including a long title.',
  ),
  audienceMeasured(
    'Audience — enough people',
    'Music, lifestyle, and state groups. No contact details.',
  ),
  audienceInsufficient(
    'Audience — not enough people',
    'The privacy threshold hides every group.',
  ),
  eventPerformance(
    'Event performance',
    'One owned event, with a source breakdown.',
  ),
  basicLoading(
    'Loading — Basic',
    'The request stays pending. Nothing is sent to a server.',
  ),
  advancedLoading(
    'Loading — Advanced',
    'Premium access stays on “checking”. Nothing is sent to a server.',
  ),
  basicError(
    'Error — Basic',
    'A fake offline failure, with retry.',
  ),
  advancedError(
    'Error — Advanced section',
    'Premium is allowed, then the overview request fails.',
  );

  const AnalyticsDemoScenario(this.title, this.detail);

  final String title;
  final String detail;

  bool get usesAdvancedScreen => switch (this) {
        AnalyticsDemoScenario.basicFree ||
        AnalyticsDemoScenario.basicManyEvents ||
        AnalyticsDemoScenario.basicEmpty ||
        AnalyticsDemoScenario.basicLoading ||
        AnalyticsDemoScenario.basicError =>
          false,
        _ => true,
      };

  AdvancedSection get initialSection => switch (this) {
        AnalyticsDemoScenario.trendsRecorded ||
        AnalyticsDemoScenario.trendsAwaiting =>
          AdvancedSection.trends,
        AnalyticsDemoScenario.compareEvents => AdvancedSection.compare,
        AnalyticsDemoScenario.discovery => AdvancedSection.discovery,
        AnalyticsDemoScenario.topEvents => AdvancedSection.top,
        AnalyticsDemoScenario.audienceMeasured ||
        AnalyticsDemoScenario.audienceInsufficient =>
          AdvancedSection.audience,
        _ => AdvancedSection.overview,
      };
}

const MetricCoverage _measured = MetricCoverage(
  status: CoverageStatus.measured,
  trackingIntegrated: true,
);
const MetricCoverage _quiet = MetricCoverage(
  status: CoverageStatus.noMeasuredActivity,
  trackingIntegrated: true,
);
const MetricCoverage _awaiting = MetricCoverage(
  status: CoverageStatus.awaitingMobileIntegration,
  trackingIntegrated: false,
);

const String _longTitle =
    'Midnight Rooftop Session with the Westside Horns and a Very Long Guest List';

const List<OrganizerAnalyticsEvent> kDemoEvents = [
  OrganizerAnalyticsEvent(
    id: 11,
    eventTitle: 'Jazz Night at The Lantern',
    lifecycle: 'upcoming',
    isPublic: true,
    saveDraft: false,
    startDateTime: '2026-11-20 02:00:00',
    eventTimezone: 'America/Chicago',
    location: 'Austin',
    goingUsers: 18,
    interestedUsers: 40,
  ),
  OrganizerAnalyticsEvent(
    id: 12,
    eventTitle: _longTitle,
    lifecycle: 'ongoing',
    isPublic: true,
    saveDraft: false,
    startDateTime: '2026-11-13 01:00:00',
    eventTimezone: 'America/New_York',
    location: 'Brooklyn',
    goingUsers: 64,
    interestedUsers: 120,
  ),
  OrganizerAnalyticsEvent(
    id: 13,
    eventTitle: 'Sunday Listening Room',
    lifecycle: 'completed',
    isPublic: true,
    saveDraft: false,
    startDateTime: '2026-10-04 23:00:00',
    eventTimezone: 'America/Los_Angeles',
    location: 'Oakland',
    goingUsers: 22,
    interestedUsers: 31,
  ),
  OrganizerAnalyticsEvent(
    id: 14,
    eventTitle: 'Harbor Lights',
    lifecycle: 'upcoming',
    isPublic: true,
    saveDraft: false,
    startDateTime: '2026-12-01 03:00:00',
    eventTimezone: 'America/Chicago',
    location: 'Chicago',
    goingUsers: 9,
    interestedUsers: 17,
  ),
  OrganizerAnalyticsEvent(
    id: 15,
    eventTitle: 'Warehouse Rehearsal',
    lifecycle: 'draft',
    isPublic: false,
    saveDraft: true,
    startDateTime: '2026-11-28 00:00:00',
    eventTimezone: 'UTC',
    location: 'Date not set',
    goingUsers: 0,
    interestedUsers: 0,
  ),
];

/// In-memory stand-in for both analytics gateways.
///
/// This class never constructs [OrganizerAnalyticsRepository] and never calls
/// the shared Dio client. Premium is a field on the fake access payload.
class AnalyticsOfflineGateway
    implements OrganizerAnalyticsGateway, AdvancedAnalyticsGateway {
  AnalyticsOfflineGateway({
    required this.scenario,
    bool? enabled,
  }) {
    final allowed = analyticsOfflineDemoAllowed(
      debugMode: kDebugMode,
      optedIn: enabled ?? kAnalyticsOfflineDemo,
    );
    if (!allowed) {
      throw UnsupportedError(
        'The analytics offline demo runs only in a debug build started with '
        '--dart-define=ANALYTICS_OFFLINE_DEMO=true.',
      );
    }
  }

  final AnalyticsDemoScenario scenario;
  final List<String> calls = [];

  bool get _premium => switch (scenario) {
        AnalyticsDemoScenario.basicFree ||
        AnalyticsDemoScenario.basicEmpty ||
        AnalyticsDemoScenario.basicLoading ||
        AnalyticsDemoScenario.basicError ||
        AnalyticsDemoScenario.advancedLocked =>
          false,
        _ => true,
      };

  bool get _empty => scenario == AnalyticsDemoScenario.basicEmpty;

  bool get _many => scenario == AnalyticsDemoScenario.basicManyEvents;

  Future<AnalyticsOutcome<T>> _reply<T>(
    String call,
    AnalyticsOutcome<T> value,
  ) {
    calls.add(call);
    if (scenario == AnalyticsDemoScenario.basicLoading ||
        scenario == AnalyticsDemoScenario.advancedLoading) {
      return Completer<AnalyticsOutcome<T>>().future;
    }
    if (scenario == AnalyticsDemoScenario.basicError ||
        (scenario == AnalyticsDemoScenario.advancedError &&
            call == 'advanced-overview')) {
      return Future.value(AnalyticsOutcome.failure(_offline));
    }
    return Future.value(value);
  }

  @override
  Future<AnalyticsOutcome<AnalyticsAccess>> fetchAccess() {
    return _reply('access', AnalyticsOutcome.success(_access(_premium)));
  }

  @override
  Future<AnalyticsOutcome<AnalyticsOverview>> fetchOverview() {
    return _reply('overview', AnalyticsOutcome.success(_basicOverview()));
  }

  @override
  Future<AnalyticsOutcome<OrganizerAnalyticsEventPage>> fetchEvents(
    OrganizerEventQuery query,
  ) {
    return _reply('events', AnalyticsOutcome.success(_eventPage()));
  }

  @override
  Future<AnalyticsOutcome<EventAnalyticsDetail>> fetchEvent(int eventId) {
    final event = kDemoEvents.cast<OrganizerAnalyticsEvent?>().firstWhere(
          (item) => item!.id == eventId,
          orElse: () => null,
        );
    if (event == null) {
      return _reply('event', const AnalyticsOutcome.failure(_missingEvent));
    }
    return _reply(
      'event',
      AnalyticsOutcome.success(
        EventAnalyticsDetail(
          timezone: 'UTC',
          generatedAt: '2026-11-13 12:00:00',
          event: event,
          engagement: EventEngagement(
            goingUsers: event.goingUsers,
            interestedUsers: event.interestedUsers,
            counting:
                'Going and interested count people with a current saved choice. They are not ticket sales.',
            notTracked: const ['ticket_sales', 'ticket_revenue', 'check_ins'],
          ),
        ),
      ),
    );
  }

  @override
  Future<AnalyticsOutcome<MusicTagBreakdown>> fetchMusicTags() {
    return _reply('music', AnalyticsOutcome.success(_musicTags()));
  }

  @override
  Future<AnalyticsOutcome<AdvancedOverview>> fetchAdvancedOverview(
    AdvancedRange range,
  ) {
    return _reply(
      'advanced-overview',
      AnalyticsOutcome.success(_advancedOverview()),
    );
  }

  @override
  Future<AnalyticsOutcome<AdvancedTrend>> fetchAdvancedTrend(
    AdvancedRange range,
    String metric,
  ) {
    final awaiting = scenario == AnalyticsDemoScenario.trendsAwaiting;
    return _reply(
      'trends',
      AnalyticsOutcome.success(_trend(metric, awaiting: awaiting)),
    );
  }

  @override
  Future<AnalyticsOutcome<AdvancedDiscovery>> fetchAdvancedDiscovery(
    AdvancedRange range,
  ) {
    return _reply('discovery', AnalyticsOutcome.success(_discovery()));
  }

  @override
  Future<AnalyticsOutcome<AdvancedTopEvents>> fetchAdvancedTop(
    AdvancedRange range,
    String metric,
  ) {
    return _reply('top', AnalyticsOutcome.success(_top(metric)));
  }

  @override
  Future<AnalyticsOutcome<AudienceInsights>> fetchAdvancedAudience() {
    final insufficient =
        scenario == AnalyticsDemoScenario.audienceInsufficient;
    return _reply(
      'audience',
      AnalyticsOutcome.success(
        insufficient ? _audienceInsufficient() : _audienceMeasured(),
      ),
    );
  }

  @override
  Future<AnalyticsOutcome<AdvancedEventAnalytics>> fetchAdvancedEvent(
    int eventId,
    AdvancedRange range,
  ) {
    final event = _advancedEvent(eventId);
    if (event == null) {
      return _reply(
        'advanced-event',
        const AnalyticsOutcome.failure(_missingEvent),
      );
    }
    return _reply('advanced-event', AnalyticsOutcome.success(event));
  }

  @override
  Future<AnalyticsOutcome<EventComparison>> fetchAdvancedComparison(
    List<int> eventIds,
    AdvancedRange range,
  ) {
    final events = <AdvancedEventAnalytics>[];
    for (final id in eventIds) {
      final event = _advancedEvent(id);
      if (event == null) {
        return _reply(
          'compare',
          const AnalyticsOutcome.failure(_missingEvent),
        );
      }
      events.add(event);
    }
    return _reply(
      'compare',
      AnalyticsOutcome.success(
        EventComparison(
          timezone: 'UTC',
          from: '2026-11-06 00:00:00',
          to: '2026-11-13 23:59:59',
          events: events,
          note:
              'TEST DATA. Each event uses the same UTC window. Rates are omitted here.',
        ),
      ),
    );
  }

  List<OrganizerAnalyticsEvent> _visibleEvents() {
    if (_empty) return const [];
    if (_many) return kDemoEvents;
    return kDemoEvents.take(2).toList();
  }

  AnalyticsOverview _basicOverview() {
    final events = _visibleEvents();
    final drafts = events.where((event) => event.saveDraft == true).length;
    return AnalyticsOverview(
      timezone: 'UTC',
      generatedAt: '2026-11-13 12:00:00',
      counts: AnalyticsCounts(
        totalEvents: events.length,
        draftCount: drafts,
        nonDraftCount: events.length - drafts,
        publicNonDraftCount: events.where((event) => event.isPublic == true).length,
        upcomingCount: events.where((event) => event.lifecycle == 'upcoming').length,
        ongoingCount: events.where((event) => event.lifecycle == 'ongoing').length,
        completedCount:
            events.where((event) => event.lifecycle == 'completed').length,
      ),
      audience: AnalyticsAudience(
        interestedUsers: _empty ? 0 : 86,
        goingUsers: _empty ? 0 : 41,
      ),
      recentEvents: events.take(3).toList(),
      definitions: const {
        'counts_overlap':
            'TEST DATA. A event can be counted in more than one lifecycle group.',
      },
    );
  }

  MusicTagBreakdown _musicTags() {
    const description =
        'Count of your events that include this music tag. This is not attendance or ticket conversion.';
    if (_empty) return const MusicTagBreakdown(description: description);
    if (_many) {
      return const MusicTagBreakdown(
        points: [
          MusicTagPoint(genre: 'Jazz', count: 3),
          MusicTagPoint(genre: 'Soul', count: 2),
          MusicTagPoint(genre: 'Afrobeats', count: 1),
        ],
        description: description,
      );
    }
    return const MusicTagBreakdown(
      points: [
        MusicTagPoint(genre: 'Jazz', count: 1),
        MusicTagPoint(genre: 'Soul', count: 1),
      ],
      description: description,
    );
  }

  OrganizerAnalyticsEventPage _eventPage() {
    final events = _visibleEvents();
    return OrganizerAnalyticsEventPage(
      timezone: 'UTC',
      events: events,
      pagination: AnalyticsPagination(
        currentPage: 1,
        perPage: 50,
        total: events.length,
        lastPage: 1,
      ),
    );
  }
}

const AnalyticsProblem _offline = AnalyticsProblem(
  kind: AnalyticsProblemKind.network,
  statusCode: 0,
  message: 'You appear to be offline. Check your connection and try again.',
);

const AnalyticsProblem _missingEvent = AnalyticsProblem(
  kind: AnalyticsProblemKind.notFound,
  statusCode: 404,
  errorCode: 'EVENT_NOT_FOUND',
  message: 'Event not found.',
);

AnalyticsAccess _access(bool premium) {
  return AnalyticsAccess(
    tier: premium ? 'premium' : 'free',
    entitlementState: premium ? 'premium' : 'free',
    canAccessBasic: true,
    canAccessPremium: premium,
    premiumPurchaseAvailable: false,
    premiumReason: premium
        ? 'TEST DATA. Premium Analytics is allowed by this offline demo, not by a store.'
        : 'TEST DATA. Premium Analytics stays locked until a verified store subscription exists.',
  );
}

const Map<String, MetricCoverage> _overviewCoverage = {
  'detail_views': _measured,
  'unique_viewers': _measured,
  'recommendation_impressions': _measured,
  'search_impressions': _quiet,
  'recommendation_opens': _measured,
  'search_opens': _awaiting,
};

AdvancedOverview _advancedOverview() {
  return const AdvancedOverview(
    timezone: 'UTC',
    from: '2026-11-06 12:00:00',
    to: '2026-11-13 12:00:00',
    coverage: _overviewCoverage,
    recorded: AdvancedRecorded(
      detailViews: 1284,
      uniqueViewers: 640,
      recommendationImpressions: 900,
      searchImpressions: 0,
      recommendationOpens: 210,
      searchOpens: null,
      recommendationRate: 0.2333,
      searchRate: null,
    ),
    goingUsersCurrent: 41,
    interestedUsersCurrent: 86,
    audienceLabel:
        'TEST DATA. Going and interested are current saved choices, not ticket sales.',
    unavailable: {
      'ticket_sales': 'Unavailable. Groovkin has no ticket-sales ledger.',
      'ticket_revenue': 'Unavailable. Groovkin has no ticket-sales ledger.',
      'check_ins': 'Unavailable. Going is not a check-in.',
    },
  );
}

const List<String> _demoDays = [
  '2026-11-07',
  '2026-11-08',
  '2026-11-09',
  '2026-11-10',
  '2026-11-11',
  '2026-11-12',
  '2026-11-13',
];

AdvancedTrend _trend(String metric, {required bool awaiting}) {
  if (awaiting) {
    return AdvancedTrend(
      metric: metric,
      timezone: 'UTC',
      bucket: 'day',
      coverage: _awaiting,
      periodValue: null,
      series: const [],
      note: metric == 'unique_viewers'
          ? 'period_value is distinct people across the whole window. It is not the sum of daily uniques.'
          : 'Daily values count stored facts. They are not unique people.',
    );
  }
  final unique = metric == 'unique_viewers';
  final daily = unique
      ? const [4, 3, 6, 2, 5, 4, 3]
      : const [80, 120, 90, 140, 260, 180, 110];
  final period = unique ? 11 : daily.fold<int>(0, (sum, value) => sum + value);
  return AdvancedTrend(
    metric: metric,
    timezone: 'UTC',
    bucket: 'day',
    coverage: _measured,
    periodValue: period,
    series: [
      for (var i = 0; i < _demoDays.length; i++)
        TrendPoint(bucket: _demoDays[i], value: daily[i]),
    ],
    note: unique
        ? 'TEST DATA. period_value counts each person once. It is not the sum of the days.'
        : 'TEST DATA. Daily values and period_value count stored facts.',
  );
}

AdvancedDiscovery _discovery() {
  return const AdvancedDiscovery(
    timezone: 'UTC',
    from: '2026-11-06 12:00:00',
    to: '2026-11-13 12:00:00',
    coverage: _overviewCoverage,
    recommendation: DiscoveryChannel(impressions: 900, opens: 210, rate: 0.2333),
    search: DiscoveryChannel(impressions: 0, opens: null, rate: null),
    note:
        'TEST DATA. Opens count only when the client reports them. This is not a purchase conversion.',
  );
}

AdvancedTopEvents _top(String metric) {
  final values = metric == 'unique_viewers'
      ? const [40, 28, 16, 9]
      : const [420, 310, 180, 90];
  return AdvancedTopEvents(
    metric: metric,
    coverage: _measured,
    events: [
      for (var i = 0; i < 4; i++)
        TopEventEntry(
          eventId: kDemoEvents[i].id!,
          eventTitle: kDemoEvents[i].eventTitle,
          value: values[i],
        ),
    ],
  );
}

AudienceInsights _audienceMeasured() {
  return const AudienceInsights(
    status: 'measured',
    minimumAudience: 5,
    music: [
      AudienceGroup(label: 'Jazz', users: 22),
      AudienceGroup(label: 'Soul', users: 14),
      AudienceGroup(label: 'House', users: 9),
    ],
    lifestyle: [
      AudienceGroup(label: 'Night owl', users: 18),
      AudienceGroup(label: 'Live music', users: 11),
    ],
    states: [
      AudienceGroup(label: 'Texas', users: 16),
      AudienceGroup(label: 'California', users: 8),
    ],
    note:
        'TEST DATA. Groups smaller than 5 people are hidden. No names, emails, phones, or ZIP codes.',
  );
}

AudienceInsights _audienceInsufficient() {
  return const AudienceInsights(
    status: 'insufficient_data',
    minimumAudience: 5,
    note: 'TEST DATA. Audience groups smaller than the privacy threshold are not returned.',
  );
}

AdvancedEventAnalytics? _advancedEvent(int eventId) {
  final basic = kDemoEvents.cast<OrganizerAnalyticsEvent?>().firstWhere(
        (event) => event!.id == eventId,
        orElse: () => null,
      );
  if (basic == null) return null;
  final index = kDemoEvents.indexWhere((event) => event.id == eventId);
  final views = 180 + (index * 70);
  return AdvancedEventAnalytics(
    eventId: eventId,
    eventTitle: basic.eventTitle,
    eventTimezone: basic.eventTimezone,
    timezone: 'UTC',
    from: '2026-11-06 12:00:00',
    to: '2026-11-13 12:00:00',
    coverage: _overviewCoverage,
    recorded: AdvancedRecorded(
      detailViews: views,
      uniqueViewers: views ~/ 3,
      recommendationImpressions: views ~/ 2,
      searchImpressions: index == 2 ? 0 : 24,
      recommendationOpens: views ~/ 8,
      searchOpens: index == 2 ? null : 6,
    ),
    goingUsers: basic.goingUsers,
    interestedUsers: basic.interestedUsers,
    sources: [
      SourceCount(
        action: 'event_detail_view',
        source: 'direct',
        count: views ~/ 2,
      ),
      SourceCount(
        action: 'event_detail_view',
        source: 'recommendation',
        count: views ~/ 4,
      ),
      const SourceCount(
        action: 'event_detail_view',
        source: 'search',
        count: 12,
      ),
      SourceCount(
        action: 'recommendation_impression',
        source: 'recommendation',
        count: views ~/ 2,
      ),
    ],
  );
}
