import 'package:flutter_test/flutter_test.dart';
import 'package:groovkin/analytics/listener_tracking.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a successful recommendation load tracks recommendation actions',
      () async {
    final transport = _FakeTransport();
    final tracker = _tracker(transport);
    _showCard(
      tracker: tracker,
      listenerRole: true,
      requestedUrl: 'recommended-for-you-events',
      loadedFeedUrl: 'recommended-for-you-events',
      eventId: 11,
      tap: true,
    );
    await _drain();

    expect(transport.facts.map((fact) => '${fact.action}:${fact.source}'), [
      'recommendation_impression:recommendation',
      'event_open_from_recommendation:recommendation',
      'event_detail_view:recommendation',
    ]);
    tracker.dispose();
  });

  test('a successful ongoing load does not emit recommendation actions',
      () async {
    final transport = _FakeTransport();
    final tracker = _tracker(transport);
    final urls = [
      'user-interested-on-going-list',
      'near-by-events',
      'top-rated-events',
      'past-events',
      'cancelled-events',
    ];
    for (var index = 0; index < urls.length; index++) {
      _showCard(
        tracker: tracker,
        listenerRole: true,
        requestedUrl: urls[index],
        loadedFeedUrl: urls[index],
        eventId: 20 + index,
        tap: true,
      );
    }
    await _drain();

    expect(
      transport.facts.map((fact) => fact.action),
      isNot(contains('recommendation_impression')),
    );
    expect(
      transport.facts.map((fact) => fact.action),
      isNot(contains('event_open_from_recommendation')),
    );
    expect(
      transport.facts.map((fact) => '${fact.action}:${fact.source}'),
      List.filled(5, 'event_detail_view:event_list'),
    );
    tracker.dispose();
  });

  test(
      'a failed recommendation reload does not track stale ongoing or nearby cards',
      () async {
    final transport = _FakeTransport();
    final tracker = _tracker(transport);
    for (final staleFeed in [
      'user-interested-on-going-list',
      'near-by-events',
    ]) {
      expect(
        displayedFeedMatchesRequest(
          requestedUrl: 'recommended-for-you-events',
          loadedFeedUrl: staleFeed,
        ),
        isFalse,
      );
      _showCard(
        tracker: tracker,
        listenerRole: true,
        requestedUrl: 'recommended-for-you-events',
        loadedFeedUrl: staleFeed,
        eventId: 30,
        tap: true,
      );
    }
    await _drain();
    expect(transport.batches, isEmpty);
    tracker.dispose();
  });

  test(
      'a failed non-recommendation reload does not retarget stale recommended cards',
      () async {
    final transport = _FakeTransport();
    final tracker = _tracker(transport);
    expect(
      displayedFeedMatchesRequest(
        requestedUrl: 'user-interested-on-going-list',
        loadedFeedUrl: 'recommended-for-you-events',
      ),
      isFalse,
    );
    expect(
      listenerSurfaceForDisplayedFeed(
        requestedUrl: 'user-interested-on-going-list',
        loadedFeedUrl: 'recommended-for-you-events',
      ),
      ListenerSurface.eventList,
    );
    _showCard(
      tracker: tracker,
      listenerRole: true,
      requestedUrl: 'near-by-events',
      loadedFeedUrl: 'recommended-for-you-events',
      eventId: 40,
      tap: true,
    );
    await _drain();
    expect(transport.batches, isEmpty);
    tracker.dispose();
  });

  test('a valid tap keeps the detail source of the feed that loaded the card',
      () async {
    final transport = _FakeTransport();
    final tracker = _tracker(transport);
    _showCard(
      tracker: tracker,
      listenerRole: true,
      requestedUrl: 'recommended-for-you-events',
      loadedFeedUrl: 'recommended-for-you-events',
      eventId: 51,
      tap: true,
    );
    _showCard(
      tracker: tracker,
      listenerRole: true,
      requestedUrl: 'top-rated-events',
      loadedFeedUrl: 'top-rated-events',
      eventId: 52,
      tap: true,
    );
    await _drain();

    expect(transport.facts[2].action, 'event_detail_view');
    expect(transport.facts[2].source, 'recommendation');
    expect(transport.facts[2].eventId, 51);
    expect(transport.facts.last.action, 'event_detail_view');
    expect(transport.facts.last.source, 'event_list');
    expect(transport.facts.last.eventId, 52);
    tracker.dispose();
  });

  test('an organizer view-all emits no listener impressions or opens', () async {
    final transport = _FakeTransport();
    final tracker = _tracker(transport);
    expect(
      viewAllRecordsListenerImpression(
        listenerRole: false,
        surface: ListenerSurface.recommendation,
      ),
      isFalse,
    );
    expect(
      viewAllMayOpenDisplayedFeed(
        listenerRole: false,
        requestedUrl: 'recommended-for-you-events',
        loadedFeedUrl: 'recommended-for-you-events',
      ),
      isFalse,
    );
    _showCard(
      tracker: tracker,
      listenerRole: false,
      requestedUrl: 'recommended-for-you-events',
      loadedFeedUrl: 'recommended-for-you-events',
      eventId: 70,
      tap: true,
    );
    _showCard(
      tracker: tracker,
      listenerRole: false,
      requestedUrl: 'near-by-events',
      loadedFeedUrl: 'near-by-events',
      eventId: 71,
      tap: true,
    );
    await _drain();
    expect(transport.batches, isEmpty);
    tracker.dispose();
  });
}

/// Mirrors ViewAllRecommendedScreen: mismatched cards are not built, so they
/// cannot emit an impression or an open. A visible listener card uses one
/// surface for the impression wrapper and the tap.
void _showCard({
  required ListenerAnalyticsTracker tracker,
  required bool listenerRole,
  required String requestedUrl,
  required String? loadedFeedUrl,
  required int eventId,
  bool tap = false,
}) {
  if (!displayedFeedMatchesRequest(
    requestedUrl: requestedUrl,
    loadedFeedUrl: loadedFeedUrl,
  )) {
    return;
  }
  final surface = listenerSurfaceForDisplayedFeed(
    requestedUrl: requestedUrl,
    loadedFeedUrl: loadedFeedUrl,
  );
  if (viewAllRecordsListenerImpression(
    listenerRole: listenerRole,
    surface: surface,
  )) {
    tracker.noteImpression(surface: surface, eventId: eventId);
  }
  if (!tap ||
      !viewAllMayOpenDisplayedFeed(
        listenerRole: listenerRole,
        requestedUrl: requestedUrl,
        loadedFeedUrl: loadedFeedUrl,
      )) {
    return;
  }
  tracker.noteOpen(surface: surface, eventId: eventId);
  tracker.noteDetailView(surface: surface, eventId: eventId);
}

ListenerAnalyticsTracker _tracker(_FakeTransport transport) {
  return ListenerAnalyticsTracker(
    transport: transport,
    readUserId: () => 2,
    isSignedIn: () => true,
    flushDelay: Duration.zero,
  );
}

Future<void> _drain() async {
  await Future<void>.delayed(const Duration(milliseconds: 20));
}

class _FakeTransport implements ListenerTrackingTransport {
  final batches = <List<ListenerTrackingFact>>[];

  List<ListenerTrackingFact> get facts =>
      [for (final batch in batches) ...batch];

  @override
  Future<ListenerTrackingResult> post(List<ListenerTrackingFact> events) async {
    batches.add(List<ListenerTrackingFact>.from(events));
    return const ListenerTrackingResult(200);
  }
}
