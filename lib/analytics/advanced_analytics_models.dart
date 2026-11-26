import 'package:groovkin/analytics/organizer_analytics_models.dart';
import 'package:groovkin/utils/json_parsers.dart';
import 'package:intl/intl.dart';

abstract final class AdvancedAnalyticsPaths {
  static const overview = 'organizer/analytics/advanced/overview';
  static const compare = 'organizer/analytics/advanced/compare';
  static const trends = 'organizer/analytics/advanced/trends';
  static const discovery = 'organizer/analytics/advanced/discovery';
  static const top = 'organizer/analytics/advanced/top';
  static const audience = 'organizer/analytics/advanced/audience';

  static String event(int eventId) =>
      'organizer/analytics/advanced/events/$eventId';
}

const List<String> kAdvancedMetrics = [
  'detail_views',
  'unique_viewers',
  'recommendation_impressions',
  'search_impressions',
  'recommendation_opens',
  'search_opens',
];

/// Matches `analytics.trend_max_days`. Laravel compares whole days between
/// the start of `from` and the end of `to`.
const int kAdvancedMaxCustomDays = 90;
const int kCompareMinEvents = 2;
const int kCompareMaxEvents = 5;

String advancedMetricLabel(String metric) {
  return switch (metric) {
    'detail_views' => 'Detail views',
    'unique_viewers' => 'Unique viewers',
    'recommendation_impressions' => 'Recommendation impressions',
    'search_impressions' => 'Search impressions',
    'recommendation_opens' => 'Recommendation opens',
    'search_opens' => 'Search opens',
    _ => metric,
  };
}

String advancedMetricShortLabel(String metric) {
  return switch (metric) {
    'detail_views' => 'Views',
    'unique_viewers' => 'Viewers',
    'recommendation_impressions' => 'Rec. impressions',
    'search_impressions' => 'Search impressions',
    'recommendation_opens' => 'Rec. opens',
    'search_opens' => 'Search opens',
    _ => metric,
  };
}

String advancedMetricHelp(String metric) {
  return switch (metric) {
    'detail_views' => 'Times your event pages were opened.',
    'unique_viewers' => 'Different people who opened your event pages.',
    'recommendation_impressions' =>
      'Times your events were shown in recommendations.',
    'search_impressions' => 'Times your events were shown in search results.',
    'recommendation_opens' => 'Event opens that came from recommendations.',
    'search_opens' => 'Event opens that came from search results.',
    _ => '',
  };
}

String analyticsSourceLabel(String? source) {
  return switch (source) {
    'direct' => 'Direct',
    'recommendation' => 'Recommendations',
    'search' => 'Search',
    'event_list' => 'Event list',
    null => 'Unknown source',
    _ => source,
  };
}

String analyticsActionLabel(String? action) {
  return switch (action) {
    'event_detail_view' => 'Detail views',
    'recommendation_impression' => 'Recommendation impressions',
    'search_impression' => 'Search impressions',
    'event_open_from_recommendation' => 'Recommendation opens',
    'event_open_from_search' => 'Search opens',
    null => 'Other activity',
    _ => action,
  };
}

class AdvancedRange {
  const AdvancedRange._(this.key, {this.from, this.to});

  factory AdvancedRange.custom({required String from, required String to}) {
    return AdvancedRange._('custom', from: from, to: to);
  }

  static const last7Days = AdvancedRange._('7d');
  static const last30Days = AdvancedRange._('30d');
  static const last90Days = AdvancedRange._('90d');
  static const presets = [last7Days, last30Days, last90Days];

  final String key;
  final String? from;
  final String? to;

  bool get isCustom => key == 'custom';

  String get cacheKey => isCustom ? 'custom:$from:$to' : key;

  String get shortLabel => switch (key) {
        '7d' => '7D',
        '30d' => '30D',
        '90d' => '90D',
        _ => 'Custom',
      };

  String get label => switch (key) {
        '7d' => 'Last 7 days',
        '30d' => 'Last 30 days',
        '90d' => 'Last 90 days',
        _ => '$from to $to',
      };

  Map<String, dynamic> toQueryParameters() {
    if (isCustom) return {'range': 'custom', 'from': from, 'to': to};
    return {'range': key};
  }

  @override
  bool operator ==(Object other) =>
      other is AdvancedRange &&
      other.key == key &&
      other.from == from &&
      other.to == to;

  @override
  int get hashCode => Object.hash(key, from, to);

  @override
  String toString() => cacheKey;
}

