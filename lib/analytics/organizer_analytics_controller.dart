import 'package:flutter/foundation.dart';
import 'package:groovkin/analytics/organizer_analytics_models.dart';
import 'package:groovkin/analytics/organizer_analytics_repository.dart';

/// Live analytics controllers register here so logout, profile switch, and
/// authentication failure can drop the previous user's data.
abstract final class AnalyticsSessionBindings {
  static final List<VoidCallback> _clearers = [];

  static void register(VoidCallback clearer) {
    if (!_clearers.contains(clearer)) _clearers.add(clearer);
  }

  static void unregister(VoidCallback clearer) {
    _clearers.remove(clearer);
  }

  static void clearAll() {
    for (final clearer in List<VoidCallback>.from(_clearers)) {
      clearer();
    }
  }
}

void clearCachedOrganizerAnalytics() {
  AnalyticsSessionBindings.clearAll();
}

class OrganizerAnalyticsController extends ChangeNotifier {
  OrganizerAnalyticsController({OrganizerAnalyticsGateway? gateway})
      : gateway = gateway ?? OrganizerAnalyticsRepository() {
    AnalyticsSessionBindings.register(_onSessionCleared);
  }

  final OrganizerAnalyticsGateway gateway;

  AnalyticsPhase phase = AnalyticsPhase.idle;
  AnalyticsProblem? problem;
  AnalyticsAccess? access;
  AnalyticsOverview? overview;
  OrganizerAnalyticsEventPage? eventsPage;
  MusicTagBreakdown? musicTags;
  AnalyticsProblem? eventsProblem;
  AnalyticsProblem? musicTagProblem;
  bool eventsLoading = false;
  String? filterError;

  String lifecycle = 'all';
  String? from;
  String? to;
  String query = '';
  int page = 1;

  int _ticket = 0;
  int _eventsTicket = 0;
  bool _disposed = false;

  bool get showsBasic => basicAnalyticsAllowed(access);

  bool get showsAdvanced => advancedAnalyticsUnlocked(access);

  bool get showsMarketIntelligence => marketIntelligenceAllowed(access);

  bool get eventsEmpty =>
      overview != null &&
      (overview!.counts.totalEvents ?? 0) == 0 &&
      (eventsPage?.events.isEmpty ?? true);

  void _onSessionCleared() => clear();

  Future<void> load() async {
    final ticket = ++_ticket;
    _eventsTicket++;
    phase = AnalyticsPhase.loading;
    problem = null;
    eventsProblem = null;
    musicTagProblem = null;
    filterError = null;
    eventsLoading = false;
    _notify();

    final accessOutcome = await gateway.fetchAccess();
    if (!_current(ticket)) return;
    if (!accessOutcome.isSuccess) {
      access = null;
      overview = null;
      eventsPage = null;
      musicTags = null;
      problem = accessOutcome.problem;
      phase = AnalyticsPhase.failure;
      _notify();
      return;
    }

    access = accessOutcome.value;
    if (!showsBasic) {
      overview = null;
      eventsPage = null;
      musicTags = null;
      problem = const AnalyticsProblem(
        kind: AnalyticsProblemKind.forbidden,
        statusCode: 403,
        errorCode: 'ORGANIZER_ANALYTICS_FORBIDDEN',
        message: 'Basic analytics are not available for this account.',
      );
      phase = AnalyticsPhase.failure;
      _notify();
      return;
    }

    final results = await Future.wait([
      gateway.fetchOverview(),
      gateway.fetchEvents(_eventQuery()),
      gateway.fetchMusicTags(),
    ]);
    if (!_current(ticket)) return;

    final overviewOutcome = results[0] as AnalyticsOutcome<AnalyticsOverview>;
    final eventsOutcome =
        results[1] as AnalyticsOutcome<OrganizerAnalyticsEventPage>;
    final tagsOutcome = results[2] as AnalyticsOutcome<MusicTagBreakdown>;

    if (!overviewOutcome.isSuccess) {
      overview = null;
      eventsPage = null;
      musicTags = null;
      problem = overviewOutcome.problem;
      phase = AnalyticsPhase.failure;
      _notify();
      return;
    }

    overview = overviewOutcome.value;
    _applyEvents(eventsOutcome);
    _applyTags(tagsOutcome);
    phase = AnalyticsPhase.ready;
    _notify();
  }

  Future<void> retry() => load();

  /// Re-reads the server entitlement without reloading the whole page.
  Future<void> refreshAccess() async {
    if (phase == AnalyticsPhase.idle || phase == AnalyticsPhase.failure) return load();
    if (phase != AnalyticsPhase.ready) return;
    final ticket = _ticket;
    final outcome = await gateway.fetchAccess();
    if (!_current(ticket) || phase != AnalyticsPhase.ready) return;
    if (!outcome.isSuccess) {
      final problem = outcome.problem!;
      if (problem.kind == AnalyticsProblemKind.unauthorized ||
          problem.isOrganizerDenied) {
        _failWith(problem);
      } else {
        access = null;
        _notify();
      }
      return;
    }
    final next = outcome.value!;
    if (!basicAnalyticsAllowed(next)) {
      _failWith(
        const AnalyticsProblem(
          kind: AnalyticsProblemKind.forbidden,
          statusCode: 403,
          errorCode: 'ORGANIZER_ANALYTICS_FORBIDDEN',
          message: 'Basic analytics are not available for this account.',
        ),
      );
      return;
    }
    access = next;
    _notify();
  }

