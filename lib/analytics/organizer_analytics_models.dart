import 'package:groovkin/utils/json_parsers.dart';

/// Stored `eo_phase1_free_subscription` and RevenueCat's local active flag
/// are not organizer-analytics authorization. Laravel is.
bool localSignalGrantsOrganizerAnalytics({
  bool legacyFreeSubscription = false,
  bool revenueCatActive = false,
}) {
  return switch ((legacyFreeSubscription, revenueCatActive)) {
    (true, true) => false,
    (true, false) => false,
    (false, true) => false,
    (false, false) => false,
  };
}

bool basicAnalyticsAllowed(AnalyticsAccess? access) {
  return access?.canAccessBasic == true;
}

bool advancedAnalyticsUnlocked(AnalyticsAccess? access) {
  if (access?.canAccessBasic != true || access?.canAccessPremium != true) return false;
  if (access!.accessPhase == null) {
    // Legacy responses had none of the policy fields.
    return access.accessSource == null &&
        access.organizerAccessIsFree == null &&
        access.paidPurchasingAvailable == null &&
        access.verifiedSubscriptionExists == null &&
        access.verifiedSubscriptionActive == null &&
        access.verifiedSubscriptionState == null &&
        access.billingMode == null;
  }
  if (!access.knownPhase ||
      access.accessSource == null ||
      access.organizerAccessIsFree == null ||
      access.paidPurchasingAvailable == null ||
      access.verifiedSubscriptionExists == null ||
      access.verifiedSubscriptionActive == null ||
      access.verifiedSubscriptionState == null ||
      !const {'disabled', 'native'}.contains(access.billingMode)) return false;
  if (access.accessPhase == 'free_launch' && !access.launchFree &&
      access.verifiedSubscriptionActive != true) return false;
  if (access.accessPhase == 'paid_enforcement' &&
      (access.verifiedSubscriptionActive != true ||
          access.accessSource != 'verified_store')) return false;
  return access.capabilities['analytics.audience_advanced'] == true &&
      access.capabilities['analytics.discovery_advanced'] == true &&
      access.capabilities['analytics.reports'] == true;
}

bool marketIntelligenceAllowed(AnalyticsAccess? access) {
  return access?.canAccessBasic == true &&
      access?.capabilities['analytics.market_intelligence'] == true &&
      (access?.accessPhase == null ||
          access?.canAccessMarketIntelligence == true);
}

enum AnalyticsPhase { idle, loading, ready, failure }

enum AnalyticsProblemKind {
  network,
  unauthorized,
  forbidden,
  validation,
  rateLimited,
  notFound,
  server,
  incomplete,
}

class AnalyticsProblem {
  const AnalyticsProblem({
    required this.kind,
    required this.statusCode,
    required this.message,
    this.errorCode,
  });

  final AnalyticsProblemKind kind;
  final int statusCode;
  final String message;
  final String? errorCode;

  bool get isOrganizerDenied =>
      kind == AnalyticsProblemKind.forbidden &&
      (errorCode == null || errorCode == 'ORGANIZER_ANALYTICS_FORBIDDEN');

  bool get isPremiumRequired =>
      kind == AnalyticsProblemKind.forbidden &&
      errorCode == 'PREMIUM_ENTITLEMENT_REQUIRED';
}

class AnalyticsOutcome<T> {
  const AnalyticsOutcome.success(this.value) : problem = null;

  const AnalyticsOutcome.failure(this.problem) : value = null;

  final T? value;
  final AnalyticsProblem? problem;

  bool get isSuccess => problem == null && value != null;
}

class AnalyticsHttpResult {
  const AnalyticsHttpResult({required this.statusCode, this.data});

  final int statusCode;
  final dynamic data;
}

class AnalyticsSubscriptionSummary {
  const AnalyticsSubscriptionSummary({
    this.provider,
    this.environment,
    this.plan,
    this.lifecycle,
    this.entitledUntil,
    this.autoRenewing,
    this.canceledAt,
  });

