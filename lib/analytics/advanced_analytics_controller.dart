import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:groovkin/analytics/advanced_analytics_models.dart';
import 'package:groovkin/analytics/organizer_analytics_controller.dart';
import 'package:groovkin/analytics/organizer_analytics_models.dart';
import 'package:groovkin/analytics/organizer_analytics_repository.dart';

enum AdvancedSection { overview, trends, discovery, top, compare, audience }

extension AdvancedSectionInfo on AdvancedSection {
  String get label => switch (this) {
        AdvancedSection.overview => 'Overview',
        AdvancedSection.trends => 'Trends',
        AdvancedSection.discovery => 'Discovery',
        AdvancedSection.top => 'Top events',
        AdvancedSection.compare => 'Compare',
        AdvancedSection.audience => 'Audience',
      };

  bool get usesRange => this != AdvancedSection.audience;
}

/// Server-confirmed state of Premium access for this screen.
enum AdvancedGate {
  idle,
  checking,
  unlocked,
  locked,
  revoked,
  forbidden,
  unauthorized,
  failure,
}

class AdvancedSlice<T> {
  AnalyticsPhase phase = AnalyticsPhase.idle;
  T? value;
  AnalyticsProblem? problem;
  String? key;
  int _ticket = 0;

  bool get isLoading => phase == AnalyticsPhase.loading;

  void _reset() {
    _ticket++;
    phase = AnalyticsPhase.idle;
    value = null;
    problem = null;
    key = null;
  }
}

class _CacheEntry {
  const _CacheEntry(this.value, this.storedAt);

  final Object value;
  final DateTime storedAt;
}

class AdvancedAnalyticsController extends ChangeNotifier {
  AdvancedAnalyticsController({
    AdvancedAnalyticsGateway? gateway,
    DateTime Function()? clock,
    this.accessMaxAge = const Duration(minutes: 5),
    this.dataMaxAge = const Duration(minutes: 5),
  })  : gateway = gateway ?? OrganizerAnalyticsRepository(),
        _clock = clock ?? DateTime.now {
    AnalyticsSessionBindings.register(_onSessionCleared);
  }

  final AdvancedAnalyticsGateway gateway;
  final Duration accessMaxAge;
  final Duration dataMaxAge;
  final DateTime Function() _clock;

  AdvancedGate gate = AdvancedGate.idle;
  AnalyticsAccess? access;
  AnalyticsProblem? gateProblem;

  AdvancedSection section = AdvancedSection.overview;
  AdvancedRange range = AdvancedRange.last7Days;
  String trendMetric = kAdvancedMetrics.first;
  String topMetric = kAdvancedMetrics.first;
  String compareMetric = kAdvancedMetrics.first;

  final overview = AdvancedSlice<AdvancedOverview>();
  final trends = AdvancedSlice<AdvancedTrend>();
  final discovery = AdvancedSlice<AdvancedDiscovery>();
  final top = AdvancedSlice<AdvancedTopEvents>();
  final comparison = AdvancedSlice<EventComparison>();
  final audience = AdvancedSlice<AudienceInsights>();
  final event = AdvancedSlice<AdvancedEventAnalytics>();

  int? activeEventId;

  final List<OrganizerAnalyticsEvent> _compareSelection = [];
  bool _compareRequested = false;
  String? compareMessage;

  List<OrganizerAnalyticsEvent> pickerEvents = const [];
  AnalyticsPagination? _pickerPagination;
  bool pickerLoading = false;
  AnalyticsProblem? pickerProblem;
  String pickerQuery = '';
  int _pickerTicket = 0;

  DateTime? _accessCheckedAt;
  Future<void>? _accessInFlight;
  int _session = 0;
  bool _disposed = false;

  static const _cacheLimit = 32;
  final LinkedHashMap<String, _CacheEntry> _cache = LinkedHashMap();

  bool get unlocked => gate == AdvancedGate.unlocked;

  List<OrganizerAnalyticsEvent> get compareSelection =>
      List.unmodifiable(_compareSelection);

  bool get pickerHasMore {
    final current = _pickerPagination?.currentPage ?? 1;
    final last = _pickerPagination?.lastPage ?? 1;
    return current < last;
  }