  void _failWith(AnalyticsProblem next) {
    _ticket++;
    _eventsTicket++;
    access = null;
    overview = null;
    eventsPage = null;
    musicTags = null;
    eventsLoading = false;
    problem = next;
    phase = AnalyticsPhase.failure;
    _notify();
  }

  Future<void> applyEventFilters({
    String? lifecycle,
    Object? from = _keepFilter,
    Object? to = _keepFilter,
    Object? query = _keepFilter,
  }) async {
    final nextLifecycle = lifecycle ?? this.lifecycle;
    final nextFrom =
        identical(from, _keepFilter) ? this.from : _blankToNull(from as String?);
    final nextTo =
        identical(to, _keepFilter) ? this.to : _blankToNull(to as String?);
    final nextQuery = identical(query, _keepFilter)
        ? this.query
        : (query as String? ?? '');
    if (!_datesAreOrdered(nextFrom, nextTo)) {
      filterError = 'The end date must be on or after the start date.';
      _notify();
      return;
    }
    this.lifecycle = nextLifecycle;
    this.from = _blankToNull(nextFrom);
    this.to = _blankToNull(nextTo);
    this.query = nextQuery;
    page = 1;
    filterError = null;
    await reloadEvents();
  }

  Future<void> changePage(int nextPage) async {
    if (nextPage < 1 || nextPage == page) return;
    page = nextPage;
    await reloadEvents();
  }

  Future<void> reloadEvents() async {
    final ticket = ++_eventsTicket;
    final loadTicket = _ticket;
    eventsLoading = true;
    eventsProblem = null;
    _notify();
    final outcome = await gateway.fetchEvents(_eventQuery());
    if (ticket != _eventsTicket || loadTicket != _ticket || _disposed) return;
    _applyEvents(outcome);
    eventsLoading = false;
    _notify();
  }

  void clear() {
    _ticket++;
    _eventsTicket++;
    phase = AnalyticsPhase.idle;
    problem = null;
    access = null;
    overview = null;
    eventsPage = null;
    musicTags = null;
    eventsProblem = null;
    musicTagProblem = null;
    eventsLoading = false;
    filterError = null;
    lifecycle = 'all';
    from = null;
    to = null;
    query = '';
    page = 1;
    _notify();
  }

  OrganizerEventQuery _eventQuery() {
    return OrganizerEventQuery(
      lifecycle: lifecycle,
      from: from,
      to: to,
      q: query,
      page: page,
    );
  }

  void _applyEvents(AnalyticsOutcome<OrganizerAnalyticsEventPage> outcome) {
    if (outcome.isSuccess) {
      eventsPage = outcome.value;
      eventsProblem = null;
      final echoed = outcome.value?.filters;
      if (echoed != null) {
        lifecycle = echoed.lifecycle;
        from = echoed.from;
        to = echoed.to;
        if (echoed.q != null) query = echoed.q!;
      }
      final current = outcome.value?.pagination.currentPage;
      if (current != null && current > 0) page = current;
      return;
    }
    eventsPage = null;
    eventsProblem = outcome.problem;
  }

  void _applyTags(AnalyticsOutcome<MusicTagBreakdown> outcome) {
    if (outcome.isSuccess) {
      musicTags = outcome.value;
      musicTagProblem = null;
      return;
    }
    musicTags = null;
    musicTagProblem = outcome.problem;
  }

  bool _current(int ticket) => ticket == _ticket && !_disposed;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    AnalyticsSessionBindings.unregister(_onSessionCleared);
    super.dispose();
  }
}

class EventAnalyticsController extends ChangeNotifier {
  EventAnalyticsController({
    required this.eventId,
    OrganizerAnalyticsGateway? gateway,
  }) : gateway = gateway ?? OrganizerAnalyticsRepository() {
    AnalyticsSessionBindings.register(_onSessionCleared);
  }

  final int eventId;
  final OrganizerAnalyticsGateway gateway;

  AnalyticsPhase phase = AnalyticsPhase.idle;
  AnalyticsProblem? problem;
  EventAnalyticsDetail? detail;
  int _ticket = 0;
  bool _disposed = false;

  void _onSessionCleared() => clear();

  Future<void> load() async {
    final ticket = ++_ticket;
    phase = AnalyticsPhase.loading;
    problem = null;
    _notify();
    final outcome = await gateway.fetchEvent(eventId);
    if (ticket != _ticket || _disposed) return;
    if (!outcome.isSuccess) {
      detail = null;
      problem = outcome.problem;
      phase = AnalyticsPhase.failure;
      _notify();
      return;
    }
    detail = outcome.value;
    phase = AnalyticsPhase.ready;
    _notify();
  }

  void clear() {
    _ticket++;
    detail = null;
    problem = null;
    phase = AnalyticsPhase.idle;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    AnalyticsSessionBindings.unregister(_onSessionCleared);
    super.dispose();
  }
}

bool _datesAreOrdered(String? from, String? to) {
  final start = from?.trim();
  final end = to?.trim();
  if (start == null || start.isEmpty || end == null || end.isEmpty) {
    return true;
  }
  return end.compareTo(start) >= 0;
}

const Object _keepFilter = Object();

String? _blankToNull(String? value) {
  final text = value?.trim();
  if (text == null || text.isEmpty) return null;
  return text;
}