  final String? provider;
  final String? environment;
  final String? plan;
  final String? lifecycle;
  final String? entitledUntil;
  final bool? autoRenewing;
  final String? canceledAt;

  static AnalyticsSubscriptionSummary? fromJson(dynamic raw) {
    final json = parseMap(raw);
    if (json == null) return null;
    return AnalyticsSubscriptionSummary(
      provider: parseString(json['provider']),
      environment: parseString(json['environment']),
      plan: parseString(json['plan']),
      lifecycle: parseString(json['lifecycle']),
      entitledUntil: parseString(json['entitled_until']),
      autoRenewing: json['auto_renewing'] == null
          ? null
          : parseBool(json['auto_renewing']),
      canceledAt: parseString(json['canceled_at']),
    );
  }
}

class AnalyticsProviderState {
  const AnalyticsProviderState({this.configured});

  final bool? configured;

  static AnalyticsProviderState? fromJson(dynamic raw) {
    final json = parseMap(raw);
    if (json == null) return null;
    return AnalyticsProviderState(
      configured:
          json['configured'] == null ? null : parseBool(json['configured']),
    );
  }
}

class AnalyticsAccess {
  const AnalyticsAccess({
    this.tier,
    this.entitlementState,
    this.accessPhase,
    this.accessSource,
    this.organizerAccessIsFree,
    this.paidPurchasingAvailable,
    this.verifiedSubscriptionExists,
    this.verifiedSubscriptionActive,
    this.verifiedSubscriptionState,
    this.billingMode,
    this.canAccessMarketIntelligence,
    this.canAccessBasic,
    this.canAccessPremium,
    this.premiumPurchaseAvailable,
    this.capabilities = const {},
    this.premiumReason,
    this.subscription,
    this.providers = const {},
  });

  final String? tier;
  final String? entitlementState;
  final String? accessPhase;
  final String? accessSource;
  final bool? organizerAccessIsFree;
  final bool? paidPurchasingAvailable;
  final bool? verifiedSubscriptionExists;
  final bool? verifiedSubscriptionActive;
  final String? verifiedSubscriptionState;
  final String? billingMode;
  final bool? canAccessMarketIntelligence;
  bool get knownPhase => const {'restricted', 'free_launch', 'paid_enforcement'}.contains(accessPhase);
  bool get launchFree => accessPhase == 'free_launch' &&
      accessSource == 'launch_free' && organizerAccessIsFree == true;
  final bool? canAccessBasic;
  final bool? canAccessPremium;
  final bool? premiumPurchaseAvailable;
  final Map<String, bool> capabilities;
  final String? premiumReason;
  final AnalyticsSubscriptionSummary? subscription;
  final Map<String, AnalyticsProviderState> providers;

  static AnalyticsAccess? tryParseEnvelope(dynamic body) {
    final data = _successDataMap(body);
    if (data == null) return null;
    return fromJson(data);
  }

  static AnalyticsAccess fromJson(Map<String, dynamic> json) {
    return AnalyticsAccess(
      tier: parseString(json['tier']),
      entitlementState: parseString(json['entitlement_state']),
      accessPhase: parseString(json['access_phase']),
      accessSource: parseString(json['access_source']),
      organizerAccessIsFree: _optionalBool(json['organizer_access_is_free']),
      paidPurchasingAvailable: _optionalBool(json['paid_purchasing_available']),
      verifiedSubscriptionExists: _optionalBool(json['verified_subscription_exists']),
      verifiedSubscriptionActive: _optionalBool(json['verified_subscription_active']),
      verifiedSubscriptionState: parseString(json['verified_subscription_state']),
      billingMode: parseString(json['billing_mode']),
      canAccessMarketIntelligence: _optionalBool(json['can_access_market_intelligence']),
      canAccessBasic: _optionalBool(json['can_access_basic']),
      canAccessPremium: _optionalBool(json['can_access_premium']),
      premiumPurchaseAvailable: _optionalBool(json['premium_purchase_available']),
      capabilities: _boolMap(json['capabilities']),
      premiumReason: parseString(json['premium_reason']),
      subscription: AnalyticsSubscriptionSummary.fromJson(json['subscription']),
      providers: _providerMap(json['providers']),
    );
  }
}