  String? get compareValidation {
    final count = _compareSelection.length;
    if (count < kCompareMinEvents) {
      return 'Choose at least $kCompareMinEvents events to compare.';
    }
    if (count > kCompareMaxEvents) {
      return 'You can compare up to $kCompareMaxEvents events.';
    }
    return null;
  }

  bool isCompareSelected(int eventId) =>
      _compareSelection.any((item) => item.id == eventId);

  void _onSessionCleared() => clear();

  /// Always asks Laravel before showing Premium data.
  Future<void> open() async {
    await ensureAccess(force: true);
    if (unlocked) await loadCurrent();
  }

  Future<void> openEvent(int eventId) async {
    activeEventId = eventId;
    await ensureAccess();
    if (unlocked) await loadEvent(eventId);
  }

  /// Runs from a widget's dispose, so it must not notify listeners.
  void closeEvent(int eventId) {
    if (activeEventId != eventId) return;
    activeEventId = null;
    event._reset();
  }

  Future<void> refresh() async {
    await ensureAccess(force: true);
    if (!unlocked) return;
    final eventId = activeEventId;
    if (eventId != null) {
      await loadEvent(eventId, force: true);
    } else {
      await loadCurrent(force: true);
    }
  }

  /// A purchase, expiry, or refund can change while the app is away.
  Future<void> onAppResumed() async {
    final before = gate;
    await ensureAccess(force: true);
    if (!unlocked || before == AdvancedGate.unlocked) return;
    final eventId = activeEventId;
    if (eventId != null) {
      await loadEvent(eventId);
    } else {
      await loadCurrent();
    }
  }

  Future<void> ensureAccess({bool force = false}) {
    if (!force && unlocked && _accessFresh) return Future.value();
    final inFlight = _accessInFlight;
    if (inFlight != null) return inFlight;
    final future = _checkAccess();
    _accessInFlight = future;
    return future.whenComplete(() {
      if (identical(_accessInFlight, future)) _accessInFlight = null;
    });
  }

  bool get _accessFresh {
    final checked = _accessCheckedAt;
    return checked != null && _clock().difference(checked) < accessMaxAge;
  }

  Future<void> _checkAccess() async {
    final session = _session;
    final previous = gate;
    if (previous != AdvancedGate.unlocked) {
      gate = AdvancedGate.checking;
      gateProblem = null;
      _notify();
    }
    final outcome = await gateway.fetchAccess();
    if (session != _session || _disposed) return;

    if (!outcome.isSuccess) {
      final problem = outcome.problem!;
      if (problem.kind == AnalyticsProblemKind.unauthorized) {
        _lockOut(AdvancedGate.unauthorized, problem);
      } else if (problem.isOrganizerDenied) {
        _lockOut(AdvancedGate.forbidden, problem);
      } else if (previous == AdvancedGate.unlocked) {
        // Each Premium request is still checked by Laravel, so a transient
        // failure keeps the screen and retries the check next time.
        _accessCheckedAt = null;
      } else {
        gate = AdvancedGate.failure;
        gateProblem = problem;
      }
      _notify();
      return;
    }

    final next = outcome.value!;
    access = next;
    _accessCheckedAt = _clock();
    gateProblem = null;
    if (!basicAnalyticsAllowed(next)) {
      _lockOut(
        AdvancedGate.forbidden,
        const AnalyticsProblem(
          kind: AnalyticsProblemKind.forbidden,
          statusCode: 403,
          errorCode: 'ORGANIZER_ANALYTICS_FORBIDDEN',
          message: 'Analytics are available to event organizer profiles only.',
        ),
      );
    } else if (advancedAnalyticsUnlocked(next)) {
      gate = AdvancedGate.unlocked;
    } else {
      _dropPremiumData();
      gate = previous == AdvancedGate.unlocked ||
              previous == AdvancedGate.revoked
          ? AdvancedGate.revoked
          : AdvancedGate.locked;
    }
    _notify();
  }

  void _lockOut(AdvancedGate next, AnalyticsProblem problem) {
    _dropPremiumData();
    access = null;
    _accessCheckedAt = null;
    gate = next;
    gateProblem = problem;
  }

  void _revokePremium(AnalyticsProblem problem) {
    _dropPremiumData();
    _accessCheckedAt = null;
    gate = AdvancedGate.revoked;
    gateProblem = problem;
  }

  void selectSection(AdvancedSection next) {
    if (section == next) return;
    section = next;
    compareMessage = null;
    _notify();
    loadCurrent();
  }

