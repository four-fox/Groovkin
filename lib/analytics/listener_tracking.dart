import 'dart:async';

import 'package:flutter/widgets.dart';

/// Where a listener saw or opened an event. Sources match the Laravel contract.
enum ListenerSurface { recommendation, search, eventList, direct }

/// `POST analytics/events`. At most 20 facts, and no organizer id or metadata.
abstract final class ListenerTrackingPaths {
  static const events = 'analytics/events';
  static const batchMax = 20;
}

const Map<String, Duration> kListenerTrackingWindows = {
  'event_detail_view': Duration(seconds: 1800),
  'recommendation_impression': Duration(seconds: 1800),
  'search_impression': Duration(seconds: 1800),
  'event_open_from_recommendation': Duration(seconds: 900),
  'event_open_from_search': Duration(seconds: 900),
};

const Set<String> _trackableStatuses = {
  'accepted',
  'scheduled',
  'completed',
  'acknowledged',
};

const Set<String> recommendationFeedUrls = {
  'recommended-for-you-events',
  'v2/events/recommended',
};

const Duration kListenerFactMaxAge = Duration(hours: 24);

/// Client-side mirror of Laravel's trackable-event rule. A missing status or
/// visibility flag is left for the server.
bool listenerEventIsTrackable({
  int? saveDraft,
  String? status,
  int? isPublic,
}) {
  if (saveDraft == 1) return false;
  if (isPublic == 0) return false;
  if (status == null || status.isEmpty) return true;
  return _trackableStatuses.contains(status);
}

bool feedRecordsRecommendation(String? url) =>
    url != null && recommendationFeedUrls.contains(url);

ListenerSurface listenerSurfaceForFeed(String? url) =>
    feedRecordsRecommendation(url)
        ? ListenerSurface.recommendation
        : ListenerSurface.eventList;

/// True when the cards in memory were produced by [requestedUrl].
/// A failed reload leaves the previous feed's URL in place, so this stays
/// false and those cards must not be shown as the new route.
bool displayedFeedMatchesRequest({
  required String? requestedUrl,
  required String? loadedFeedUrl,
}) {
  return requestedUrl != null &&
      requestedUrl.isNotEmpty &&
      loadedFeedUrl != null &&
      loadedFeedUrl == requestedUrl;
}

/// Recommendation tracking is allowed only when the visible cards came from
/// the recommendation route that requested them. A mismatch, including a
/// failed reload that still holds another feed, stays on event_list and
/// therefore emits no recommendation impression or open.
ListenerSurface listenerSurfaceForDisplayedFeed({
  required String? requestedUrl,
  required String? loadedFeedUrl,
}) {
  if (!displayedFeedMatchesRequest(
    requestedUrl: requestedUrl,
    loadedFeedUrl: loadedFeedUrl,
  )) {
    return ListenerSurface.eventList;
  }
  return listenerSurfaceForFeed(requestedUrl);
}

/// View-all impression wrapper. Organizers and non-recommendation surfaces
/// never emit listener impressions.
bool viewAllRecordsListenerImpression({
  required bool listenerRole,
  required ListenerSurface surface,
}) {
  return listenerRole && surface == ListenerSurface.recommendation;
}

/// Listener opens are recorded only for a listener, and only for the feed
/// that actually produced the cards. Organizers and mismatched reloads do not.
bool viewAllMayOpenDisplayedFeed({
  required bool listenerRole,
  required String? requestedUrl,
  required String? loadedFeedUrl,
}) {
  return listenerRole &&
      displayedFeedMatchesRequest(
        requestedUrl: requestedUrl,
        loadedFeedUrl: loadedFeedUrl,
      );
}

/// True only when the loaded event is the event this route asked to open.
bool listenerDetailMatchesRoute({
  required int? loadedId,
  required int? requestedId,
}) {
  return loadedId != null &&
      requestedId != null &&
      loadedId > 0 &&
      loadedId == requestedId;
}

class ListenerTrackingFact {
  ListenerTrackingFact({
    required this.action,
    required this.eventId,
    required this.source,
    required this.occurredAt,
    required this.actorId,
  });

  final String action;
  final int eventId;
  final String source;
  final DateTime occurredAt;
  final int actorId;
  int attempts = 0;

  Map<String, dynamic> toJson() => {
        'action': action,
        'event_id': eventId,
        'source': source,
        'occurred_at': formatListenerOccurredAt(occurredAt),
      };
}

