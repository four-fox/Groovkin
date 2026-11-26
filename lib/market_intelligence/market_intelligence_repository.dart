import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/View/bottomNavigation/homeTabs/eventsFlow/venueDiscoveryModel.dart';
import 'package:groovkin/analytics/organizer_analytics_models.dart';
import 'package:groovkin/market_intelligence/market_intelligence_models.dart';
import 'package:groovkin/utils/json_parsers.dart';

abstract class MarketIntelligenceTransport {
  Future<AnalyticsHttpResult> get(String path, Map<String, dynamic> query);
}

class ApiMarketIntelligenceTransport implements MarketIntelligenceTransport {
  @override
  Future<AnalyticsHttpResult> get(
      String path, Map<String, dynamic> query) async {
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

abstract class MarketIntelligenceGateway {
  Future<AnalyticsOutcome<MarketAudience>> fetchAudience(MarketAreaQuery area);
  Future<AnalyticsOutcome<VenueDiscoveryPage>> fetchVenues(
    MarketAreaQuery area, {
    int page = 1,
  });
  Future<AnalyticsOutcome<VenueMarkerResult>> fetchMarkers(
      MarketAreaQuery area);
  Future<AnalyticsOutcome<MarketVenueDetail>> fetchVenue(int venueId);
}

class MarketIntelligenceRepository implements MarketIntelligenceGateway {
  MarketIntelligenceRepository({MarketIntelligenceTransport? transport})
      : _transport = transport ?? ApiMarketIntelligenceTransport();

  final MarketIntelligenceTransport _transport;

  @override
  Future<AnalyticsOutcome<MarketAudience>> fetchAudience(MarketAreaQuery area) {
    return _object(
      MarketIntelligencePaths.audience,
      area.toQuery(),
      MarketAudience.tryParseEnvelope,
    );
  }

  @override
  Future<AnalyticsOutcome<VenueDiscoveryPage>> fetchVenues(
    MarketAreaQuery area, {
    int page = 1,
  }) {
    return _object(
      MarketIntelligencePaths.venues,
      {...area.toQuery(), 'page': page, 'per_page': 12},
      _parseVenuePage,
    );
  }

  @override
  Future<AnalyticsOutcome<VenueMarkerResult>> fetchMarkers(
      MarketAreaQuery area) {
    return _object(
      MarketIntelligencePaths.markers,
      area.toQuery(),
      _parseMarkers,
    );
  }

  @override
  Future<AnalyticsOutcome<MarketVenueDetail>> fetchVenue(int venueId) {
    return _object(
      MarketIntelligencePaths.venue(venueId),
      const {},
      MarketVenueDetail.tryParseEnvelope,
    );
  }

  Future<AnalyticsOutcome<T>> _object<T>(
    String path,
    Map<String, dynamic> query,
    T? Function(dynamic) parse,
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
          message: 'Market Intelligence response was incomplete.',
        ),
      );
    }
    return AnalyticsOutcome.success(value);
  }
}

VenueDiscoveryPage? _parseVenuePage(dynamic body) {
  final root = parseMap(body);
  if (root == null ||
      root['status'] != true ||
      parseMap(root['data']) == null) {
    return null;
  }
  return VenueDiscoveryPage.fromEnvelope(root);
}

VenueMarkerResult? _parseMarkers(dynamic body) {
  final root = parseMap(body);
  if (root == null ||
      root['status'] != true ||
      parseMap(root['data']) == null) {
    return null;
  }
  return VenueMarkerResult.fromEnvelope(root);
}