class AnalyticsCounts {
  const AnalyticsCounts({
    this.totalEvents,
    this.draftCount,
    this.nonDraftCount,
    this.publicNonDraftCount,
    this.upcomingCount,
    this.ongoingCount,
    this.completedCount,
    this.pastCount,
    this.cancelledCount,
    this.declinedCount,
    this.openRequestCount,
  });

  final int? totalEvents;
  final int? draftCount;
  final int? nonDraftCount;
  final int? publicNonDraftCount;
  final int? upcomingCount;
  final int? ongoingCount;
  final int? completedCount;
  final int? pastCount;
  final int? cancelledCount;
  final int? declinedCount;
  final int? openRequestCount;

  bool get isAllZero =>
      (totalEvents ?? 0) == 0 &&
      (upcomingCount ?? 0) == 0 &&
      (ongoingCount ?? 0) == 0 &&
      (completedCount ?? 0) == 0;

  static AnalyticsCounts fromJson(dynamic raw) {
    final json = parseMap(raw) ?? const {};
    return AnalyticsCounts(
      totalEvents: parseInt(json['total_events']),
      draftCount: parseInt(json['draft_count']),
      nonDraftCount: parseInt(json['non_draft_count']),
      publicNonDraftCount: parseInt(json['public_non_draft_count']),
      upcomingCount: parseInt(json['upcoming_count']),
      ongoingCount: parseInt(json['ongoing_count']),
      completedCount: parseInt(json['completed_count']),
      pastCount: parseInt(json['past_count']),
      cancelledCount: parseInt(json['cancelled_count']),
      declinedCount: parseInt(json['declined_count']),
      openRequestCount: parseInt(json['open_request_count']),
    );
  }
}

class AnalyticsAudience {
  const AnalyticsAudience({
    this.interestedUsers,
    this.goingUsers,
    this.interestedEventInteractions,
    this.goingEventInteractions,
    this.scope,
    this.usersCount,
    this.eventInteractionsCount,
  });

  final int? interestedUsers;
  final int? goingUsers;
  final int? interestedEventInteractions;
  final int? goingEventInteractions;
  final String? scope;
  final String? usersCount;
  final String? eventInteractionsCount;

  static AnalyticsAudience fromJson(dynamic raw) {
    final json = parseMap(raw) ?? const {};
    return AnalyticsAudience(
      interestedUsers: parseInt(json['interested_users']),
      goingUsers: parseInt(json['going_users']),
      interestedEventInteractions: parseInt(json['interested_event_interactions']),
      goingEventInteractions: parseInt(json['going_event_interactions']),
      scope: parseString(json['scope']),
      usersCount: parseString(json['users_count']),
      eventInteractionsCount: parseString(json['event_interactions_count']),
    );
  }
}

class OrganizerAnalyticsEvent {
  const OrganizerAnalyticsEvent({
    this.id,
    this.eventTitle,
    this.status,
    this.saveDraft,
    this.isPublic,
    this.startDateTime,
    this.endDateTime,
    this.eventTimezone,
    this.location,
    this.lifecycle,
    this.goingUsers,
    this.interestedUsers,
  });

  final int? id;
  final String? eventTitle;
  final String? status;
  final bool? saveDraft;
  final bool? isPublic;
  final String? startDateTime;
  final String? endDateTime;
  final String? eventTimezone;
  final String? location;
  final String? lifecycle;
  final int? goingUsers;
  final int? interestedUsers;

  String get titleLabel => eventTitle ?? 'Untitled event';

