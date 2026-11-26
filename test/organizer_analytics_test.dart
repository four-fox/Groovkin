import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:groovkin/View/authView/autController.dart';
import 'package:groovkin/analytics/organizer_analytics_controller.dart';
import 'package:groovkin/analytics/organizer_analytics_models.dart';
import 'package:groovkin/analytics/organizer_analytics_repository.dart';
import 'package:groovkin/analytics/organizer_analytics_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('basic analytics contract parsing', () {
    test('parses access with basic true and premium false', () {
      final access = AnalyticsAccess.tryParseEnvelope({
        'status': true,
        'message': 'Analytics access retrieved.',
        'data': _accessJson(premium: false),
      });
      expect(access!.tier, 'free');
      expect(access.entitlementState, 'free');
      expect(access.canAccessBasic, isTrue);
      expect(access.canAccessPremium, isFalse);
      expect(access.premiumPurchaseAvailable, isFalse);
      expect(access.capabilities['analytics.basic'], isTrue);
      expect(access.capabilities['analytics.event_detail'], isTrue);
      expect(access.capabilities['analytics.audience_advanced'], isFalse);
      expect(access.subscription, isNull);
      expect(basicAnalyticsAllowed(access), isTrue);
      expect(advancedAnalyticsUnlocked(access), isFalse);
    });

    test('parses server premium true and ignores local unlock fields', () {
      final json = _accessJson(premium: true);
      json['eo_phase1_free_subscription'] = true;
      json['entitlementIsActive'] = false;
      final access = AnalyticsAccess.fromJson(json);
      expect(access.canAccessPremium, isTrue);
      expect(access.tier, 'premium');
      expect(access.entitlementState, 'premium');
      expect(access.subscription!.provider, 'google_play');
      expect(access.subscription!.environment, 'production');
      expect(advancedAnalyticsUnlocked(access), isTrue);
    });

    test('local subscription flag and RevenueCat do not grant access', () {
      expect(
        localSignalGrantsOrganizerAnalytics(
          legacyFreeSubscription: true,
          revenueCatActive: true,
        ),
        isFalse,
      );
      final access = AnalyticsAccess.fromJson({
        'can_access_basic': true,
        'can_access_premium': false,
        'eo_phase1_free_subscription': true,
      });
      expect(basicAnalyticsAllowed(access), isTrue);
      expect(advancedAnalyticsUnlocked(access), isFalse);
    });

    test('parses overview counts, audience, and nullable event fields', () {
      final overview = AnalyticsOverview.tryParseEnvelope({
        'status': true,
        'message': 'Organizer analytics retrieved.',
        'data': {
          'timezone': 'UTC',
          'generated_at': '2026-11-12T12:00:00Z',
          'counts': {
            'total_events': '4',
            'draft_count': 1,
            'non_draft_count': 3,
            'public_non_draft_count': 2,
            'upcoming_count': 1,
            'ongoing_count': 1,
            'completed_count': 1,
            'past_count': 1,
            'cancelled_count': 0,
            'declined_count': 0,
            'open_request_count': 0,
          },
          'audience': {
            'interested_users': 2,
            'going_users': null,
            'interested_event_interactions': 3,
            'going_event_interactions': 1,
            'scope': 'non_draft_owned_events',
            'users_count': 'unique_people',
            'event_interactions_count': 'unique_person_and_event_pairs',
          },
          'recent_events': [
            {
              'id': '9',
              'event_title': null,
              'status': 'accepted',
              'save_draft': 0,
              'is_public': true,
              'start_date_time': null,
              'end_date_time': null,
              'event_timezone': null,
              'location': {'formatted_address': '1 Main St'},
              'lifecycle': 'upcoming',
              'going_users': null,
              'interested_users': 2,
            },
          ],
          'definitions': {
            'audience': 'interested_users and going_users count unique people.',
          },
        },
      });
      expect(overview!.timezone, 'UTC');
      expect(overview.counts.totalEvents, 4);
      expect(overview.counts.upcomingCount, 1);
      expect(overview.counts.ongoingCount, 1);
      expect(overview.counts.completedCount, 1);
      expect(overview.audience.interestedUsers, 2);
      expect(overview.audience.goingUsers, isNull);
      expect(overview.audience.scope, 'non_draft_owned_events');
      final event = overview.recentEvents.single;
      expect(event.id, 9);
      expect(event.eventTitle, isNull);
      expect(event.titleLabel, 'Untitled event');
      expect(event.startDateTime, isNull);
      expect(event.goingUsers, isNull);
      expect(event.location, '1 Main St');
      expect(formatAnalyticsMetric(null), '—');
    });

    test('parses empty metrics and an empty event page', () {
      final overview = AnalyticsOverview.tryParseEnvelope({
        'status': true,
        'data': {
          'counts': {
            'total_events': 0,
            'upcoming_count': 0,
            'ongoing_count': 0,
            'completed_count': 0,
          },
          'audience': {'interested_users': 0, 'going_users': 0},
          'recent_events': [],
        },
      });
      final page = OrganizerAnalyticsEventPage.tryParseEnvelope({
        'status': true,
        'data': {
          'filters': {'lifecycle': 'all', 'from': null, 'to': null, 'q': null},
          'events': [],
          'pagination': {
            'current_page': 1,
            'per_page': 15,
            'total': 0,
            'last_page': 1,
          },
        },
      });
      expect(overview!.hasNoEvents, isTrue);
      expect(overview.counts.totalEvents, 0);
      expect(page!.events, isEmpty);
      expect(page.pagination.perPage, 15);
      expect(page.pagination.total, 0);
    });

    test('event list query exposes only supported filters', () {
      expect(const OrganizerEventQuery().toQueryParameters(), isEmpty);
      expect(
        const OrganizerEventQuery(
          lifecycle: 'all',
          from: '',
          to: '2026-06-01',
          q: '  Jazz ',
          page: 1,
        ).toQueryParameters(),
        {'to': '2026-06-01', 'q': 'Jazz'},
      );
      expect(
        const OrganizerEventQuery(
          lifecycle: 'upcoming',
          from: '2026-06-01',
          to: '2026-06-02',
          page: 2,
          perPage: 15,
        ).toQueryParameters(),
        {
          'lifecycle': 'upcoming',
          'from': '2026-06-01',
          'to': '2026-06-02',
          'page': 2,
          'per_page': 15,
        },
      );
    });

    test('repository calls verified paths and leaves overview undated', () async {
      final transport = _MapTransport((path, query) {
        if (path == OrganizerAnalyticsPaths.events) {
          return AnalyticsHttpResult(
            statusCode: 200,
            data: {
              'status': true,
              'data': {
                'filters': {
                  'lifecycle': query['lifecycle'] ?? 'all',
                  'from': query['from'],
                  'to': query['to'],
                  'q': query['q'],
                },
                'events': [],
                'pagination': {
                  'current_page': query['page'] ?? 1,
                  'per_page': 15,
                  'total': 0,
                  'last_page': 1,
                },
              },
            },
          );
        }
        final isTags = path == OrganizerAnalyticsPaths.musicTags;
        final isAccess = path == OrganizerAnalyticsPaths.access;
        return AnalyticsHttpResult(
          statusCode: 200,
          data: {
            'status': true,
            'data': isTags
                ? <Map<String, dynamic>>[]
                : isAccess
                    ? _accessJson(premium: false)
                    : {
                        'counts': {'total_events': 0},
                        'audience': <String, dynamic>{},
                        'recent_events': <Map<String, dynamic>>[],
                      },
            if (isTags)
              'meta': {
                'metric': 'organizer_event_music_tags',
                'description': MusicTagBreakdown.fallbackDescription,
              },
          },
        );
      });
      final repository = OrganizerAnalyticsRepository(transport: transport);
      final overview = await repository.fetchOverview();
      final events = await repository.fetchEvents(
        const OrganizerEventQuery(from: '2026-06-01', to: '2026-06-01', q: 'Jazz'),
      );
      expect(overview.isSuccess, isTrue);
      expect(events.isSuccess, isTrue);
      expect(transport.paths, [
        OrganizerAnalyticsPaths.overview,
        OrganizerAnalyticsPaths.events,
      ]);
      expect(transport.queries.first, isEmpty);
      expect(transport.queries.last['from'], '2026-06-01');
      expect(transport.queries.last.containsKey('per_page'), isFalse);
      expect(
        transport.paths.any(
          (path) => path.contains('advanced') || path.endsWith('/premium'),
        ),
        isFalse,
      );
    });

    test('classifies forbidden, expired auth, validation, rate limit, and network', () {
      final forbidden = classifyAnalyticsHttp(
        const AnalyticsHttpResult(
          statusCode: 403,
          data: {
            'status': false,
            'data': null,
            'message': 'Only Event Organizers can view these analytics.',
            'error_code': 'ORGANIZER_ANALYTICS_FORBIDDEN',
          },
        ),
      );
      expect(forbidden!.kind, AnalyticsProblemKind.forbidden);
      expect(forbidden.isOrganizerDenied, isTrue);

      final unauthorized = classifyAnalyticsHttp(
        const AnalyticsHttpResult(
          statusCode: 401,
          data: {'message': 'Unauthenticated.'},
        ),
      );
      expect(unauthorized!.kind, AnalyticsProblemKind.unauthorized);
      expect(unauthorized.message, contains('Sign in again'));

      final invalid = classifyAnalyticsHttp(
        const AnalyticsHttpResult(
          statusCode: 422,
          data: {
            'status': false,
            'data': 'The to field must be a date after or equal to from.',
            'message': 'The to field must be a date after or equal to from.',
            'error_code': 'VALIDATION_ERROR',
          },
        ),
      );
      expect(invalid!.kind, AnalyticsProblemKind.validation);
      expect(invalid.errorCode, 'VALIDATION_ERROR');
      expect(invalid.message, contains('after or equal'));

      final limited = classifyAnalyticsHttp(
        const AnalyticsHttpResult(
          statusCode: 429,
          data: {'message': 'Too Many Attempts.'},
        ),
      );
      expect(limited!.kind, AnalyticsProblemKind.rateLimited);

      final offline = classifyAnalyticsHttp(
        const AnalyticsHttpResult(
          statusCode: 0,
          data: {'status': false, 'message': 'Network error'},
        ),
      );
      expect(offline!.kind, AnalyticsProblemKind.network);
      expect(
        AnalyticsOverview.tryParseEnvelope({'status': true, 'data': null}),
        isNull,
      );
    });

    test('parses event analytics and a not-found problem', () {
      final detail = EventAnalyticsDetail.tryParseEnvelope({
        'status': true,
        'message': 'Event analytics retrieved.',
        'data': {
          'timezone': 'UTC',
          'generated_at': '2026-11-12T12:00:00Z',
          'event': {
            'id': 4,
            'event_title': 'Live Completed',
            'lifecycle': 'ongoing',
            'start_date_time': '2026-06-15 10:00:00',
            'going_users': 1,
            'interested_users': 2,
          },
          'engagement': {
            'going_users': 1,
            'interested_users': 2,
            'counting': 'distinct_users_on_this_event',
            'tracked_actions': ['going', 'interested'],
            'not_tracked': ['views', 'ticket_sales', 'revenue'],
          },
        },
      });
      expect(detail!.event.titleLabel, 'Live Completed');
      expect(detail.engagement.notTracked, contains('ticket_sales'));
      final missing = classifyAnalyticsHttp(
        const AnalyticsHttpResult(
          statusCode: 404,
          data: {
            'status': false,
            'data': null,
            'message': 'Event not found.',
            'error_code': 'EVENT_NOT_FOUND',
          },
        ),
      );
      expect(missing!.kind, AnalyticsProblemKind.notFound);
      expect(missing.message, 'Event not found.');
    });
  });

  group('analytics session', () {
    test('basic load keeps premium locked and clears on logout', () async {
      final gateway = _ScriptedGateway.basic();
      final controller = OrganizerAnalyticsController(gateway: gateway);
      await controller.load();
      expect(controller.phase, AnalyticsPhase.ready);
      expect(controller.showsBasic, isTrue);
      expect(controller.showsAdvanced, isFalse);
      expect(controller.overview!.counts.totalEvents, 2);
      expect(gateway.calls, ['access', 'overview', 'events', 'music']);

      Get.testMode = true;
      final auth = Get.put(AuthController());
      auth.clearAuthenticatedProfile();
      expect(controller.phase, AnalyticsPhase.idle);
      expect(controller.access, isNull);
      expect(controller.overview, isNull);
      expect(controller.eventsPage, isNull);

      await controller.load();
      expect(controller.showsBasic, isTrue);
      clearCachedOrganizerAnalytics();
      expect(controller.phase, AnalyticsPhase.idle);
      expect(controller.overview, isNull);
      controller.dispose();
      Get.reset();
    });

    test('an in-flight response cannot repopulate a cleared session', () async {
      final gateway = _GateGateway();
      final controller = OrganizerAnalyticsController(gateway: gateway);
      final pending = controller.load();
      expect(controller.phase, AnalyticsPhase.loading);
      clearCachedOrganizerAnalytics();
      gateway.accessCompleter.complete(
        AnalyticsOutcome.success(
          AnalyticsAccess.fromJson(_accessJson(premium: true)),
        ),
      );
      await pending;
      expect(controller.access, isNull);
      expect(controller.overview, isNull);
      expect(gateway.calls, ['access']);
      controller.dispose();
    });

    test('server premium true does not invent advanced metrics', () async {
      final controller = OrganizerAnalyticsController(
        gateway: _ScriptedGateway.basic(premium: true),
      );
      await controller.load();
      expect(controller.showsAdvanced, isTrue);
      expect(controller.overview!.counts.totalEvents, 2);
      controller.dispose();
    });
  });

  group('analytics widgets', () {
    testWidgets('shows loading, then failure, and retries', (tester) async {
      final gateway = _GateGateway();
      final controller = OrganizerAnalyticsController(gateway: gateway);
      await tester.pumpWidget(_Harness(controller: controller));
      final pending = controller.load();
      await tester.pump();
      expect(find.byKey(const Key('analytics-loading')), findsOneWidget);

      gateway.accessCompleter.complete(
        const AnalyticsOutcome.failure(
          AnalyticsProblem(
            kind: AnalyticsProblemKind.network,
            statusCode: 0,
            message:
                'You appear to be offline. Check your connection and try again.',
          ),
        ),
      );
      await pending;
      await tester.pump();
      expect(find.byKey(const Key('analytics-failure')), findsOneWidget);
      expect(find.textContaining('offline'), findsOneWidget);

      gateway.accessCompleter = Completer<AnalyticsOutcome<AnalyticsAccess>>();
      await tester.tap(find.byKey(const Key('analytics-retry')));
      await tester.pump();
      expect(find.byKey(const Key('analytics-loading')), findsOneWidget);
      expect(gateway.calls.where((call) => call == 'access').length, 2);
      gateway.accessCompleter.complete(
        AnalyticsOutcome.success(
          AnalyticsAccess.fromJson(_accessJson(premium: false)),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Total events'), findsOneWidget);
    });

    testWidgets('shows organizer denial', (tester) async {
      final forbidden = OrganizerAnalyticsController(
        gateway: _ScriptedGateway(
          access: const AnalyticsOutcome.failure(
            AnalyticsProblem(
              kind: AnalyticsProblemKind.forbidden,
              statusCode: 403,
              errorCode: 'ORGANIZER_ANALYTICS_FORBIDDEN',
              message: 'Only Event Organizers can view these analytics.',
            ),
          ),
        ),
      );
      await tester.pumpWidget(_Harness(controller: forbidden));
      await forbidden.load();
      await tester.pump();
      expect(find.byKey(const Key('analytics-forbidden')), findsOneWidget);
      expect(
        find.text('Only Event Organizers can view these analytics.'),
        findsOneWidget,
      );
    });

    testWidgets('shows expired authentication', (tester) async {
      final expired = OrganizerAnalyticsController(
        gateway: _ScriptedGateway(
          access: const AnalyticsOutcome.failure(
            AnalyticsProblem(
              kind: AnalyticsProblemKind.unauthorized,
              statusCode: 401,
              message: 'Your session has expired. Sign in again.',
            ),
          ),
        ),
      );
      await tester.pumpWidget(_Harness(controller: expired));
      await expired.load();
      await tester.pump();
      expect(find.byKey(const Key('analytics-unauthorized')), findsOneWidget);
      expect(find.textContaining('Sign in again'), findsOneWidget);
    });

    testWidgets('renders empty metrics, nullable values, and a locked premium card',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = OrganizerAnalyticsController(gateway: _ScriptedGateway.basic());
      controller.phase = AnalyticsPhase.ready;
      controller.access = AnalyticsAccess.fromJson(_accessJson(premium: false));
      controller.overview = AnalyticsOverview.fromJson(const {
        'counts': {
          'total_events': 0,
          'upcoming_count': null,
          'ongoing_count': 0,
          'completed_count': 0,
        },
        'audience': {'interested_users': 0, 'going_users': null},
        'recent_events': [],
        'definitions': {
          'counts_overlap': 'Upcoming, ongoing, completed, and past can overlap.',
        },
      });
      controller.eventsPage = OrganizerAnalyticsEventPage.fromJson(const {
        'events': [],
        'pagination': {
          'current_page': 1,
          'per_page': 15,
          'total': 0,
          'last_page': 1,
        },
      });
      controller.musicTags = const MusicTagBreakdown(
        description:
            'Count of your events that include this music tag. This is not attendance, impressions, audience preference, or ticket conversion.',
      );

      await tester.pumpWidget(_Harness(controller: controller, onEvent: (_) {}));
      expect(find.text('You do not have any events yet.'), findsOneWidget);
      expect(find.text('Event music tags'), findsOneWidget);
      expect(find.text('No music tags on your events yet.'), findsOneWidget);
      expect(find.text('Advanced Analytics is locked'), findsOneWidget);
      expect(find.text('Purchases are currently unavailable.'), findsOneWidget);
      expect(find.text('Subscribe Now'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('analytics-kpi-upcoming')),
          matching: find.text('—'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('not ticket sales'), findsWidgets);
    });

    testWidgets('shows the premium entry point without advanced numbers',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = OrganizerAnalyticsController(
        gateway: _ScriptedGateway.basic(premium: true),
      );
      var opened = 0;
      await controller.load();
      await tester.pumpWidget(
        _Harness(controller: controller, onOpenAdvanced: () => opened++),
      );
      await tester.pump();
      expect(find.text('Advanced Analytics is enabled'), findsOneWidget);
      expect(find.textContaining('Explore trends'), findsOneWidget);
      expect(find.textContaining('ticket revenue'), findsNothing);
      expect(find.text('Purchases stay off in this version.'), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('analytics-open-advanced')));
      await tester.tap(find.byKey(const Key('analytics-open-advanced')));
      expect(opened, 1);
    });

    testWidgets('event detail shows engagement and excludes ticket sales', (tester) async {
      final controller = EventAnalyticsController(
        eventId: 4,
        gateway: _ScriptedGateway.basic(),
      );
      await controller.load();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OrganizerEventAnalyticsView(controller: controller),
          ),
        ),
      );
      expect(find.text('Live Completed'), findsOneWidget);
      expect(find.byKey(const Key('event-analytics-engagement')), findsOneWidget);
      expect(find.textContaining('ticket_sales'), findsOneWidget);
      expect(find.textContaining('not ticket sales'), findsOneWidget);
      controller.dispose();
    });
  });
}

