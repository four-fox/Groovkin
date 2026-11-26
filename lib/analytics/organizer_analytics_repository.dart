import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/analytics/advanced_analytics_models.dart';
import 'package:groovkin/analytics/organizer_analytics_models.dart';

abstract class OrganizerAnalyticsTransport {
  Future<AnalyticsHttpResult> get(String path, Map<String, dynamic> query);
}

/// Uses the shared Dio client, which already sends
/// `Accept: application/json` and `Authorization: Bearer <token>`.
class ApiOrganizerAnalyticsTransport implements OrganizerAnalyticsTransport {
  @override
  Future<AnalyticsHttpResult> get(
    String path,
    Map<String, dynamic> query,
  ) async {
    try {
      final response = await API().getApi(
        url: path,
        isLoader: false,
        suppressErrorToast: true,
        queryParameters: query.isEmpty ? null : query,
      );
      return AnalyticsHttpResult(
        statusCode: (response?.statusCode as int?) ?? 0,
        data: response?.data,
      );
    } catch (_) {
      return const AnalyticsHttpResult(statusCode: 0);
    }
  }
}

abstract class OrganizerAnalyticsGateway {
  Future<AnalyticsOutcome<AnalyticsAccess>> fetchAccess();

  Future<AnalyticsOutcome<AnalyticsOverview>> fetchOverview();

  Future<AnalyticsOutcome<OrganizerAnalyticsEventPage>> fetchEvents(
    OrganizerEventQuery query,
  );

  Future<AnalyticsOutcome<EventAnalyticsDetail>> fetchEvent(int eventId);

  Future<AnalyticsOutcome<MusicTagBreakdown>> fetchMusicTags();
}

/// Premium routes. Laravel checks the entitlement on every request.
abstract class AdvancedAnalyticsGateway {
  Future<AnalyticsOutcome<AnalyticsAccess>> fetchAccess();

  Future<AnalyticsOutcome<OrganizerAnalyticsEventPage>> fetchEvents(
    OrganizerEventQuery query,
  );

  Future<AnalyticsOutcome<AdvancedOverview>> fetchAdvancedOverview(
    AdvancedRange range,
  );

  Future<AnalyticsOutcome<AdvancedTrend>> fetchAdvancedTrend(
    AdvancedRange range,
    String metric,
  );

  Future<AnalyticsOutcome<AdvancedDiscovery>> fetchAdvancedDiscovery(
    AdvancedRange range,
  );

  Future<AnalyticsOutcome<AdvancedTopEvents>> fetchAdvancedTop(
    AdvancedRange range,
    String metric,
  );

  Future<AnalyticsOutcome<AudienceInsights>> fetchAdvancedAudience();

  Future<AnalyticsOutcome<AdvancedEventAnalytics>> fetchAdvancedEvent(
    int eventId,
    AdvancedRange range,
  );

  Future<AnalyticsOutcome<EventComparison>> fetchAdvancedComparison(
    List<int> eventIds,
    AdvancedRange range,
  );
}