  static OrganizerAnalyticsEvent? fromJson(dynamic raw) {
    final json = parseMap(raw);
    if (json == null) return null;
    return OrganizerAnalyticsEvent(
      id: parseInt(json['id']),
      eventTitle: parseString(json['event_title']),
      status: parseString(json['status']),
      saveDraft: json['save_draft'] == null ? null : parseBool(json['save_draft']),
      isPublic: json['is_public'] == null ? null : parseBool(json['is_public']),
      startDateTime: parseString(json['start_date_time']),
      endDateTime: parseString(json['end_date_time']),
      eventTimezone: parseString(json['event_timezone']),
      location: _locationLabel(json['location']),
      lifecycle: parseString(json['lifecycle']),
      goingUsers: parseInt(json['going_users']),
      interestedUsers: parseInt(json['interested_users']),
    );
  }
}

class AnalyticsPagination {
  const AnalyticsPagination({
    this.currentPage,
    this.perPage,
    this.total,
    this.lastPage,
  });

  final int? currentPage;
  final int? perPage;
  final int? total;
  final int? lastPage;

  static AnalyticsPagination fromJson(dynamic raw) {
    final json = parseMap(raw) ?? const {};
    return AnalyticsPagination(
      currentPage: parseInt(json['current_page']),
      perPage: parseInt(json['per_page']),
      total: parseInt(json['total']),
      lastPage: parseInt(json['last_page']),
    );
  }
}

class AnalyticsEventFilters {
  const AnalyticsEventFilters({
    this.lifecycle = 'all',
    this.from,
    this.to,
    this.q,
  });

  final String lifecycle;
  final String? from;
  final String? to;
  final String? q;

  static AnalyticsEventFilters fromJson(dynamic raw) {
    final json = parseMap(raw) ?? const {};
    return AnalyticsEventFilters(
      lifecycle: parseString(json['lifecycle']) ?? 'all',
      from: parseString(json['from']),
      to: parseString(json['to']),
      q: parseString(json['q']),
    );
  }
}

class AnalyticsOverview {
  const AnalyticsOverview({
    this.timezone,
    this.generatedAt,
    this.counts = const AnalyticsCounts(),
    this.audience = const AnalyticsAudience(),
    this.recentEvents = const [],
    this.definitions = const {},
  });

  final String? timezone;
  final String? generatedAt;
  final AnalyticsCounts counts;
  final AnalyticsAudience audience;
  final List<OrganizerAnalyticsEvent> recentEvents;
  final Map<String, String> definitions;

  bool get hasNoEvents =>
      (counts.totalEvents ?? 0) == 0 && recentEvents.isEmpty;

  static AnalyticsOverview? tryParseEnvelope(dynamic body) {
    final data = _successDataMap(body);
    if (data == null) return null;
    return fromJson(data);
  }

  static AnalyticsOverview fromJson(Map<String, dynamic> json) {
    final recent = <OrganizerAnalyticsEvent>[];
    final rawEvents = json['recent_events'];
    if (rawEvents is List) {
      for (final item in rawEvents) {
        final event = OrganizerAnalyticsEvent.fromJson(item);
        if (event != null) recent.add(event);
      }
    }
    return AnalyticsOverview(
      timezone: parseString(json['timezone']),
      generatedAt: parseString(json['generated_at']),
      counts: AnalyticsCounts.fromJson(json['counts']),
      audience: AnalyticsAudience.fromJson(json['audience']),
      recentEvents: recent,
      definitions: _stringMap(json['definitions']),
    );
  }
}

class OrganizerAnalyticsEventPage {
  const OrganizerAnalyticsEventPage({
    this.timezone,
    this.generatedAt,
    this.filters = const AnalyticsEventFilters(),
    this.events = const [],
    this.pagination = const AnalyticsPagination(),
    this.definitions = const {},
  });