class _Harness extends StatefulWidget {
  const _Harness({required this.controller, this.onEvent, this.onOpenAdvanced});

  final OrganizerAnalyticsController controller;
  final ValueChanged<int>? onEvent;
  final VoidCallback? onOpenAdvanced;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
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
    return MaterialApp(
      home: Scaffold(
        body: OrganizerAnalyticsView(
          controller: widget.controller,
          onEventSelected: widget.onEvent,
          onOpenAdvanced: widget.onOpenAdvanced,
        ),
      ),
    );
  }
}

class _MapTransport implements OrganizerAnalyticsTransport {
  _MapTransport(this.handler);

  final AnalyticsHttpResult Function(String path, Map<String, dynamic> query) handler;
  final paths = <String>[];
  final queries = <Map<String, dynamic>>[];

  @override
  Future<AnalyticsHttpResult> get(String path, Map<String, dynamic> query) async {
    paths.add(path);
    queries.add(Map<String, dynamic>.from(query));
    return handler(path, query);
  }
}

class _ScriptedGateway implements OrganizerAnalyticsGateway {
  _ScriptedGateway({
    this.access,
    this.overview,
    this.events,
    this.detail,
    this.music,
  });

  factory _ScriptedGateway.basic({bool premium = false}) {
    return _ScriptedGateway(
      access: AnalyticsOutcome.success(
        AnalyticsAccess.fromJson(_accessJson(premium: premium)),
      ),
      overview: AnalyticsOutcome.success(
        AnalyticsOverview.fromJson(const {
          'timezone': 'UTC',
          'counts': {
            'total_events': 2,
            'upcoming_count': 1,
            'ongoing_count': 0,
            'completed_count': 1,
          },
          'audience': {'interested_users': 3, 'going_users': 1},
          'recent_events': [],
        }),
      ),
      events: AnalyticsOutcome.success(
        OrganizerAnalyticsEventPage.fromJson(const {
          'filters': {'lifecycle': 'all'},
          'events': [],
          'pagination': {
            'current_page': 1,
            'per_page': 15,
            'total': 0,
            'last_page': 1,
          },
        }),
      ),
      music: const AnalyticsOutcome.success(MusicTagBreakdown()),
      detail: AnalyticsOutcome.success(
        EventAnalyticsDetail.tryParseEnvelope({
          'status': true,
          'data': {
            'event': {
              'id': 4,
              'event_title': 'Live Completed',
              'lifecycle': 'ongoing',
            },
            'engagement': {
              'going_users': 1,
              'interested_users': 2,
              'not_tracked': ['ticket_sales', 'revenue'],
            },
          },
        })!,
      ),
    );
  }

