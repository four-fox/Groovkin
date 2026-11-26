import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:groovkin/analytics/listener_tracking.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('each listener action keeps its backend source and omits private fields',
      () async {
    final transport = _FakeTransport();
    final tracker = _tracker(transport);
    tracker.noteImpression(
      surface: ListenerSurface.recommendation,
      eventId: 11,
    );
    tracker.noteImpression(surface: ListenerSurface.search, eventId: 12);
    tracker.noteOpen(surface: ListenerSurface.recommendation, eventId: 11);
    tracker.noteOpen(surface: ListenerSurface.search, eventId: 12);
    tracker.noteDetailView(surface: ListenerSurface.recommendation, eventId: 11);
    tracker.noteDetailView(surface: ListenerSurface.search, eventId: 12);
    tracker.noteDetailView(surface: ListenerSurface.eventList, eventId: 13);
    tracker.noteDetailView(surface: ListenerSurface.direct, eventId: 14);
    tracker.noteOpen(surface: ListenerSurface.eventList, eventId: 13);
    tracker.noteImpression(surface: ListenerSurface.direct, eventId: 14);
    await _drain();

    final sent = transport.batches.single;
    expect(sent.map((fact) => '${fact.action}:${fact.source}'), [
      'recommendation_impression:recommendation',
      'search_impression:search',
      'event_open_from_recommendation:recommendation',
      'event_open_from_search:search',
      'event_detail_view:recommendation',
      'event_detail_view:search',
      'event_detail_view:event_list',
      'event_detail_view:direct',
    ]);
    for (final fact in sent) {
      expect(fact.toJson().containsKey('organizer_id'), isFalse);
      expect(fact.toJson().containsKey('metadata'), isFalse);
      expect(fact.toJson()['occurred_at'], matches(RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$')));
    }
    tracker.dispose();
  });

  test('a batch never exceeds 20 events', () async {
    final transport = _FakeTransport();
    final tracker = _tracker(transport);
    for (var id = 1; id <= 21; id++) {
      tracker.noteDetailView(surface: ListenerSurface.direct, eventId: id);
    }
    await _drain();
    expect(transport.batches.map((batch) => batch.length), [20, 1]);
    tracker.dispose();
  });

  testWidgets('a widget rebuild does not record the impression again',
      (tester) async {
    final transport = _FakeTransport();
    final tracker = _tracker(transport, flushDelay: null);
    var rebuilds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            rebuilds++;
            return Column(
              children: [
                ListenerImpression(
                  eventId: 8,
                  surface: ListenerSurface.recommendation,
                  tracker: tracker,
                  child: const Text('Recommended'),
                ),
                TextButton(
                  onPressed: () => setState(() {}),
                  child: const Text('Rebuild'),
                ),
              ],
            );
          },
        ),
      ),
    );
    expect(tracker.pendingCount, 1);
    expect(transport.batches, isEmpty);
    await tester.tap(find.text('Rebuild'));
    await tester.pump();
    expect(rebuilds, greaterThan(1));
    expect(tracker.pendingCount, 1);
    expect(transport.batches, isEmpty);
    tracker.dispose();
  });

  test('navigation recording returns before the request finishes', () async {
    final release = Completer<void>();
    final transport = _FakeTransport(release);
    final tracker = _tracker(transport);
    final started = DateTime.now();
    tracker.noteDetailView(surface: ListenerSurface.direct, eventId: 4);
    expect(DateTime.now().difference(started).inMilliseconds, lessThan(50));
    expect(transport.batches, isEmpty);
    expect(tracker.pendingCount, 1);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(transport.started, 1);
    expect(tracker.pendingCount, 0);
    release.complete();
    await _drain();
    expect(transport.batches, hasLength(1));
    tracker.dispose();
  });

  testWidgets('a failed request backs off and then stops', (tester) async {
    final transport = _FakeTransport()..statusCode = 0;
    final tracker = _tracker(transport);
    tracker.noteDetailView(surface: ListenerSurface.direct, eventId: 5);
    await tester.pump(const Duration(milliseconds: 20));
    expect(transport.batches, hasLength(1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(transport.batches, hasLength(1));
    await tester.pump(const Duration(seconds: 1));
    expect(transport.batches, hasLength(2));
    await tester.pump(const Duration(seconds: 2));
    expect(transport.batches, hasLength(3));
    await tester.pump(const Duration(seconds: 30));
    expect(transport.batches, hasLength(3));
    expect(tracker.pendingCount, 0);
    tracker.dispose();
  });

  testWidgets('http 429 waits for Retry-After and does not retry immediately',
      (tester) async {
    final transport = _FakeTransport()
      ..statusCode = 429
      ..retryAfter = const Duration(seconds: 3);
    final tracker = _tracker(transport);
    tracker.noteDetailView(surface: ListenerSurface.direct, eventId: 15);
    await tester.pump(const Duration(milliseconds: 20));
    expect(transport.batches, hasLength(1));
    await tester.pump(const Duration(seconds: 1));
    expect(transport.batches, hasLength(1));
    await tester.pump(const Duration(seconds: 2));
    expect(transport.batches, hasLength(2));
    tracker.dispose();
  });

  testWidgets(
      'accepted rows stay sent and only rate-limited rows are retried',
      (tester) async {
    final transport = _FakeTransport()
      ..rows = const [
        ListenerRowResult(index: 0, status: 'accepted'),
        ListenerRowResult(
          index: 1,
          status: 'rejected',
          errorCode: 'ANALYTICS_RATE_LIMITED',
        ),
      ];
    final tracker = _tracker(transport);
    tracker.noteDetailView(surface: ListenerSurface.direct, eventId: 21);
    tracker.noteDetailView(surface: ListenerSurface.direct, eventId: 22);
    await tester.pump(const Duration(milliseconds: 20));
    expect(transport.batches.single.map((fact) => fact.eventId), [21, 22]);
    await tester.pump(const Duration(milliseconds: 200));
    expect(transport.batches, hasLength(1));
    await tester.pump(const Duration(seconds: 1));
    expect(transport.batches, hasLength(2));
    expect(transport.batches.last.single.eventId, 22);
    tracker.dispose();
  });

  test('a permanently rejected row is not resent inside the window', () async {
    final transport = _FakeTransport()
      ..rows = const [
        ListenerRowResult(
          index: 0,
          status: 'rejected',
          errorCode: 'ANALYTICS_EVENT_INELIGIBLE',
        ),
      ];
    final tracker = _tracker(transport, flushDelay: Duration.zero);
    tracker.noteDetailView(surface: ListenerSurface.direct, eventId: 30);
    await _drain();
    expect(transport.batches, hasLength(1));
    tracker.noteDetailView(surface: ListenerSurface.direct, eventId: 30);
    await _drain();
    expect(transport.batches, hasLength(1));
    tracker.dispose();
  });

  test('an expired timestamp rejection does not block the next view', () async {
    final transport = _FakeTransport()
      ..rows = const [
        ListenerRowResult(
          index: 0,
          status: 'rejected',
          errorCode: 'ANALYTICS_OCCURRED_AT_INVALID',
        ),
      ];
    final tracker = _tracker(transport, flushDelay: Duration.zero);
    tracker.noteDetailView(surface: ListenerSurface.direct, eventId: 40);
    await _drain();
    transport.rows = null;
    tracker.noteDetailView(surface: ListenerSurface.direct, eventId: 40);
    await _drain();
    expect(transport.batches, hasLength(2));
    tracker.dispose();
  });

  test('a validation failure does not keep blocking a later valid view',
      () async {
    final transport = _FakeTransport()..statusCode = 422;
    final tracker = _tracker(transport, flushDelay: Duration.zero);
    tracker.noteDetailView(surface: ListenerSurface.direct, eventId: 31);
    await _drain();
    expect(transport.batches, hasLength(1));
    transport.statusCode = 200;
    tracker.noteDetailView(surface: ListenerSurface.direct, eventId: 31);
    await _drain();
    expect(transport.batches, hasLength(2));
    tracker.dispose();
  });

  testWidgets('facts older than 24 hours are dropped instead of sent',
      (tester) async {
    var clock = DateTime.utc(2026, 1, 1, 12);
    final transport = _FakeTransport();
    final tracker = _tracker(
      transport,
      now: () => clock,
      flushDelay: const Duration(hours: 25),
    );
    tracker.noteDetailView(surface: ListenerSurface.direct, eventId: 32);
    expect(tracker.pendingCount, 1);
    clock = clock.add(const Duration(hours: 25));
    await tester.pump(const Duration(hours: 25));
    expect(transport.started, 0);
    expect(tracker.pendingCount, 0);
    tracker.dispose();
  });

  test('only recommendation feeds use recommendation actions', () {
    expect(
      listenerSurfaceForFeed('recommended-for-you-events'),
      ListenerSurface.recommendation,
    );
    expect(
      listenerSurfaceForFeed('v2/events/recommended'),
      ListenerSurface.recommendation,
    );
    for (final url in [
      'user-interested-on-going-list',
      'near-by-events',
      'top-rated-events',
      'past-events',
      'cancelled-events',
      'past-events-by-organizer',
      'on-going-events',
      'upcoming-events',
      'my-events',
    ]) {
      expect(listenerSurfaceForFeed(url), ListenerSurface.eventList);
      expect(feedRecordsRecommendation(url), isFalse);
    }
  });

  test('detail tracking requires the loaded id to match the route', () async {
    final transport = _FakeTransport();
    final tracker = _tracker(transport, flushDelay: Duration.zero);
    recordMatchedListenerDetail(
      tracker: tracker,
      loadedId: 8,
      requestedId: 4,
      surface: ListenerSurface.recommendation,
    );
    recordMatchedListenerDetail(
      tracker: tracker,
      loadedId: null,
      requestedId: 4,
      surface: ListenerSurface.direct,
    );
    await _drain();
    expect(transport.batches, isEmpty);
    recordMatchedListenerDetail(
      tracker: tracker,
      loadedId: 4,
      requestedId: 4,
      surface: ListenerSurface.direct,
      isPublic: 0,
    );
    recordMatchedListenerDetail(
      tracker: tracker,
      loadedId: 4,
      requestedId: 4,
      surface: ListenerSurface.direct,
      saveDraft: 1,
    );
    await _drain();
    expect(transport.batches, isEmpty);
    recordMatchedListenerDetail(
      tracker: tracker,
      loadedId: 4,
      requestedId: 4,
      surface: ListenerSurface.direct,
    );
    await _drain();
    expect(transport.batches.single.single.action, 'event_detail_view');
    expect(transport.batches.single.single.source, 'direct');
    tracker.dispose();
  });

  test('private events are not tracked', () async {
    final transport = _FakeTransport();
    final tracker = _tracker(transport, flushDelay: Duration.zero);
    tracker.noteImpression(
      surface: ListenerSurface.search,
      eventId: 3,
      isPublic: 0,
    );
    await _drain();
    expect(transport.batches, isEmpty);
    tracker.dispose();
  });

  testWidgets('a card below the fold is not an impression until it is visible',
      (tester) async {
    final transport = _FakeTransport();
    final tracker = _tracker(transport, flushDelay: null);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              const SizedBox(height: 1400, child: Text('Above')),
              ListenerImpression(
                eventId: 44,
                surface: ListenerSurface.recommendation,
                tracker: tracker,
                child: const Text('Below the fold'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tracker.pendingCount, 0);
    await tester.scrollUntilVisible(find.text('Below the fold'), 500);
    await tester.pump();
    expect(tracker.pendingCount, 1);
    tracker.dispose();
  });

  testWidgets('a covered route does not record an impression', (tester) async {
    final transport = _FakeTransport();
    final tracker = _tracker(transport, flushDelay: null);
    await tester.pumpWidget(
      MaterialApp(
        home: Navigator(
          pages: [
            MaterialPage(
              child: Scaffold(
                body: ListenerImpression(
                  eventId: 45,
                  surface: ListenerSurface.search,
                  tracker: tracker,
                  child: const Text('Buried card'),
                ),
              ),
            ),
            const MaterialPage(
              child: Scaffold(body: Text('Covering route')),
            ),
          ],
          onDidRemovePage: (_) {},
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Covering route'), findsOneWidget);
    expect(tracker.pendingCount, 0);
    tracker.dispose();
  });

  test('tracking logs do not print authorization headers', () {
    final api = File('lib/Components/Network/API.dart').readAsStringSync();
    final interceptor = File(
      'lib/Components/Network/interceptors_service.dart',
    ).readAsStringSync();
    expect(api, contains('RedactingDioLogger'));
    expect(api, isNot(contains('PrettyDioLogger')));
    expect(api, isNot(contains('requestHeader: true')));
    expect(interceptor, isNot(contains('log(')));
    expect(interceptor, isNot(contains('print(')));
    expect(interceptor, isNot(contains('Authorization')));
  });

  test('an expired session drops queued tracking and ignores the old response',
      () async {
    final release = Completer<void>();
    final transport = _FakeTransport(release)..statusCode = 401;
    final tracker = _tracker(transport);
    tracker.noteDetailView(surface: ListenerSurface.direct, eventId: 6);
    tracker.noteDetailView(surface: ListenerSurface.direct, eventId: 7);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(transport.started, 1);
    tracker.clear();
    release.complete();
    await _drain();
    expect(tracker.pendingCount, 0);
    expect(transport.batches, hasLength(1));
    tracker.noteDetailView(surface: ListenerSurface.direct, eventId: 8);
    await _drain();
    expect(transport.batches.last.single.eventId, 8);
    expect(transport.batches.first.map((fact) => fact.eventId), [6, 7]);
    tracker.dispose();
  });

  test('own events, drafts, and signed-out listeners are not tracked', () async {
    final transport = _FakeTransport();
    final tracker = _tracker(transport, userId: 9, signedIn: true);
    tracker.noteDetailView(
      surface: ListenerSurface.direct,
      eventId: 3,
      organizerUserId: 9,
    );
    tracker.noteImpression(
      surface: ListenerSurface.search,
      eventId: 4,
      saveDraft: 1,
    );
    tracker.noteDetailView(
      surface: ListenerSurface.eventList,
      eventId: 5,
      status: 'pending',
    );
    await _drain();
    expect(transport.batches, isEmpty);

    final signedOut = _tracker(transport, signedIn: false);
    signedOut.noteDetailView(surface: ListenerSurface.direct, eventId: 6);
    await _drain();
    expect(transport.batches, isEmpty);
    tracker.dispose();
    signedOut.dispose();
  });

  test('the live transport file does not log payloads or call production directly', () {
    final source = File('lib/analytics/listener_tracking_api.dart').readAsStringSync();
    expect(source, contains("ListenerTrackingPaths.events"));
    expect(source, contains('suppressErrorToast: true'));
    expect(source, contains('AnalyticsSessionBindings.register'));
    expect(source, isNot(contains('print(')));
    expect(source, isNot(contains('groovkin.gologonow.app')));
    expect(ListenerTrackingPaths.events, 'analytics/events');
    expect(ListenerTrackingPaths.batchMax, 20);
  });
}

ListenerAnalyticsTracker _tracker(
  _FakeTransport transport, {
  int? userId = 2,
  bool signedIn = true,
  Duration? flushDelay = const Duration(milliseconds: 16),
  DateTime Function()? now,
}) {
  return ListenerAnalyticsTracker(
    transport: transport,
    readUserId: () => userId,
    isSignedIn: () => signedIn,
    now: now,
    maxAttempts: 3,
    flushDelay: flushDelay,
  );
}

Future<void> _drain() async {
  for (var turn = 0; turn < 8; turn++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

class _FakeTransport implements ListenerTrackingTransport {
  _FakeTransport([this.release]);

  final Completer<void>? release;
  final batches = <List<ListenerTrackingFact>>[];
  int started = 0;
  int statusCode = 200;
  Duration? retryAfter;
  List<ListenerRowResult>? rows;
  int? rejectedCount;

  List<ListenerTrackingFact> get facts =>
      [for (final batch in batches) ...batch];

  @override
  Future<ListenerTrackingResult> post(List<ListenerTrackingFact> events) async {
    started++;
    final release = this.release;
    if (release != null) await release.future;
    batches.add(List<ListenerTrackingFact>.from(events));
    return ListenerTrackingResult(
      statusCode,
      retryAfter: retryAfter,
      rows: rows,
      rejectedCount: rejectedCount,
    );
  }
}