  final String? timezone;
  final String? generatedAt;
  final AnalyticsEventFilters filters;
  final List<OrganizerAnalyticsEvent> events;
  final AnalyticsPagination pagination;
  final Map<String, String> definitions;

  static OrganizerAnalyticsEventPage? tryParseEnvelope(dynamic body) {
    final data = _successDataMap(body);
    if (data == null) return null;
    return fromJson(data);
  }

  static OrganizerAnalyticsEventPage fromJson(Map<String, dynamic> json) {
    final events = <OrganizerAnalyticsEvent>[];
    final rawEvents = json['events'];
    if (rawEvents is List) {
      for (final item in rawEvents) {
        final event = OrganizerAnalyticsEvent.fromJson(item);
        if (event != null) events.add(event);
      }
    }
    return OrganizerAnalyticsEventPage(
      timezone: parseString(json['timezone']),
      generatedAt: parseString(json['generated_at']),
      filters: AnalyticsEventFilters.fromJson(json['filters']),
      events: events,
      pagination: AnalyticsPagination.fromJson(json['pagination']),
      definitions: _stringMap(json['definitions']),
    );
  }
}

class EventEngagement {
  const EventEngagement({
    this.goingUsers,
    this.interestedUsers,
    this.counting,
    this.trackedActions = const [],
    this.notTracked = const [],
  });

  final int? goingUsers;
  final int? interestedUsers;
  final String? counting;
  final List<String> trackedActions;
  final List<String> notTracked;

  static EventEngagement fromJson(dynamic raw) {
    final json = parseMap(raw) ?? const {};
    return EventEngagement(
      goingUsers: parseInt(json['going_users']),
      interestedUsers: parseInt(json['interested_users']),
      counting: parseString(json['counting']),
      trackedActions: parseStringList(json['tracked_actions']),
      notTracked: parseStringList(json['not_tracked']),
    );
  }
}

class EventAnalyticsDetail {
  const EventAnalyticsDetail({
    this.timezone,
    this.generatedAt,
    required this.event,
    this.engagement = const EventEngagement(),
  });

  final String? timezone;
  final String? generatedAt;
  final OrganizerAnalyticsEvent event;
  final EventEngagement engagement;

  static EventAnalyticsDetail? tryParseEnvelope(dynamic body) {
    final data = _successDataMap(body);
    if (data == null) return null;
    final event = OrganizerAnalyticsEvent.fromJson(data['event']);
    if (event == null) return null;
    return EventAnalyticsDetail(
      timezone: parseString(data['timezone']),
      generatedAt: parseString(data['generated_at']),
      event: event,
      engagement: EventEngagement.fromJson(data['engagement']),
    );
  }
}

class MusicTagPoint {
  const MusicTagPoint({this.genre, this.count, this.itemId});

  final String? genre;
  final int? count;
  final int? itemId;

  String get label => genre ?? 'Untitled tag';

  static MusicTagPoint? fromJson(dynamic raw) {
    final json = parseMap(raw);
    if (json == null) return null;
    return MusicTagPoint(
      genre: parseString(json['genre']),
      count: parseInt(json['count']),
      itemId: parseInt(json['item_id']),
    );
  }
}

class MusicTagBreakdown {
  const MusicTagBreakdown({
    this.points = const [],
    this.metric,
    this.description,
  });

  final List<MusicTagPoint> points;
  final String? metric;
  final String? description;

  static const fallbackDescription =
      'Count of your events that include this music tag. This is not attendance, impressions, audience preference, or ticket conversion.';

  String get descriptionLabel =>
      (description == null || description!.trim().isEmpty)
          ? fallbackDescription
          : description!.trim();

  static MusicTagBreakdown? tryParseEnvelope(dynamic body) {
    final root = parseMap(body);
    if (root == null || root['status'] != true) return null;
    final raw = root['data'];
    if (raw != null && raw is! List) return null;
    final points = <MusicTagPoint>[];
    if (raw is List) {
      for (final item in raw) {
        final point = MusicTagPoint.fromJson(item);
        if (point != null) points.add(point);
      }
    }
    final meta = parseMap(root['meta']);
    return MusicTagBreakdown(
      points: points,
      metric: parseString(meta?['metric']),
      description: parseString(meta?['description']),
    );
  }
}