  final AnalyticsOutcome<AnalyticsAccess>? access;
  final AnalyticsOutcome<AnalyticsOverview>? overview;
  final AnalyticsOutcome<OrganizerAnalyticsEventPage>? events;
  final AnalyticsOutcome<EventAnalyticsDetail>? detail;
  final AnalyticsOutcome<MusicTagBreakdown>? music;
  final calls = <String>[];

  @override
  Future<AnalyticsOutcome<AnalyticsAccess>> fetchAccess() async {
    calls.add('access');
    return access!;
  }

  @override
  Future<AnalyticsOutcome<AnalyticsOverview>> fetchOverview() async {
    calls.add('overview');
    return overview!;
  }

  @override
  Future<AnalyticsOutcome<OrganizerAnalyticsEventPage>> fetchEvents(
    OrganizerEventQuery query,
  ) async {
    calls.add('events');
    return events!;
  }

  @override
  Future<AnalyticsOutcome<EventAnalyticsDetail>> fetchEvent(int eventId) async {
    calls.add('event');
    return detail!;
  }

  @override
  Future<AnalyticsOutcome<MusicTagBreakdown>> fetchMusicTags() async {
    calls.add('music');
    return music!;
  }
}

class _GateGateway implements OrganizerAnalyticsGateway {
  Completer<AnalyticsOutcome<AnalyticsAccess>> accessCompleter = Completer();
  final calls = <String>[];