String formatAnalyticsDay(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

/// Client-side check only. Laravel stays authoritative and answers 422.
String? validateAdvancedCustomRange(DateTime? from, DateTime? to) {
  if (from == null || to == null) return 'Choose a start date and an end date.';
  final start = DateTime.utc(from.year, from.month, from.day);
  final end = DateTime.utc(to.year, to.month, to.day);
  if (end.isBefore(start)) {
    return 'The end date must be on or after the start date.';
  }
  if (end.difference(start).inDays > kAdvancedMaxCustomDays) {
    return 'Custom ranges can cover at most $kAdvancedMaxCustomDays days.';
  }
  return null;
}

enum CoverageStatus {
  awaitingMobileIntegration,
  noMeasuredActivity,
  measured,
  unknown,
}

class MetricCoverage {
  const MetricCoverage({
    this.status = CoverageStatus.unknown,
    this.trackingIntegrated,
  });

  final CoverageStatus status;
  final bool? trackingIntegrated;

  bool get awaitingTracking =>
      status == CoverageStatus.awaitingMobileIntegration;

  static MetricCoverage fromJson(dynamic raw) {
    final json = parseMap(raw);
    if (json == null) return const MetricCoverage();
    return MetricCoverage(
      status: switch (parseString(json['status'])) {
        'awaiting_mobile_integration' =>
          CoverageStatus.awaitingMobileIntegration,
        'no_measured_activity' => CoverageStatus.noMeasuredActivity,
        'measured' => CoverageStatus.measured,
        _ => CoverageStatus.unknown,
      },
      trackingIntegrated: json['tracking_integrated'] == null
          ? null
          : parseBool(json['tracking_integrated']),
    );
  }
}

Map<String, MetricCoverage> _coverageMap(dynamic raw) {
  final json = parseMap(raw);
  if (json == null) return const {};
  return {
    for (final entry in json.entries)
      entry.key: MetricCoverage.fromJson(entry.value),
  };
}

enum MetricDisplayKind { value, trackingUnavailable, notAvailable }

/// How a recorded value should read. Null is never shown as zero.
class MetricDisplay {
  const MetricDisplay._(this.kind, this.text, this.caption);

  factory MetricDisplay.value(String text, {String? caption}) =>
      MetricDisplay._(MetricDisplayKind.value, text, caption);

  static const trackingUnavailable = MetricDisplay._(
    MetricDisplayKind.trackingUnavailable,
    '—',
    'Tracking data not yet available',
  );

  factory MetricDisplay.notAvailable(String caption) =>
      MetricDisplay._(MetricDisplayKind.notAvailable, '—', caption);

  final MetricDisplayKind kind;
  final String text;
  final String? caption;

  bool get hasValue => kind == MetricDisplayKind.value;

  String get semanticValue => hasValue
      ? (caption == null ? text : '$text, $caption')
      : (caption ?? 'Not available');
}

final NumberFormat _countFormat = NumberFormat.decimalPattern('en_US');

String formatAnalyticsCount(int value) => _countFormat.format(value);

String formatAnalyticsRate(double rate) =>
    '${(rate * 100).toStringAsFixed(1)}%';

MetricDisplay describeAdvancedCount(int? value, MetricCoverage? coverage) {
  if (coverage?.awaitingTracking == true) {
    return MetricDisplay.trackingUnavailable;
  }
  if (value == null) return MetricDisplay.notAvailable('Not available');
  return MetricDisplay.value(
    formatAnalyticsCount(value),
    caption: coverage?.status == CoverageStatus.noMeasuredActivity
        ? 'No activity in this range'
        : null,
  );
}

MetricDisplay describeAdvancedRate(
  double? rate, {
  int? impressions,
  MetricCoverage? impressionsCoverage,
  MetricCoverage? opensCoverage,
}) {
  if (rate != null) return MetricDisplay.value(formatAnalyticsRate(rate));
  if (impressionsCoverage?.awaitingTracking == true ||
      opensCoverage?.awaitingTracking == true) {
    return MetricDisplay.trackingUnavailable;
  }
  if (impressions == 0) {
    return MetricDisplay.notAvailable('No impressions in this range');
  }
  return MetricDisplay.notAvailable('Not available');
}

class AdvancedRecorded {
  const AdvancedRecorded({
    this.detailViews,
    this.uniqueViewers,
    this.recommendationImpressions,
    this.searchImpressions,
    this.recommendationOpens,
    this.searchOpens,
    this.recommendationRate,
    this.searchRate,
  });

  final int? detailViews;
  final int? uniqueViewers;
  final int? recommendationImpressions;
  final int? searchImpressions;
  final int? recommendationOpens;
  final int? searchOpens;
  final double? recommendationRate;
  final double? searchRate;

  int? valueFor(String metric) {
    return switch (metric) {
      'detail_views' => detailViews,
      'unique_viewers' => uniqueViewers,
      'recommendation_impressions' => recommendationImpressions,
      'search_impressions' => searchImpressions,
      'recommendation_opens' => recommendationOpens,
      'search_opens' => searchOpens,
      _ => null,
    };
  }

  static AdvancedRecorded fromJson(dynamic raw) {
    final json = parseMap(raw) ?? const {};
    return AdvancedRecorded(
      detailViews: parseInt(json['detail_views']),
      uniqueViewers: parseInt(json['unique_viewers']),
      recommendationImpressions: parseInt(json['recommendation_impressions']),
      searchImpressions: parseInt(json['search_impressions']),
      recommendationOpens: parseInt(json['recommendation_opens']),
      searchOpens: parseInt(json['search_opens']),
      recommendationRate:
          parseDouble(json['recommendation_impression_to_open_rate']),
      searchRate: parseDouble(json['search_impression_to_open_rate']),
    );
  }
}

class AdvancedOverview {
  const AdvancedOverview({
    this.timezone,
    this.from,
    this.to,
    this.coverage = const {},
    this.recorded = const AdvancedRecorded(),
    this.goingUsersCurrent,
    this.interestedUsersCurrent,
    this.audienceLabel,
    this.unavailable = const {},
    this.definitions = const {},
  });

  final String? timezone;
  final String? from;
  final String? to;
  final Map<String, MetricCoverage> coverage;
  final AdvancedRecorded recorded;
  final int? goingUsersCurrent;
  final int? interestedUsersCurrent;
  final String? audienceLabel;
  final Map<String, String> unavailable;
  final Map<String, String> definitions;

  static AdvancedOverview? tryParseEnvelope(dynamic body) {
    final data = analyticsSuccessData(body);
    if (data == null) return null;
    final actions = parseMap(data['audience_actions']) ?? const {};
    return AdvancedOverview(
      timezone: parseString(data['timezone']),
      from: parseString(data['from']),
      to: parseString(data['to']),
      coverage: _coverageMap(data['coverage']),
      recorded: AdvancedRecorded.fromJson(data['recorded']),
      goingUsersCurrent: parseInt(actions['going_users_current']),
      interestedUsersCurrent: parseInt(actions['interested_users_current']),
      audienceLabel: parseString(actions['label']),
      unavailable: analyticsStringMap(data['unavailable']),
      definitions: analyticsStringMap(data['definitions']),
    );
  }
}

/// A backend trend bucket is a calendar date, not an instant. Returning the
/// string keeps axis labels and tooltips on that date in every time zone.
String? trendCategoryLabel(String bucket) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(bucket)) return null;
  return bucket;
}