class OrganizerEventQuery {
  const OrganizerEventQuery({
    this.lifecycle,
    this.from,
    this.to,
    this.q,
    this.page,
    this.perPage,
  });

  final String? lifecycle;
  final String? from;
  final String? to;
  final String? q;
  final int? page;
  final int? perPage;

  Map<String, dynamic> toQueryParameters() {
    final params = <String, dynamic>{};
    final lifecycleValue = lifecycle?.trim();
    if (lifecycleValue != null &&
        lifecycleValue.isNotEmpty &&
        lifecycleValue != 'all') {
      params['lifecycle'] = lifecycleValue;
    }
    final fromValue = from?.trim();
    if (fromValue != null && fromValue.isNotEmpty) params['from'] = fromValue;
    final toValue = to?.trim();
    if (toValue != null && toValue.isNotEmpty) params['to'] = toValue;
    final search = q?.trim();
    if (search != null && search.isNotEmpty) params['q'] = search;
    if (page != null && page! > 1) params['page'] = page;
    if (perPage != null) params['per_page'] = perPage;
    return params;
  }
}

abstract final class OrganizerAnalyticsPaths {
  static const access = 'organizer/analytics/access';
  static const overview = 'organizer/analytics/overview';
  static const events = 'organizer/analytics/events';
  static const musicTags = 'show-analytics-chart';

  static String event(int eventId) => 'organizer/events/$eventId/analytics';
}

const List<String> kOrganizerEventLifecycles = [
  'all',
  'draft',
  'non_draft',
  'upcoming',
  'ongoing',
  'past',
  'completed',
  'cancelled',
  'declined',
  'open_request',
];

String analyticsLifecycleLabel(String? lifecycle) {
  switch (lifecycle) {
    case 'all':
      return 'All events';
    case 'draft':
      return 'Drafts';
    case 'non_draft':
      return 'Not drafts';
    case 'upcoming':
      return 'Upcoming';
    case 'ongoing':
      return 'Ongoing';
    case 'past':
      return 'Past';
    case 'completed':
      return 'Completed';
    case 'cancelled':
      return 'Cancelled';
    case 'declined':
      return 'Declined';
    case 'open_request':
      return 'Open requests';
    default:
      final text = lifecycle?.trim();
      if (text == null || text.isEmpty) return 'Other';
      return text;
  }
}

String formatAnalyticsMetric(int? value) => value == null ? '—' : '$value';

String formatAnalyticsWhen(String? raw) {
  final text = raw?.trim();
  if (text == null || text.isEmpty) return 'Date not set';
  final parsed = DateTime.tryParse(text.replaceFirst(' ', 'T'));
  if (parsed == null) return text;
  final month = parsed.month.toString().padLeft(2, '0');
  final day = parsed.day.toString().padLeft(2, '0');
  final hour = parsed.hour.toString().padLeft(2, '0');
  final minute = parsed.minute.toString().padLeft(2, '0');
  return '${parsed.year}-$month-$day $hour:$minute';
}

AnalyticsProblem? classifyAnalyticsHttp(AnalyticsHttpResult http) {
  final code = http.statusCode;
  if (code == 200 || code == 201) {
    final root = parseMap(http.data);
    if (root == null) {
      return AnalyticsProblem(
        kind: AnalyticsProblemKind.incomplete,
        statusCode: code,
        message: 'Analytics response was incomplete.',
      );
    }
    if (root['status'] == false) {
      return _problem(
        statusCode: code,
        data: http.data,
        fallbackKind: AnalyticsProblemKind.server,
        fallbackMessage: 'Analytics could not be loaded.',
      );
    }
    return null;
  }
  return _problem(
    statusCode: code,
    data: http.data,
    fallbackKind: code == 0
        ? AnalyticsProblemKind.network
        : AnalyticsProblemKind.server,
    fallbackMessage: code == 0
        ? 'You appear to be offline. Check your connection and try again.'
        : 'Analytics could not be loaded.',
  );
}