  @override
  Future<AnalyticsOutcome<AnalyticsAccess>> fetchAccess() {
    calls.add('access');
    return accessCompleter.future;
  }

  @override
  Future<AnalyticsOutcome<AnalyticsOverview>> fetchOverview() async {
    calls.add('overview');
    return AnalyticsOutcome.success(
      AnalyticsOverview.fromJson(const {
        'counts': {
          'total_events': 1,
          'upcoming_count': 1,
          'ongoing_count': 0,
          'completed_count': 0,
        },
        'audience': {'interested_users': 0, 'going_users': 0},
        'recent_events': [],
      }),
    );
  }

  @override
  Future<AnalyticsOutcome<OrganizerAnalyticsEventPage>> fetchEvents(
    OrganizerEventQuery query,
  ) async {
    calls.add('events');
    return AnalyticsOutcome.success(
      OrganizerAnalyticsEventPage.fromJson(const {
        'events': [],
        'pagination': {
          'current_page': 1,
          'last_page': 1,
          'per_page': 15,
          'total': 0,
        },
      }),
    );
  }

  @override
  Future<AnalyticsOutcome<EventAnalyticsDetail>> fetchEvent(int eventId) {
    throw UnimplementedError();
  }

  @override
  Future<AnalyticsOutcome<MusicTagBreakdown>> fetchMusicTags() async {
    calls.add('music');
    return const AnalyticsOutcome.success(MusicTagBreakdown());
  }
}

Map<String, dynamic> _accessJson({required bool premium}) {
  return {
    'tier': premium ? 'premium' : 'free',
    'entitlement_state': premium ? 'premium' : 'free',
    'can_access_basic': true,
    'can_access_premium': premium,
    'premium_purchase_available': false,
    'capabilities': {
      'analytics.basic': true,
      'analytics.event_detail': true,
      'analytics.audience_advanced': premium,
      'analytics.discovery_advanced': premium,
      'analytics.reports': premium,
    },
    'premium_reason': premium
        ? 'Premium Analytics is active from a verified store subscription.'
        : 'Premium Analytics requires a verified Google Play or App Store subscription.',
    'subscription': premium
        ? {
            'provider': 'google_play',
            'environment': 'production',
            'plan': 'monthly',
            'lifecycle': 'active',
            'entitled_until': '2027-01-01 00:00:00',
            'auto_renewing': true,
            'canceled_at': null,
          }
        : null,
    'providers': {
      'google_play': {'configured': false},
      'app_store': {'configured': false},
    },
  };
}