  void setRange(AdvancedRange next) {
    if (range == next) return;
    range = next;
    _notify();
    final eventId = activeEventId;
    if (eventId != null) {
      loadEvent(eventId);
    } else {
      loadCurrent();
    }
  }

  void setTrendMetric(String metric) {
    if (trendMetric == metric || !kAdvancedMetrics.contains(metric)) return;
    trendMetric = metric;
    _notify();
    if (section == AdvancedSection.trends) loadCurrent();
  }

  void setTopMetric(String metric) {
    if (topMetric == metric || !kAdvancedMetrics.contains(metric)) return;
    topMetric = metric;
    _notify();
    if (section == AdvancedSection.top) loadCurrent();
  }

  /// Display choice only. The comparison payload already has every count.
  void setCompareMetric(String metric) {
    if (compareMetric == metric || !kAdvancedMetrics.contains(metric)) return;
    compareMetric = metric;
    _notify();
  }

  Future<void> loadCurrent({bool force = false}) async {
    await ensureAccess();
    if (!unlocked) return;
    final r = range;
    switch (section) {
      case AdvancedSection.overview:
        await _load(
          overview,
          'overview:${r.cacheKey}',
          () => gateway.fetchAdvancedOverview(r),
          force: force,
        );
      case AdvancedSection.trends:
        final metric = trendMetric;
        await _load(
          trends,
          'trends:$metric:${r.cacheKey}',
          () => gateway.fetchAdvancedTrend(r, metric),
          force: force,
        );
      case AdvancedSection.discovery:
        await _load(
          discovery,
          'discovery:${r.cacheKey}',
          () => gateway.fetchAdvancedDiscovery(r),
          force: force,
        );
      case AdvancedSection.top:
        final metric = topMetric;
        await _load(
          top,
          'top:$metric:${r.cacheKey}',
          () => gateway.fetchAdvancedTop(r, metric),
          force: force,
        );
      case AdvancedSection.compare:
        if (_compareRequested && compareValidation == null) {
          await _runComparison(force: force);
        }
      case AdvancedSection.audience:
        await _load(
          audience,
          'audience',
          gateway.fetchAdvancedAudience,
          force: force,
        );
    }
  }

  Future<void> loadEvent(int eventId, {bool force = false}) async {
    await ensureAccess();
    if (!unlocked) return;
    final r = range;
    await _load(
      event,
      'event:$eventId:${r.cacheKey}',
      () => gateway.fetchAdvancedEvent(eventId, r),
      force: force,
    );
  }

  void toggleCompareEvent(OrganizerAnalyticsEvent item) {
    final id = item.id;
    if (id == null) return;
    if (isCompareSelected(id)) {
      _compareSelection.removeWhere((selected) => selected.id == id);
      compareMessage = null;
    } else if (_compareSelection.length >= kCompareMaxEvents) {
      compareMessage = 'You can compare up to $kCompareMaxEvents events.';
      _notify();
      return;
    } else {
      _compareSelection.add(item);
      compareMessage = null;
    }
    _compareRequested = false;
    comparison._reset();
    _notify();
  }

  void removeCompareEvent(int eventId) {
    if (!isCompareSelected(eventId)) return;
    _compareSelection.removeWhere((selected) => selected.id == eventId);
    _compareRequested = false;
    compareMessage = null;
    comparison._reset();
    _notify();
  }

  Future<void> runComparison() async {
    final invalid = compareValidation;
    if (invalid != null) {
      compareMessage = invalid;
      _notify();
      return;
    }
    compareMessage = null;
    _compareRequested = true;
    await ensureAccess();
    if (!unlocked) return;
    await _runComparison();
  }

  Future<void> _runComparison({bool force = false}) {
    final ids = [
      for (final item in _compareSelection)
        if (item.id != null) item.id!,
    ];
    final r = range;
    return _load(
      comparison,
      'compare:${ids.join(',')}:${r.cacheKey}',
      () => gateway.fetchAdvancedComparison(ids, r),
      force: force,
    );
  }

