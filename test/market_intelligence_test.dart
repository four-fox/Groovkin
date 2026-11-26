import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:groovkin/View/bottomNavigation/homeTabs/eventsFlow/venueDiscoveryModel.dart';
import 'package:groovkin/analytics/organizer_analytics_models.dart';
import 'package:groovkin/analytics/organizer_analytics_repository.dart';
import 'package:groovkin/location/location_contract.dart';
import 'package:groovkin/location/location_repository.dart';
import 'package:groovkin/market_intelligence/market_intelligence_controller.dart';
import 'package:groovkin/market_intelligence/market_intelligence_models.dart';
import 'package:groovkin/market_intelligence/market_intelligence_repository.dart';
import 'package:groovkin/market_intelligence/market_intelligence_screen.dart';

void main() {
  group('market area contract', () {
    test('preserves a leading-zero US ZIP and sends one scope only', () {
      const area = MarketAreaQuery(
        type: MarketScopeType.postal,
        countryCode: 'US',
        postalCode: '01234',
      );

      expect(area.validate(), isNull);
      expect(area.toQuery(), {'country_code': 'US', 'postal_code': '01234'});
      expect(area.toQuery(), isNot(contains('state_code')));
      expect(area.toQuery(), isNot(contains('latitude')));
    });

    test('validates and canonicalizes Canadian postal codes', () {
      const valid = MarketAreaQuery(
        type: MarketScopeType.postal,
        countryCode: 'CA',
        postalCode: 'm5v 3a8',
      );
      const invalid = MarketAreaQuery(
        type: MarketScopeType.postal,
        countryCode: 'CA',
        postalCode: 'D1A 1A1',
      );

      expect(valid.validate(), isNull);
      expect(valid.toQuery()['postal_code'], 'M5V3A8');
      expect(invalid.validate(), 'Enter a valid Canadian postal code.');
    });

    test('radius sends only real coordinates and a supported radius', () {
      const valid = MarketAreaQuery(
        type: MarketScopeType.radius,
        latitude: 40.7128,
        longitude: -74.006,
        radiusMiles: 25,
      );
      const fake = MarketAreaQuery(
        type: MarketScopeType.radius,
        latitude: 0,
        longitude: 0,
      );

      expect(valid.validate(), isNull);
      expect(valid.toQuery(), {
        'latitude': 40.7128,
        'longitude': -74.006,
        'radius': 25,
      });
      expect(fake.validate(), isNotNull);
    });
  });

  test('parses dimension-level privacy states without deriving percentages',
      () {
    final audience = MarketAudience.tryParseEnvelope({
      'status': true,
      'data': {
        'status': 'measured',
        'minimum_respondents': 20,
        'music': {
          'status': 'measured',
          'preferences': [
            {'item_id': 7, 'name': 'Jazz', 'users': 24},
          ],
        },
        'lifestyle': {
          'status': 'measured_suppressed',
          'preferences': [],
          'note': 'Every publishable value was suppressed.',
        },
      },
    });

    expect(audience, isNotNull);
    expect(audience!.music.preferences.single.users, 24);
    expect(audience.lifestyle.status, 'measured_suppressed');
  });

  test('repository uses only verified market-intelligence paths', () async {
    final transport = _RecordingTransport();
    final repository = MarketIntelligenceRepository(transport: transport);
    const area = MarketAreaQuery(
      type: MarketScopeType.city,
      countryCode: 'US',
      stateCode: 'NY',
      city: 'New York',
    );

    await repository.fetchAudience(area);
    await repository.fetchVenues(area);
    await repository.fetchMarkers(area);
    await repository.fetchVenue(9);

    expect(transport.paths, [
      'organizer/market-intelligence/audience',
      'discover-venues',
      'discover-venues/markers',
      'organizer/market-intelligence/venues/9',
    ]);
    expect(transport.queries.first, {
      'country_code': 'US',
      'state_code': 'NY',
      'city': 'New York',
    });
  });

  group('market controller', () {
    test('free organizer capability opens without premium entitlement',
        () async {
      final controller = _controller(
        access: _access(market: true, premium: false),
      );

      await controller.initialize();

      expect(controller.phase, AnalyticsPhase.ready);
      expect(controller.canAccess, isTrue);
      expect(controller.access!.canAccessPremium, isFalse);
      controller.dispose();
    });

    test('missing capability is organizer-only forbidden', () async {
      final controller = _controller(access: _access(market: false));

      await controller.initialize();

      expect(controller.phase, AnalyticsPhase.failure);
      expect(
          controller.fatalProblem?.errorCode, 'MARKET_INTELLIGENCE_FORBIDDEN');
      controller.dispose();
    });

    test('catalog search never requests device permission', () async {
      final location = _FakeDeviceLocation();
      final controller = _controller(
        access: _access(market: true),
        deviceLocation: location,
      );
      await controller.initialize();
      controller.country =
          const LocationPlace(code: 'US', name: 'United States');
      controller.state = const LocationPlace(code: 'NY', name: 'New York');

      await controller.search();

      expect(location.calls, 0);
      controller.dispose();
    });

    test('permission denial sends no audience or venue request', () async {
      final gateway = _FakeMarketGateway();
      final location = _FakeDeviceLocation(
        result: const MarketDeviceLocation(MarketDeviceLocationKind.denied),
      );
      final controller = _controller(
        access: _access(market: true),
        gateway: gateway,
        deviceLocation: location,
      );
      await controller.initialize();
      controller.setScopeType(MarketScopeType.radius);

      await controller.search();

      expect(location.calls, 1);
      expect(gateway.audienceCalls, 0);
      expect(controller.formError, contains('denied'));
      controller.dispose();
    });

    test('late responses from an old area are ignored', () async {
      final first = Completer<AnalyticsOutcome<MarketAudience>>();
      final gateway = _FakeMarketGateway(
        audienceHandler: (area) {
          if (area.stateCode == 'NY') return first.future;
          return Future.value(
              AnalyticsOutcome.success(_audience('measured_suppressed')));
        },
      );
      final controller = _controller(
        access: _access(market: true),
        gateway: gateway,
      );
      await controller.initialize();
      controller.country =
          const LocationPlace(code: 'US', name: 'United States');
      controller.state = const LocationPlace(code: 'NY', name: 'New York');
      final oldSearch = controller.search();
      await Future<void>.delayed(Duration.zero);
      await controller.selectState(
        const LocationPlace(code: 'NJ', name: 'New Jersey'),
      );

      await controller.search();
      first.complete(AnalyticsOutcome.success(_audience('measured')));
      await oldSearch;

      expect(controller.audience?.lifestyle.status, 'measured_suppressed');
      controller.dispose();
    });
  });

  testWidgets('renders suppressed privacy state and venue planning handoff',
      (tester) async {
    CompactVenue? planned;
    final gateway = _FakeMarketGateway(
      audience: AnalyticsOutcome.success(_audience('measured_suppressed')),
      venues: AnalyticsOutcome.success(
        const VenueDiscoveryPage(
          venues: [
            CompactVenue(
              id: 4,
              venueName: 'Market Hall',
              addressLabel: '12 Business Avenue, New York',
            ),
          ],
          total: 1,
        ),
      ),
      detail: AnalyticsOutcome.success(_venueDetail()),
    );
    final controller = _controller(
      access: _access(market: true),
      gateway: gateway,
    );
    await controller.initialize();
    controller.country = const LocationPlace(code: 'US', name: 'United States');
    controller.state = const LocationPlace(code: 'NY', name: 'New York');
    await controller.search();

    await tester.pumpWidget(
      GetMaterialApp(
        home: MarketIntelligenceScreen(
          controller: controller,
          onPlanVenue: (venue) async => planned = venue,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('market-demand-disclaimer')), findsOneWidget);
    expect(find.byKey(const Key('market-status-measured_suppressed')),
        findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const Key('market-venue-4')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byKey(const Key('market-venue-4')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('market-venue-4')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('market-venue-workflow-guidance')),
        findsOneWidget);
    await tester.tap(find.byKey(const Key('market-plan-at-venue')));
    await tester.pumpAndSettle();
    expect(planned?.id, 4);
  });

  testWidgets('organizer 403 is distinct and has no premium upgrade prompt',
      (tester) async {
    final controller = _controller(access: _access(market: false));
    await controller.initialize();

    await tester.pumpWidget(
      GetMaterialApp(home: MarketIntelligenceScreen(controller: controller)),
    );
    await tester.pump();

    expect(find.byKey(const Key('market-forbidden')), findsOneWidget);
    expect(find.textContaining('Premium'), findsNothing);
  });
}

MarketIntelligenceController _controller({
  required AnalyticsAccess access,
  _FakeMarketGateway? gateway,
  MarketDeviceLocationProvider? deviceLocation,
}) {
  return MarketIntelligenceController(
    gateway: gateway ?? _FakeMarketGateway(),
    analyticsGateway: _FakeAnalyticsGateway(access),
    locationCatalog: _FakeCatalog(),
    deviceLocation: deviceLocation ?? _FakeDeviceLocation(),
  );
}

AnalyticsAccess _access({required bool market, bool premium = false}) =>
    AnalyticsAccess.fromJson({
      'tier': premium ? 'premium' : 'free',
      'can_access_basic': true,
      'can_access_premium': premium,
      'can_access_market_intelligence': market,
      'capabilities': {'analytics.market_intelligence': market},
    });

MarketAudience _audience(String lifestyleStatus) => MarketAudience(
      status: 'measured',
      minimumRespondents: 20,
      music: const MarketPreferenceDimension(
        status: 'measured',
        preferences: [MarketPreference(itemId: 1, name: 'Jazz', users: 24)],
      ),
      lifestyle: MarketPreferenceDimension(
        status: lifestyleStatus,
        note: lifestyleStatus == 'measured_suppressed'
            ? 'All values were privacy-suppressed.'
            : null,
      ),
    );

MarketVenueDetail _venueDetail() => const MarketVenueDetail(
      id: 4,
      venueName: 'Market Hall',
      location: {'address_label': '12 Business Avenue, New York'},
      capacity: {'max_occupancy': '200'},
      operatingHours: {'opening_hours': '09:00', 'closing_hours': '23:00'},
      amenities: [MarketVenueItem(id: 1, name: 'Stage')],
      publicBusinessContact: {'phone_number': 'PUBLIC-BUSINESS-PHONE'},
    );

class _FakeAnalyticsGateway implements OrganizerAnalyticsGateway {
  _FakeAnalyticsGateway(this.access);
  final AnalyticsAccess access;

  @override
  Future<AnalyticsOutcome<AnalyticsAccess>> fetchAccess() async =>
      AnalyticsOutcome.success(access);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMarketGateway implements MarketIntelligenceGateway {
  _FakeMarketGateway({
    this.audience = const AnalyticsOutcome.success(null),
    this.venues = const AnalyticsOutcome.success(VenueDiscoveryPage()),
    this.detail = const AnalyticsOutcome.failure(_notFound),
    this.audienceHandler,
  });

  AnalyticsOutcome<MarketAudience> audience;
  AnalyticsOutcome<VenueDiscoveryPage> venues;
  AnalyticsOutcome<VenueMarkerResult> markers =
      const AnalyticsOutcome.success(VenueMarkerResult());
  AnalyticsOutcome<MarketVenueDetail> detail;
  Future<AnalyticsOutcome<MarketAudience>> Function(MarketAreaQuery)?
      audienceHandler;
  int audienceCalls = 0;

  @override
  Future<AnalyticsOutcome<MarketAudience>> fetchAudience(
    MarketAreaQuery area,
  ) {
    audienceCalls++;
    return audienceHandler?.call(area) ?? Future.value(audience);
  }

  @override
  Future<AnalyticsOutcome<VenueDiscoveryPage>> fetchVenues(
    MarketAreaQuery area, {
    int page = 1,
  }) async =>
      venues;

  @override
  Future<AnalyticsOutcome<VenueMarkerResult>> fetchMarkers(
    MarketAreaQuery area,
  ) async =>
      markers;

  @override
  Future<AnalyticsOutcome<MarketVenueDetail>> fetchVenue(int venueId) async =>
      detail;
}

class _FakeDeviceLocation implements MarketDeviceLocationProvider {
  _FakeDeviceLocation({
    this.result = const MarketDeviceLocation(
      MarketDeviceLocationKind.available,
      latitude: 40.7128,
      longitude: -74.006,
    ),
  });
  final MarketDeviceLocation result;
  int calls = 0;

  @override
  Future<MarketDeviceLocation> current() async {
    calls++;
    return result;
  }
}

class _FakeCatalog implements LocationCatalogSource {
  @override
  Future<dynamic> countries() async => _Response({
        'data': [
          {'country_code': 'US', 'name': 'United States'},
          {'country_code': 'CA', 'name': 'Canada'},
        ],
      });

  @override
  Future<dynamic> states(String countryCode) async => _Response({
        'data': [
          {'state_code': 'NY', 'name': 'New York'},
          {'state_code': 'NJ', 'name': 'New Jersey'},
        ],
      });

  @override
  Future<dynamic> cities({
    required String countryCode,
    required String stateCode,
  }) async =>
      _Response({
        'data': [
          {'name': 'New York'},
        ],
      });

  @override
  Future<dynamic> checkEligibility(Map<String, dynamic> body) async =>
      _Response({'status': true});
}

class _Response {
  _Response(this.data);
  final dynamic data;
  final int statusCode = 200;
}

class _RecordingTransport implements MarketIntelligenceTransport {
  final paths = <String>[];
  final queries = <Map<String, dynamic>>[];

  @override
  Future<AnalyticsHttpResult> get(
    String path,
    Map<String, dynamic> query,
  ) async {
    paths.add(path);
    queries.add(query);
    if (path == MarketIntelligencePaths.audience) {
      return const AnalyticsHttpResult(
        statusCode: 200,
        data: {
          'status': true,
          'data': {
            'status': 'missing_data',
            'minimum_respondents': 20,
            'music': {'status': 'missing_data', 'preferences': []},
            'lifestyle': {'status': 'missing_data', 'preferences': []},
          },
        },
      );
    }
    if (path == MarketIntelligencePaths.venues) {
      return const AnalyticsHttpResult(
        statusCode: 200,
        data: {
          'status': true,
          'data': {'data': [], 'current_page': 1, 'last_page': 1},
        },
      );
    }
    if (path == MarketIntelligencePaths.markers) {
      return const AnalyticsHttpResult(
        statusCode: 200,
        data: {
          'status': true,
          'data': {'venues': []},
        },
      );
    }
    return const AnalyticsHttpResult(
      statusCode: 200,
      data: {
        'status': true,
        'data': {'id': 9, 'venue_name': 'Venue'},
      },
    );
  }
}

const _notFound = AnalyticsProblem(
  kind: AnalyticsProblemKind.notFound,
  statusCode: 404,
  message: 'Venue not found.',
);