class TrendPoint {
  const TrendPoint({required this.bucket, this.value});

  final String bucket;
  final int? value;

  /// Local calendar day of [bucket]. A UTC midnight would render as the
  /// previous day west of UTC, because chart axes rebuild dates locally.
  DateTime? get day {
    if (trendCategoryLabel(bucket) == null) return null;
    return DateTime(
      int.parse(bucket.substring(0, 4)),
      int.parse(bucket.substring(5, 7)),
      int.parse(bucket.substring(8, 10)),
    );
  }
}

class AdvancedTrend {
  const AdvancedTrend({
    required this.metric,
    this.timezone,
    this.bucket,
    this.coverage = const MetricCoverage(),
    this.periodValue,
    this.series = const [],
    this.note,
  });

  final String metric;
  final String? timezone;
  final String? bucket;
  final MetricCoverage coverage;
  final int? periodValue;
  final List<TrendPoint> series;
  final String? note;

  List<TrendPoint> get chartPoints => [
        for (final point in series)
          if (trendCategoryLabel(point.bucket) != null) point,
      ];

  /// Screen-reader description. Unique viewers use [periodValue]; daily
  /// distinct counts are never added up into a total.
  String get chartSummary {
    final points = chartPoints;
    final label = advancedMetricLabel(metric);
    if (points.isEmpty) return label;
    var peak = points.first;
    for (final point in points.skip(1)) {
      if ((point.value ?? -1) > (peak.value ?? -1)) peak = point;
    }
    final peakValue = peak.value;
    final peakText = peakValue == null
        ? 'Highest day ${peak.bucket}.'
        : 'Highest day ${peak.bucket} with ${formatAnalyticsCount(peakValue)}.';
    final header =
        '$label per day from ${points.first.bucket} to ${points.last.bucket}. $peakText';
    if (metric == 'unique_viewers') {
      if (periodValue != null) {
        return '$header ${formatAnalyticsCount(periodValue!)} distinct viewers in this range. Daily counts are not added together.';
      }
      return '$header Daily counts are not added into a range total.';
    }
    if (periodValue != null) {
      return '$header ${formatAnalyticsCount(periodValue!)} in this range.';
    }
    final total =
        points.fold<int>(0, (sum, point) => sum + (point.value ?? 0));
    return '$header Daily values add up to ${formatAnalyticsCount(total)}.';
  }