class OrganizerAnalyticsRepository
    implements OrganizerAnalyticsGateway, AdvancedAnalyticsGateway {
  OrganizerAnalyticsRepository({OrganizerAnalyticsTransport? transport})
      : _transport = transport ?? ApiOrganizerAnalyticsTransport();

  final OrganizerAnalyticsTransport _transport;

  @override
  Future<AnalyticsOutcome<AnalyticsAccess>> fetchAccess() {
    return _object(
      OrganizerAnalyticsPaths.access,
      const {},
      AnalyticsAccess.tryParseEnvelope,
    );
  }

  @override
  Future<AnalyticsOutcome<AnalyticsOverview>> fetchOverview() {
    return _object(
      OrganizerAnalyticsPaths.overview,
      const {},
      AnalyticsOverview.tryParseEnvelope,
    );
  }

  @override
  Future<AnalyticsOutcome<OrganizerAnalyticsEventPage>> fetchEvents(
    OrganizerEventQuery query,
  ) {
    return _object(
      OrganizerAnalyticsPaths.events,
      query.toQueryParameters(),
      OrganizerAnalyticsEventPage.tryParseEnvelope,
    );
  }

  @override
  Future<AnalyticsOutcome<EventAnalyticsDetail>> fetchEvent(int eventId) {
    return _object(
      OrganizerAnalyticsPaths.event(eventId),
      const {},
      EventAnalyticsDetail.tryParseEnvelope,
    );
  }

  @override
  Future<AnalyticsOutcome<MusicTagBreakdown>> fetchMusicTags() {
    return _object(
      OrganizerAnalyticsPaths.musicTags,
      const {},
      MusicTagBreakdown.tryParseEnvelope,
    );
  }

  @override
  Future<AnalyticsOutcome<AdvancedOverview>> fetchAdvancedOverview(
    AdvancedRange range,
  ) {
    return _object(
      AdvancedAnalyticsPaths.overview,
      range.toQueryParameters(),
      AdvancedOverview.tryParseEnvelope,
    );
  }

  @override
  Future<AnalyticsOutcome<AdvancedTrend>> fetchAdvancedTrend(
    AdvancedRange range,
    String metric,
  ) {
    return _object(
      AdvancedAnalyticsPaths.trends,
      {...range.toQueryParameters(), 'metric': metric},
      AdvancedTrend.tryParseEnvelope,
    );
  }

  @override
  Future<AnalyticsOutcome<AdvancedDiscovery>> fetchAdvancedDiscovery(
    AdvancedRange range,
  ) {
    return _object(
      AdvancedAnalyticsPaths.discovery,
      range.toQueryParameters(),
      AdvancedDiscovery.tryParseEnvelope,
    );
  }

  @override
  Future<AnalyticsOutcome<AdvancedTopEvents>> fetchAdvancedTop(
    AdvancedRange range,
    String metric,
  ) {
    return _object(
      AdvancedAnalyticsPaths.top,
      {...range.toQueryParameters(), 'metric': metric},
      AdvancedTopEvents.tryParseEnvelope,
    );
  }

  @override
  Future<AnalyticsOutcome<AudienceInsights>> fetchAdvancedAudience() {
    return _object(
      AdvancedAnalyticsPaths.audience,
      const {},
      AudienceInsights.tryParseEnvelope,
    );
  }

  @override
  Future<AnalyticsOutcome<AdvancedEventAnalytics>> fetchAdvancedEvent(
    int eventId,
    AdvancedRange range,
  ) {
    return _object(
      AdvancedAnalyticsPaths.event(eventId),
      range.toQueryParameters(),
      AdvancedEventAnalytics.tryParseEnvelope,
    );
  }

  /// Dio repeats list keys, which PHP collapses to the last value, so the ids
  /// go out as one comma-separated string.
  @override
  Future<AnalyticsOutcome<EventComparison>> fetchAdvancedComparison(
    List<int> eventIds,
    AdvancedRange range,
  ) {
    return _object(
      AdvancedAnalyticsPaths.compare,
      {...range.toQueryParameters(), 'event_ids': eventIds.join(',')},
      EventComparison.tryParseEnvelope,
    );
  }

  Future<AnalyticsOutcome<T>> _object<T>(
    String path,
    Map<String, dynamic> query,
    T? Function(dynamic body) parse,
  ) async {
    final http = await _transport.get(path, query);
    final problem = classifyAnalyticsHttp(http);
    if (problem != null) return AnalyticsOutcome.failure(problem);
    final value = parse(http.data);
    if (value == null) {
      return AnalyticsOutcome.failure(
        AnalyticsProblem(
          kind: AnalyticsProblemKind.incomplete,
          statusCode: http.statusCode,
          message: 'Analytics response was incomplete.',
        ),
      );
    }
    return AnalyticsOutcome.success(value);
  }
}