  Future<void> loadPickerEvents({String? query, bool more = false}) async {
    if (!unlocked) return;
    if (more && (pickerLoading || !pickerHasMore)) return;
    final q = (query ?? pickerQuery).trim();
    final nextPage = more ? (_pickerPagination?.currentPage ?? 1) + 1 : 1;
    final ticket = ++_pickerTicket;
    final session = _session;
    pickerQuery = q;
    pickerLoading = true;
    pickerProblem = null;
    if (!more) {
      pickerEvents = const [];
      _pickerPagination = null;
    }
    _notify();
    final outcome = await gateway.fetchEvents(
      OrganizerEventQuery(q: q, page: nextPage, perPage: 50),
    );
    if (ticket != _pickerTicket || session != _session || _disposed) return;
    pickerLoading = false;
    if (outcome.isSuccess) {
      final page = outcome.value!;
      final fresh = page.events.where((item) => item.id != null);
      pickerEvents = more ? [...pickerEvents, ...fresh] : fresh.toList();
      _pickerPagination = page.pagination;
    } else {
      final problem = outcome.problem!;
      if (problem.kind == AnalyticsProblemKind.unauthorized) {
        _lockOut(AdvancedGate.unauthorized, problem);
      } else if (problem.isOrganizerDenied) {
        _lockOut(AdvancedGate.forbidden, problem);
      } else {
        pickerProblem = problem;
      }
    }
    _notify();
  }

  Future<void> _load<T extends Object>(
    AdvancedSlice<T> slice,
    String key,
    Future<AnalyticsOutcome<T>> Function() fetch, {
    bool force = false,
  }) async {
    if (!unlocked || _disposed) return;
    if (!force &&
        slice.key == key &&
        (slice.phase == AnalyticsPhase.loading ||
            slice.phase == AnalyticsPhase.ready)) {
      return;
    }
    if (!force) {
      final cached = _cached<T>(key);
      if (cached != null) {
        slice
          .._ticket += 1
          ..key = key
          ..value = cached
          ..problem = null
          ..phase = AnalyticsPhase.ready;
        _notify();
        return;
      }
    }
    final ticket = ++slice._ticket;
    final session = _session;
    slice
      ..key = key
      ..phase = AnalyticsPhase.loading
      ..problem = null
      ..value = null;
    _notify();

    final outcome = await fetch();
    if (_disposed || session != _session || ticket != slice._ticket) return;

    if (outcome.isSuccess) {
      final value = outcome.value as T;
      _store(key, value);
      slice
        ..value = value
        ..phase = AnalyticsPhase.ready;
      _notify();
      return;
    }

    final problem = outcome.problem!;
    if (problem.isPremiumRequired) {
      _revokePremium(problem);
    } else if (problem.kind == AnalyticsProblemKind.unauthorized) {
      _lockOut(AdvancedGate.unauthorized, problem);
    } else if (problem.isOrganizerDenied) {
      _lockOut(AdvancedGate.forbidden, problem);
    } else {
      slice
        ..phase = AnalyticsPhase.failure
        ..problem = problem;
    }
    _notify();
  }

  T? _cached<T extends Object>(String key) {
    final entry = _cache[key];
    if (entry == null) return null;
    if (_clock().difference(entry.storedAt) >= dataMaxAge ||
        entry.value is! T) {
      _cache.remove(key);
      return null;
    }
    return entry.value as T;
  }

  void _store(String key, Object value) {
    _cache.remove(key);
    _cache[key] = _CacheEntry(value, _clock());
    while (_cache.length > _cacheLimit) {
      _cache.remove(_cache.keys.first);
    }
  }

  void _dropPremiumData() {
    _cache.clear();
    overview._reset();
    trends._reset();
    discovery._reset();
    top._reset();
    comparison._reset();
    audience._reset();
    event._reset();
    _compareSelection.clear();
    _compareRequested = false;
    compareMessage = null;
    _pickerTicket++;
    pickerEvents = const [];
    _pickerPagination = null;
    pickerLoading = false;
    pickerProblem = null;
    pickerQuery = '';
  }

  void clear() {
    _session++;
    _accessInFlight = null;
    _accessCheckedAt = null;
    access = null;
    gate = AdvancedGate.idle;
    gateProblem = null;
    _dropPremiumData();
    section = AdvancedSection.overview;
    range = AdvancedRange.last7Days;
    trendMetric = kAdvancedMetrics.first;
    topMetric = kAdvancedMetrics.first;
    compareMetric = kAdvancedMetrics.first;
    activeEventId = null;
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