  static AdvancedTrend? tryParseEnvelope(dynamic body) {
    final data = analyticsSuccessData(body);
    if (data == null) return null;
    final metric = parseString(data['metric']);
    if (metric == null) return null;
    final series = <TrendPoint>[];
    final raw = data['series'];
    if (raw is List) {
      for (final item in raw) {
        final json = parseMap(item);
        final bucket = parseString(json?['bucket']);
        if (json == null || bucket == null) continue;
        series.add(TrendPoint(bucket: bucket, value: parseInt(json['value'])));
      }
    }
    return AdvancedTrend(
      metric: metric,
      timezone: parseString(data['timezone']),
      bucket: parseString(data['bucket']),
      coverage: MetricCoverage.fromJson(data['coverage']),
      periodValue: parseInt(data['period_value']),
      series: series,
      note: parseString(data['note']),
    );
  }
}

class DiscoveryChannel {
  const DiscoveryChannel({this.impressions, this.opens, this.rate});

  final int? impressions;
  final int? opens;
  final double? rate;

  static DiscoveryChannel fromJson(dynamic raw) {
    final json = parseMap(raw) ?? const {};
    return DiscoveryChannel(
      impressions: parseInt(json['impressions']),
      opens: parseInt(json['opens']),
      rate: parseDouble(json['impression_to_open_rate']),
    );
  }
}

class AdvancedDiscovery {
  const AdvancedDiscovery({
    this.timezone,
    this.from,
    this.to,
    this.coverage = const {},
    this.recommendation = const DiscoveryChannel(),
    this.search = const DiscoveryChannel(),
    this.note,
  });

  final String? timezone;
  final String? from;
  final String? to;
  final Map<String, MetricCoverage> coverage;
  final DiscoveryChannel recommendation;
  final DiscoveryChannel search;
  final String? note;

  static AdvancedDiscovery? tryParseEnvelope(dynamic body) {
    final data = analyticsSuccessData(body);
    if (data == null) return null;
    return AdvancedDiscovery(
      timezone: parseString(data['timezone']),
      from: parseString(data['from']),
      to: parseString(data['to']),
      coverage: _coverageMap(data['coverage']),
      recommendation: DiscoveryChannel.fromJson(data['recommendation']),
      search: DiscoveryChannel.fromJson(data['search']),
      note: parseString(data['note']),
    );
  }
}

class TopEventEntry {
  const TopEventEntry({required this.eventId, this.eventTitle, this.value});

  final int eventId;
  final String? eventTitle;
  final int? value;

  String get titleLabel => eventTitle ?? 'Untitled event';
}

class AdvancedTopEvents {
  const AdvancedTopEvents({
    required this.metric,
    this.coverage = const MetricCoverage(),
    this.events = const [],
  });

  final String metric;
  final MetricCoverage coverage;
  final List<TopEventEntry> events;

  static AdvancedTopEvents? tryParseEnvelope(dynamic body) {
    final data = analyticsSuccessData(body);
    if (data == null) return null;
    final metric = parseString(data['metric']);
    if (metric == null) return null;
    final events = <TopEventEntry>[];
    final raw = data['events'];
    if (raw is List) {
      for (final item in raw) {
        final json = parseMap(item);
        final id = parseInt(json?['event_id']);
        if (json == null || id == null) continue;
        events.add(
          TopEventEntry(
            eventId: id,
            eventTitle: parseString(json['event_title']),
            value: parseInt(json['value']),
          ),
        );
      }
    }
    return AdvancedTopEvents(
      metric: metric,
      coverage: MetricCoverage.fromJson(data['coverage']),
      events: events,
    );
  }
}

class AudienceGroup {
  const AudienceGroup({required this.label, this.users});

  final String label;
  final int? users;
}