String formatListenerOccurredAt(DateTime time) {
  final utc = time.toUtc();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${utc.year}-${two(utc.month)}-${two(utc.day)}'
      'T${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)}Z';
}

class ListenerRowResult {
  const ListenerRowResult({
    required this.index,
    required this.status,
    this.errorCode,
  });

  final int index;
  final String status;
  final String? errorCode;

  bool get acceptedOrDuplicate =>
      status == 'accepted' || status == 'duplicate';

  bool get rateLimited =>
      status == 'rejected' && errorCode == 'ANALYTICS_RATE_LIMITED';

  bool get staleTimestamp =>
      status == 'rejected' && errorCode == 'ANALYTICS_OCCURRED_AT_INVALID';
}

class ListenerTrackingResult {
  const ListenerTrackingResult(
    this.statusCode, {
    this.retryAfter,
    this.rows,
    this.rejectedCount,
  });

  final int statusCode;
  final Duration? retryAfter;

  /// Itemized Laravel `data.results`. Null when the body has no result list.
  final List<ListenerRowResult>? rows;

  /// `data.rejected` when the body included it.
  final int? rejectedCount;

  bool get retryable =>
      statusCode == 0 || statusCode == 429 || statusCode >= 500;
}

/// Seconds or an HTTP-date. Values are capped so one header cannot stall
/// the queue for the rest of the day.
Duration? parseRetryAfterHeader(String? header, DateTime now) {
  if (header == null) return null;
  final text = header.trim();
  if (text.isEmpty) return null;
  final seconds = int.tryParse(text);
  if (seconds != null) {
    return Duration(seconds: seconds.clamp(0, 300));
  }
  final date = DateTime.tryParse(text);
  if (date == null) return null;
  final difference = date.toUtc().difference(now.toUtc());
  if (difference.isNegative) return Duration.zero;
  if (difference > const Duration(minutes: 5)) {
    return const Duration(minutes: 5);
  }
  return difference;
}

Duration listenerRetryDelay(int attempts, {Duration? retryAfter}) {
  if (retryAfter != null) return retryAfter;
  final shift = (attempts - 1).clamp(0, 5);
  return Duration(seconds: 1 << shift);
}