AnalyticsProblem _problem({
  required int statusCode,
  required dynamic data,
  required AnalyticsProblemKind fallbackKind,
  required String fallbackMessage,
}) {
  final errorCode = _errorCode(data);
  final serverMessage = _message(data);
  final kind = switch (statusCode) {
    0 => AnalyticsProblemKind.network,
    401 => AnalyticsProblemKind.unauthorized,
    403 => AnalyticsProblemKind.forbidden,
    404 => AnalyticsProblemKind.notFound,
    422 => AnalyticsProblemKind.validation,
    429 => AnalyticsProblemKind.rateLimited,
    >= 500 => AnalyticsProblemKind.server,
    _ => fallbackKind,
  };
  return AnalyticsProblem(
    kind: kind,
    statusCode: statusCode,
    errorCode: errorCode,
    message: _messageFor(kind, serverMessage, fallbackMessage),
  );
}

String _messageFor(
  AnalyticsProblemKind kind,
  String? serverMessage,
  String fallbackMessage,
) {
  if (kind == AnalyticsProblemKind.unauthorized) {
    return 'Your session has expired. Sign in again.';
  }
  if (kind == AnalyticsProblemKind.rateLimited) {
    return (serverMessage == null || serverMessage.isEmpty)
        ? 'Too many analytics requests. Wait a moment and try again.'
        : serverMessage;
  }
  if (kind == AnalyticsProblemKind.network) {
    return 'You appear to be offline. Check your connection and try again.';
  }
  if (serverMessage != null && serverMessage.isNotEmpty) return serverMessage;
  return fallbackMessage;
}

String? _errorCode(dynamic data) {
  final root = parseMap(data);
  return parseString(root?['error_code']);
}

String? _message(dynamic data) {
  final root = parseMap(data);
  if (root == null) return null;
  final direct = parseString(root['message']);
  if (direct != null) return direct;
  return parseString(root['data']);
}

/// The `data` object of a `{status: true, data: {...}}` envelope.
Map<String, dynamic>? analyticsSuccessData(dynamic body) => _successDataMap(body);

Map<String, String> analyticsStringMap(dynamic raw) => _stringMap(raw);

Map<String, dynamic>? _successDataMap(dynamic body) {
  final root = parseMap(body);
  if (root == null || root['status'] != true) return null;
  return parseMap(root['data']);
}

bool? _optionalBool(dynamic value) {
  if (value == null) return null;
  return parseBool(value);
}

Map<String, bool> _boolMap(dynamic raw) {
  final json = parseMap(raw);
  if (json == null) return const {};
  final result = <String, bool>{};
  json.forEach((key, value) {
    if (value != null) result[key] = parseBool(value);
  });
  return result;
}

Map<String, AnalyticsProviderState> _providerMap(dynamic raw) {
  final json = parseMap(raw);
  if (json == null) return const {};
  final result = <String, AnalyticsProviderState>{};
  json.forEach((key, value) {
    final state = AnalyticsProviderState.fromJson(value);
    if (state != null) result[key] = state;
  });
  return result;
}

Map<String, String> _stringMap(dynamic raw) {
  final json = parseMap(raw);
  if (json == null) return const {};
  final result = <String, String>{};
  json.forEach((key, value) {
    final text = parseString(value);
    if (text != null) result[key] = text;
  });
  return result;
}

String? _locationLabel(dynamic value) {
  final map = parseMap(value);
  if (map != null) {
    return parseString(
      map['formatted_address'] ?? map['address'] ?? map['name'],
    );
  }
  return parseString(value);
}