class AudienceInsights {
  const AudienceInsights({
    this.status,
    this.minimumAudience,
    this.music = const [],
    this.lifestyle = const [],
    this.states = const [],
    this.note,
  });

  final String? status;
  final int? minimumAudience;
  final List<AudienceGroup> music;
  final List<AudienceGroup> lifestyle;
  final List<AudienceGroup> states;
  final String? note;

  bool get isInsufficient => status == 'insufficient_data';

  /// Only the group label and its count are read. Nothing else in the payload
  /// reaches the UI.
  static AudienceInsights? tryParseEnvelope(dynamic body) {
    final data = analyticsSuccessData(body);
    if (data == null) return null;
    return AudienceInsights(
      status: parseString(data['status']),
      minimumAudience: parseInt(data['minimum_audience']),
      music: _groups(data['music'], 'name'),
      lifestyle: _groups(data['lifestyle'], 'name'),
      states: _groups(data['states'], 'state'),
      note: parseString(data['note']),
    );
  }

  static List<AudienceGroup> _groups(dynamic raw, String labelKey) {
    if (raw is! List) return const [];
    final groups = <AudienceGroup>[];
    for (final item in raw) {
      final json = parseMap(item);
      final label = parseString(json?[labelKey]);
      if (json == null || label == null) continue;
      groups.add(AudienceGroup(label: label, users: parseInt(json['users'])));
    }
    return groups;
  }
}

class SourceCount {
  const SourceCount({this.action, this.source, this.count});

  final String? action;
  final String? source;
  final int? count;
}

class AdvancedEventAnalytics {
  const AdvancedEventAnalytics({
    required this.eventId,
    this.eventTitle,
    this.eventTimezone,
    this.timezone,
    this.from,
    this.to,
    this.coverage = const {},
    this.recorded = const AdvancedRecorded(),
    this.sources = const [],
    this.goingUsers,
    this.interestedUsers,
  });

  final int eventId;
  final String? eventTitle;
  final String? eventTimezone;
  final String? timezone;
  final String? from;
  final String? to;
  final Map<String, MetricCoverage> coverage;
  final AdvancedRecorded recorded;
  final List<SourceCount> sources;
  final int? goingUsers;
  final int? interestedUsers;

  String get titleLabel => eventTitle ?? 'Untitled event';

  static AdvancedEventAnalytics? tryParseEnvelope(dynamic body) {
    final data = analyticsSuccessData(body);
    if (data == null) return null;
    return fromJson(data);
  }

  static AdvancedEventAnalytics? fromJson(dynamic raw) {
    final data = parseMap(raw);
    if (data == null) return null;
    final event = parseMap(data['event']);
    final id = parseInt(event?['id']);
    if (event == null || id == null) return null;
    final sources = <SourceCount>[];
    final rawSources = data['sources'];
    if (rawSources is List) {
      for (final item in rawSources) {
        final json = parseMap(item);
        if (json == null) continue;
        sources.add(
          SourceCount(
            action: parseString(json['action']),
            source: parseString(json['source']),
            count: parseInt(json['count']),
          ),
        );
      }
    }
    final actions = parseMap(data['audience_actions']) ?? const {};
    return AdvancedEventAnalytics(
      eventId: id,
      eventTitle: parseString(event['event_title']),
      eventTimezone: parseString(event['event_timezone']),
      timezone: parseString(data['timezone']),
      from: parseString(data['from']),
      to: parseString(data['to']),
      coverage: _coverageMap(data['coverage']),
      recorded: AdvancedRecorded.fromJson(data['recorded']),
      sources: sources,
      goingUsers: parseInt(actions['going_users']),
      interestedUsers: parseInt(actions['interested_users']),
    );
  }
}

class EventComparison {
  const EventComparison({
    this.timezone,
    this.from,
    this.to,
    this.events = const [],
    this.note,
  });

  final String? timezone;
  final String? from;
  final String? to;
  final List<AdvancedEventAnalytics> events;
  final String? note;

  static EventComparison? tryParseEnvelope(dynamic body) {
    final data = analyticsSuccessData(body);
    if (data == null) return null;
    final events = <AdvancedEventAnalytics>[];
    final raw = data['events'];
    if (raw is List) {
      for (final item in raw) {
        final event = AdvancedEventAnalytics.fromJson(item);
        if (event != null) events.add(event);
      }
    }
    return EventComparison(
      timezone: parseString(data['timezone']),
      from: parseString(data['from']),
      to: parseString(data['to']),
      events: events,
      note: parseString(data['note']),
    );
  }
}