ListenerTrackingResult interpretListenerTrackingHttp({
  required int? statusCode,
  required dynamic body,
  String? retryAfterHeader,
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  List<ListenerRowResult>? rows;
  int? rejectedCount;
  if (body is Map) {
    final data = body['data'];
    if (data is Map) {
      final rejected = data['rejected'];
      if (rejected is int) rejectedCount = rejected;
      final results = data['results'];
      if (results is List) {
        rows = [];
        for (final item in results) {
          if (item is! Map) continue;
          final index = item['index'];
          final status = item['status']?.toString();
          final parsedIndex = index is int ? index : int.tryParse('$index');
          if (parsedIndex == null || status == null || status.isEmpty) {
            continue;
          }
          rows.add(ListenerRowResult(
            index: parsedIndex,
            status: status,
            errorCode: item['error_code']?.toString(),
          ));
        }
      }
    }
  }
  return ListenerTrackingResult(
    statusCode ?? 0,
    retryAfter: parseRetryAfterHeader(retryAfterHeader, clock),
    rows: rows,
    rejectedCount: rejectedCount,
  );
}

abstract class ListenerTrackingTransport {
  Future<ListenerTrackingResult> post(List<ListenerTrackingFact> events);
}

abstract final class ListenerAnalyticsBinding {
  static ListenerAnalyticsTracker Function()? resolve;
}

class ListenerAnalyticsTracker {
  ListenerAnalyticsTracker({
    required this.transport,
    this.readUserId,
    this.isSignedIn,
    DateTime Function()? now,
    this.maxQueue = 100,
    this.maxAttempts = 3,
    this.flushDelay = const Duration(milliseconds: 16),
  }) : _now = now ?? DateTime.now;

  final ListenerTrackingTransport transport;
  final int? Function()? readUserId;
  final bool Function()? isSignedIn;
  final DateTime Function() _now;
  final int maxQueue;
  final int maxAttempts;
  final Duration? flushDelay;

  final List<ListenerTrackingFact> _queue = [];
  final Map<String, DateTime> _recent = {};
  int _generation = 0;
  bool _flushing = false;
  bool _disposed = false;
  Timer? _flushTimer;
  Duration? _retryDelay;

  int get pendingCount => _queue.length;

  void noteImpression({
    required ListenerSurface surface,
    required int? eventId,
    int? organizerUserId,
    int? saveDraft,
    String? status,
    int? isPublic,
  }) {
    final action = switch (surface) {
      ListenerSurface.recommendation => 'recommendation_impression',
      ListenerSurface.search => 'search_impression',
      ListenerSurface.eventList || ListenerSurface.direct => null,
    };
    if (action == null) return;
    _enqueue(
      action: action,
      source: _source(surface),
      eventId: eventId,
      organizerUserId: organizerUserId,
      saveDraft: saveDraft,
      status: status,
      isPublic: isPublic,
    );
  }

  void noteOpen({
    required ListenerSurface surface,
    required int? eventId,
    int? organizerUserId,
    int? saveDraft,
    String? status,
    int? isPublic,
  }) {
    final action = switch (surface) {
      ListenerSurface.recommendation => 'event_open_from_recommendation',
      ListenerSurface.search => 'event_open_from_search',
      ListenerSurface.eventList || ListenerSurface.direct => null,
    };
    if (action == null) return;
    _enqueue(
      action: action,
      source: _source(surface),
      eventId: eventId,
      organizerUserId: organizerUserId,
      saveDraft: saveDraft,
      status: status,
      isPublic: isPublic,
    );
  }

  void noteDetailView({
    required ListenerSurface surface,
    required int? eventId,
    int? organizerUserId,
    int? saveDraft,
    String? status,
    int? isPublic,
  }) {
    _enqueue(
      action: 'event_detail_view',
      source: _source(surface),
      eventId: eventId,
      organizerUserId: organizerUserId,
      saveDraft: saveDraft,
      status: status,
      isPublic: isPublic,
    );
  }

  void clear() {
    _generation++;
    _queue.clear();
    _recent.clear();
    _retryDelay = null;
    _flushTimer?.cancel();
    _flushTimer = null;
  }

  void dispose() {
    _disposed = true;
    clear();
  }

  String _source(ListenerSurface surface) => switch (surface) {
        ListenerSurface.recommendation => 'recommendation',
        ListenerSurface.search => 'search',
        ListenerSurface.eventList => 'event_list',
        ListenerSurface.direct => 'direct',
      };

  void _enqueue({
    required String action,
    required String source,
    required int? eventId,
    int? organizerUserId,
    int? saveDraft,
    String? status,
    int? isPublic,
  }) {
    if (_disposed) return;
    if (isSignedIn != null && !isSignedIn!()) return;
    if (eventId == null || eventId < 1) return;
    if (!listenerEventIsTrackable(
      saveDraft: saveDraft,
      status: status,
      isPublic: isPublic,
    )) {
      return;
    }
    final actorId = readUserId?.call() ?? 0;
    if (organizerUserId != null &&
        actorId != 0 &&
        organizerUserId == actorId) {
      return;
    }
    final window = kListenerTrackingWindows[action];
    if (window == null) return;
    final now = _now();
    final identity = _identity(actorId, eventId, action);
    final previous = _recent[identity];
    if (previous != null && now.difference(previous) < window) return;
    if (_queue.length >= maxQueue) return;
    _recent[identity] = now;
    _queue.add(
      ListenerTrackingFact(
        action: action,
        eventId: eventId,
        source: source,
        occurredAt: now,
        actorId: actorId,
      ),
    );
    _schedule();
  }

  String _identity(int actorId, int eventId, String action) =>
      '$actorId|$eventId|$action';

  void _forget(ListenerTrackingFact fact) {
    _recent.remove(_identity(fact.actorId, fact.eventId, fact.action));
  }

  bool _stale(ListenerTrackingFact fact) =>
      _now().difference(fact.occurredAt) >= kListenerFactMaxAge;

  void _dropStale() {
    _queue.removeWhere((fact) {
      if (!_stale(fact)) return false;
      _forget(fact);
      return true;
    });
  }

  void _trimQueue() {
    while (_queue.length > maxQueue) {
      _forget(_queue.removeLast());
    }
  }

  void _schedule() {
    if (_disposed || _queue.isEmpty || _flushing) return;
    if (flushDelay == null && _retryDelay == null) return;
    var wait = flushDelay ?? Duration.zero;
    final retry = _retryDelay;
    if (retry != null && retry > wait) wait = retry;
    _flushTimer?.cancel();
    _flushTimer = Timer(wait, () {
      _flushTimer = null;
      _retryDelay = null;
      unawaited(_flush());
    });
  }

  void _requeue(List<ListenerTrackingFact> facts, Duration delay) {
    if (facts.isEmpty) return;
    _queue.insertAll(0, facts);
    _trimQueue();
    _retryDelay = delay;
  }

  Future<void> _flush() async {
    if (_flushing || _disposed || _queue.isEmpty) return;
    if (isSignedIn != null && !isSignedIn!()) return;
    _dropStale();
    if (_queue.isEmpty) return;
    _flushing = true;
    final generation = _generation;
    final count = _queue.length < ListenerTrackingPaths.batchMax
        ? _queue.length
        : ListenerTrackingPaths.batchMax;
    final batch = _queue.sublist(0, count);
    _queue.removeRange(0, count);
    ListenerTrackingResult result;
    try {
      result = await transport.post(batch);
    } catch (_) {
      result = const ListenerTrackingResult(0);
    }
    _flushing = false;
    if (_disposed || generation != _generation) return;
    if (result.statusCode == 401) {
      clear();
      return;
    }
    _apply(batch, result);
    if (_queue.isNotEmpty) _schedule();
  }

  void _apply(List<ListenerTrackingFact> batch, ListenerTrackingResult result) {
    if (result.retryable) {
      _retryBatch(batch, result.retryAfter);
      return;
    }
    final rows = result.rows;
    if (result.statusCode == 200 && rows != null) {
      _applyRows(batch, rows, result.retryAfter);
      return;
    }
    if (result.statusCode == 200 &&
        (result.rejectedCount == null || result.rejectedCount == 0)) {
      return;
    }
    if (result.statusCode == 200 && (result.rejectedCount ?? 0) > 0) {
      _retryBatch(batch, result.retryAfter);
      return;
    }
    for (final fact in batch) {
      _forget(fact);
    }
  }

  void _applyRows(
    List<ListenerTrackingFact> batch,
    List<ListenerRowResult> rows,
    Duration? retryAfter,
  ) {
    final retry = <ListenerTrackingFact>[];
    var highestAttempt = 1;
    for (var index = 0; index < batch.length; index++) {
      final fact = batch[index];
      ListenerRowResult? row;
      for (final candidate in rows) {
        if (candidate.index == index) {
          row = candidate;
          break;
        }
      }
      if (row == null || row.rateLimited) {
        fact.attempts++;
        highestAttempt = fact.attempts > highestAttempt
            ? fact.attempts
            : highestAttempt;
        if (fact.attempts < maxAttempts && !_stale(fact)) {
          retry.add(fact);
        } else {
          _forget(fact);
        }
        continue;
      }
      if (row.acceptedOrDuplicate) continue;
      if (row.staleTimestamp) {
        _forget(fact);
        continue;
      }
      // Ineligible, self-tracking, and invalid action/source stay deduped
      // for the window so a visible card does not resend them.
    }
    _requeue(
      retry,
      listenerRetryDelay(highestAttempt, retryAfter: retryAfter),
    );
  }

  void _retryBatch(List<ListenerTrackingFact> batch, Duration? retryAfter) {
    final retry = <ListenerTrackingFact>[];
    var highestAttempt = 1;
    for (final fact in batch) {
      fact.attempts++;
      highestAttempt =
          fact.attempts > highestAttempt ? fact.attempts : highestAttempt;
      if (fact.attempts < maxAttempts && !_stale(fact)) {
        retry.add(fact);
      } else {
        _forget(fact);
      }
    }
    _requeue(
      retry,
      listenerRetryDelay(highestAttempt, retryAfter: retryAfter),
    );
  }
}

ListenerSurface listenerSurfaceFromArgument(dynamic value) {
  return switch (value?.toString()) {
    'recommendation' => ListenerSurface.recommendation,
    'search' => ListenerSurface.search,
    'event_list' => ListenerSurface.eventList,
    _ => ListenerSurface.direct,
  };
}

String listenerSurfaceArgument(ListenerSurface surface) => switch (surface) {
      ListenerSurface.recommendation => 'recommendation',
      ListenerSurface.search => 'search',
      ListenerSurface.eventList => 'event_list',
      ListenerSurface.direct => 'direct',
    };

void recordMatchedListenerDetail({
  required ListenerAnalyticsTracker tracker,
  required int? loadedId,
  required int? requestedId,
  required ListenerSurface surface,
  int? organizerUserId,
  int? saveDraft,
  String? status,
  int? isPublic,
}) {
  if (!listenerDetailMatchesRoute(
    loadedId: loadedId,
    requestedId: requestedId,
  )) {
    return;
  }
  tracker.noteDetailView(
    surface: surface,
    eventId: loadedId,
    organizerUserId: organizerUserId,
    saveDraft: saveDraft,
    status: status,
    isPublic: isPublic,
  );
}

/// Records an impression only while the card is on the current route and
/// inside the visible portion of every ancestor scroll view.
class ListenerImpression extends StatefulWidget {
  const ListenerImpression({
    super.key,
    required this.eventId,
    required this.surface,
    required this.child,
    this.organizerUserId,
    this.saveDraft,
    this.status,
    this.isPublic,
    this.tracker,
  });

  final int? eventId;
  final ListenerSurface surface;
  final int? organizerUserId;
  final int? saveDraft;
  final String? status;
  final int? isPublic;
  final ListenerAnalyticsTracker? tracker;
  final Widget child;

  @override
  State<ListenerImpression> createState() => _ListenerImpressionState();
}

class _ListenerImpressionState extends State<ListenerImpression> {
  final List<ScrollPosition> _positions = [];
  bool _checkScheduled = false;
  int? _visibleEventId;
  ListenerSurface? _visibleSurface;

  @override
  void initState() {
    super.initState();
    _scheduleCheck();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rebindScrollables();
    _scheduleCheck();
  }

  @override
  void didUpdateWidget(ListenerImpression oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.eventId != widget.eventId ||
        oldWidget.surface != widget.surface) {
      _visibleEventId = null;
      _visibleSurface = null;
      _scheduleCheck();
    }
  }

  @override
  void dispose() {
    _unbindScrollables();
    super.dispose();
  }

  void _rebindScrollables() {
    _unbindScrollables();
    context.visitAncestorElements((element) {
      final state = element is StatefulElement ? element.state : null;
      if (state is ScrollableState) {
        final position = state.position;
        if (!_positions.contains(position)) {
          position.addListener(_scheduleCheck);
          _positions.add(position);
        }
      }
      return true;
    });
  }

  void _unbindScrollables() {
    for (final position in _positions) {
      position.removeListener(_scheduleCheck);
    }
    _positions.clear();
  }

  void _scheduleCheck() {
    if (_checkScheduled) return;
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (mounted) _evaluate();
    });
  }

  void _evaluate() {
    if (!mounted) return;
    if (!_cardIsExposed(context)) {
      _visibleEventId = null;
      _visibleSurface = null;
      return;
    }
    if (_visibleEventId == widget.eventId &&
        _visibleSurface == widget.surface) {
      return;
    }
    _visibleEventId = widget.eventId;
    _visibleSurface = widget.surface;
    final tracker = widget.tracker ?? ListenerAnalyticsBinding.resolve?.call();
    if (tracker == null) return;
    tracker.noteImpression(
      surface: widget.surface,
      eventId: widget.eventId,
      organizerUserId: widget.organizerUserId,
      saveDraft: widget.saveDraft,
      status: widget.status,
      isPublic: widget.isPublic,
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

bool _cardIsExposed(BuildContext context) {
  if (!TickerMode.valuesOf(context).enabled) return false;
  final route = ModalRoute.of(context);
  if (route != null && !route.isCurrent) return false;
  final object = context.findRenderObject();
  if (object is! RenderBox || !object.attached || !object.hasSize) {
    return false;
  }
  final card = object.localToGlobal(Offset.zero) & object.size;
  if (card.width <= 0 || card.height <= 0) return false;
  var clip = Offset.zero & MediaQuery.sizeOf(context);
  var foundScrollable = false;
  context.visitAncestorElements((element) {
    final state = element is StatefulElement ? element.state : null;
    if (state is ScrollableState) {
      final viewport = state.context.findRenderObject();
      if (viewport is RenderBox && viewport.attached && viewport.hasSize) {
        final bounds = viewport.localToGlobal(Offset.zero) & viewport.size;
        clip = foundScrollable ? clip.intersect(bounds) : bounds;
        foundScrollable = true;
      }
    }
    return true;
  });
  final shown = card.intersect(clip);
  if (shown.width <= 0 || shown.height <= 0) return false;
  return shown.height >= card.height * 0.5 || shown.height >= 64;
}
