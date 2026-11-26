import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:groovkin/View/bottomNavigation/homeTabs/eventsFlow/venueDiscoveryModel.dart';
import 'package:groovkin/analytics/organizer_analytics_controller.dart';
import 'package:groovkin/analytics/organizer_analytics_models.dart';
import 'package:groovkin/analytics/organizer_analytics_repository.dart';
import 'package:groovkin/location/location_contract.dart';
import 'package:groovkin/location/location_repository.dart';
import 'package:groovkin/market_intelligence/market_intelligence_models.dart';
import 'package:groovkin/market_intelligence/market_intelligence_repository.dart';

enum MarketDeviceLocationKind {
  available,
  denied,
  deniedForever,
  serviceDisabled,
  unavailable,
}

class MarketDeviceLocation {
  const MarketDeviceLocation(this.kind, {this.latitude, this.longitude});
  final MarketDeviceLocationKind kind;
  final double? latitude;
  final double? longitude;
}

abstract class MarketDeviceLocationProvider {
  Future<MarketDeviceLocation> current();
}

class GeolocatorMarketDeviceLocationProvider
    implements MarketDeviceLocationProvider {
  @override
  Future<MarketDeviceLocation> current() async {
    try {
      if (!await geo.Geolocator.isLocationServiceEnabled()) {
        return const MarketDeviceLocation(
          MarketDeviceLocationKind.serviceDisabled,
        );
      }
      var permission = await geo.Geolocator.checkPermission();
      if (permission == geo.LocationPermission.denied) {
        permission = await geo.Geolocator.requestPermission();
      }
      if (permission == geo.LocationPermission.deniedForever) {
        return const MarketDeviceLocation(
          MarketDeviceLocationKind.deniedForever,
        );
      }
      if (permission == geo.LocationPermission.denied) {
        return const MarketDeviceLocation(MarketDeviceLocationKind.denied);
      }
      final position = await geo.Geolocator.getCurrentPosition(
        locationSettings:
            const geo.LocationSettings(accuracy: geo.LocationAccuracy.high),
      ).timeout(const Duration(seconds: 15));
      if (position.latitude == 0 && position.longitude == 0) {
        return const MarketDeviceLocation(MarketDeviceLocationKind.unavailable);
      }
      return MarketDeviceLocation(
        MarketDeviceLocationKind.available,
        latitude: position.latitude,
        longitude: position.longitude,
      );
    } catch (_) {
      return const MarketDeviceLocation(MarketDeviceLocationKind.unavailable);
    }
  }
}

class MarketIntelligenceController extends ChangeNotifier {
  MarketIntelligenceController({
    MarketIntelligenceGateway? gateway,
    OrganizerAnalyticsGateway? analyticsGateway,
    LocationCatalogSource? locationCatalog,
    MarketDeviceLocationProvider? deviceLocation,
  })  : gateway = gateway ?? MarketIntelligenceRepository(),
        analyticsGateway = analyticsGateway ?? OrganizerAnalyticsRepository(),
        locationCatalog = locationCatalog ?? LocationRepository(),
        deviceLocation =
            deviceLocation ?? GeolocatorMarketDeviceLocationProvider() {
    AnalyticsSessionBindings.register(_onSessionCleared);
  }

  final MarketIntelligenceGateway gateway;
  final OrganizerAnalyticsGateway analyticsGateway;
  final LocationCatalogSource locationCatalog;
  final MarketDeviceLocationProvider deviceLocation;

  AnalyticsPhase phase = AnalyticsPhase.idle;
  AnalyticsProblem? fatalProblem;
  AnalyticsProblem? audienceProblem;
  AnalyticsProblem? venuesProblem;
  AnalyticsProblem? detailProblem;
  AnalyticsAccess? access;
  MarketAudience? audience;
  MarketVenueDetail? venueDetail;
  List<CompactVenue> venues = const [];
  List<CompactVenue> markers = const [];
  bool markersTruncated = false;
  bool loadingResults = false;
  bool loadingMore = false;
  bool loadingDetail = false;
  bool loadingCountries = false;
  bool loadingStates = false;
  bool loadingCities = false;
  String? formError;
  String? catalogError;

  MarketScopeType scopeType = MarketScopeType.state;
  List<LocationPlace> countries = const [];
  List<LocationPlace> states = const [];
  List<String> cities = const [];
  LocationPlace? country;
  LocationPlace? state;
  String? city;
  String postalCode = '';
  int radiusMiles = 25;
  int currentPage = 1;
  int lastPage = 1;

  int _requestGeneration = 0;
  int _catalogGeneration = 0;
  int _detailGeneration = 0;
  bool _disposed = false;
  MarketAreaQuery? _activeArea;

  bool get canAccess => marketIntelligenceAllowed(access);
  bool get hasMoreVenues => currentPage < lastPage;

  Future<void> initialize() async {
    final generation = ++_requestGeneration;
    phase = AnalyticsPhase.loading;
    fatalProblem = null;
    _notify();
    final outcome = await analyticsGateway.fetchAccess();
    if (!_current(generation)) return;
    if (!outcome.isSuccess) {
      fatalProblem = outcome.problem;
      phase = AnalyticsPhase.failure;
      _notify();
      return;
    }
    access = outcome.value;
    if (!canAccess) {
      fatalProblem = const AnalyticsProblem(
        kind: AnalyticsProblemKind.forbidden,
        statusCode: 403,
        errorCode: 'MARKET_INTELLIGENCE_FORBIDDEN',
        message: 'Market Intelligence is available only to Event Organizers.',
      );
      phase = AnalyticsPhase.failure;
      _notify();
      return;
    }
    phase = AnalyticsPhase.ready;
    _notify();
    await loadCountries();
  }

  Future<void> loadCountries() async {
    final generation = ++_catalogGeneration;
    loadingCountries = true;
    catalogError = null;
    _notify();
    try {
      final response = await locationCatalog.countries();
      if (generation != _catalogGeneration || _disposed) return;
      final code = _statusCode(response);
      if (code != 200) {
        catalogError = code == 0
            ? 'You appear to be offline. Check your connection and try again.'
            : 'Location choices are temporarily unavailable.';
        countries = const [];
      } else {
        countries = parseLocationPlaces(response, codeKey: 'country_code')
            .where((place) => place.code == 'US' || place.code == 'CA')
            .toList();
        if (countries.isEmpty) {
          catalogError =
              'United States and Canada location choices are unavailable.';
        }
      }
    } catch (_) {
      if (generation == _catalogGeneration) {
        catalogError =
            'You appear to be offline. Check your connection and try again.';
      }
    } finally {
      if (generation == _catalogGeneration && !_disposed) {
        loadingCountries = false;
        _notify();
      }
    }
  }

  void setScopeType(MarketScopeType value) {
    if (scopeType == value) return;
    final previous = scopeType;
    scopeType = value;
    formError = null;
    if (value == MarketScopeType.postal) {
      state = null;
      city = null;
      states = const [];
      cities = const [];
    } else if (value == MarketScopeType.radius) {
      country = null;
      state = null;
      city = null;
      postalCode = '';
      states = const [];
      cities = const [];
    } else {
      postalCode = '';
      state = null;
      city = null;
      states = const [];
      cities = const [];
      if (previous == MarketScopeType.postal) country = null;
    }
    _invalidateResults();
  }

  Future<void> selectCountry(LocationPlace? value) async {
    country = value;
    state = null;
    city = null;
    states = const [];
    cities = const [];
    formError = null;
    _invalidateResults();
    if (value == null || scopeType == MarketScopeType.postal) return;
    final generation = ++_catalogGeneration;
    loadingStates = true;
    _notify();
    try {
      final response = await locationCatalog.states(value.code);
      if (generation != _catalogGeneration || country?.code != value.code)
        return;
      if (_statusCode(response) == 200) {
        states = parseLocationPlaces(response, codeKey: 'state_code');
      } else {
        formError = 'States or provinces could not be loaded.';
      }
    } catch (_) {
      if (generation == _catalogGeneration) {
        formError = 'States or provinces could not be loaded.';
      }
    } finally {
      if (generation == _catalogGeneration && !_disposed) {
        loadingStates = false;
        _notify();
      }
    }
  }

  Future<void> selectState(LocationPlace? value) async {
    state = value;
    city = null;
    cities = const [];
    formError = null;
    _invalidateResults();
    if (value == null || country == null || scopeType != MarketScopeType.city) {
      return;
    }
    final generation = ++_catalogGeneration;
    loadingCities = true;
    _notify();
    try {
      final response = await locationCatalog.cities(
        countryCode: country!.code,
        stateCode: value.code,
      );
      if (generation != _catalogGeneration || state?.code != value.code) return;
      if (_statusCode(response) == 200) {
        cities = parseCityNames(response);
      } else {
        formError = 'Cities could not be loaded.';
      }
    } catch (_) {
      if (generation == _catalogGeneration)
        formError = 'Cities could not be loaded.';
    } finally {
      if (generation == _catalogGeneration && !_disposed) {
        loadingCities = false;
        _notify();
      }
    }
  }

  void selectCity(String? value) {
    city = value;
    formError = null;
    _invalidateResults();
  }

  void setPostalCode(String value) {
    postalCode = value;
    formError = null;
    _invalidateResults();
  }

  void setRadius(int value) {
    if (!marketRadiusMiles.contains(value) || radiusMiles == value) return;
    radiusMiles = value;
    _invalidateResults();
  }

  Future<void> search() async {
    final generation = ++_requestGeneration;
    formError = null;
    audienceProblem = null;
    venuesProblem = null;
    fatalProblem = null;
    audience = null;
    venues = const [];
    markers = const [];
    currentPage = 1;
    lastPage = 1;
    markersTruncated = false;
    loadingResults = true;
    _notify();

    MarketAreaQuery area;
    if (scopeType == MarketScopeType.radius) {
      final location = await deviceLocation.current();
      if (!_current(generation)) return;
      if (location.kind != MarketDeviceLocationKind.available) {
        formError = _locationMessage(location.kind);
        loadingResults = false;
        _notify();
        return;
      }
      area = MarketAreaQuery(
        type: scopeType,
        latitude: location.latitude,
        longitude: location.longitude,
        radiusMiles: radiusMiles,
      );
    } else {
      area = MarketAreaQuery(
        type: scopeType,
        countryCode: country?.code,
        stateCode: state?.code,
        city: city,
        postalCode: postalCode,
      );
    }
    final validation = area.validate();
    if (validation != null) {
      formError = validation;
      loadingResults = false;
      _notify();
      return;
    }
    _activeArea = area;

    final results = await Future.wait<Object?>([
      gateway.fetchAudience(area),
      gateway.fetchVenues(area),
      gateway.fetchMarkers(area),
    ]);
    if (!_current(generation)) return;
    final audienceOutcome = results[0] as AnalyticsOutcome<MarketAudience>;
    final venueOutcome = results[1] as AnalyticsOutcome<VenueDiscoveryPage>;
    final markerOutcome = results[2] as AnalyticsOutcome<VenueMarkerResult>;
    _applyAudience(audienceOutcome);
    _applyVenues(venueOutcome);
    if (markerOutcome.isSuccess) {
      markers = markerOutcome.value!.venues
          .where((venue) => venue.latitude != null && venue.longitude != null)
          .toList();
      markersTruncated = markerOutcome.value!.truncated;
    } else {
      venuesProblem ??= markerOutcome.problem;
    }
    _promoteAuthorizationProblem();
    loadingResults = false;
    _notify();
  }

  Future<void> loadMoreVenues() async {
    if (loadingMore || !hasMoreVenues) return;
    final area = _activeArea;
    if (area == null || area.validate() != null) return;
    final generation = _requestGeneration;
    loadingMore = true;
    _notify();
    final outcome = await gateway.fetchVenues(area, page: currentPage + 1);
    if (!_current(generation)) return;
    if (outcome.isSuccess) {
      final known = venues.map((venue) => venue.id).toSet();
      venues = [
        ...venues,
        ...outcome.value!.venues.where((v) => known.add(v.id))
      ];
      currentPage = outcome.value!.currentPage;
      lastPage = outcome.value!.lastPage;
      venuesProblem = null;
    } else {
      venuesProblem = outcome.problem;
      _promoteAuthorizationProblem();
    }
    loadingMore = false;
    _notify();
  }

  Future<void> loadVenueDetail(int venueId) async {
    final generation = ++_detailGeneration;
    loadingDetail = true;
    venueDetail = null;
    detailProblem = null;
    _notify();
    final outcome = await gateway.fetchVenue(venueId);
    if (generation != _detailGeneration || _disposed) return;
    if (outcome.isSuccess) {
      venueDetail = outcome.value;
    } else {
      detailProblem = outcome.problem;
      if (_isAuthorizationProblem(detailProblem)) fatalProblem = detailProblem;
    }
    loadingDetail = false;
    _notify();
  }

  void _applyAudience(AnalyticsOutcome<MarketAudience> outcome) {
    audience = outcome.value;
    audienceProblem = outcome.problem;
  }

  void _applyVenues(AnalyticsOutcome<VenueDiscoveryPage> outcome) {
    if (outcome.isSuccess) {
      venues = outcome.value!.venues;
      currentPage = outcome.value!.currentPage;
      lastPage = outcome.value!.lastPage;
      venuesProblem = null;
    } else {
      venuesProblem = outcome.problem;
    }
  }

  void _promoteAuthorizationProblem() {
    final problem = _isAuthorizationProblem(audienceProblem)
        ? audienceProblem
        : _isAuthorizationProblem(venuesProblem)
            ? venuesProblem
            : null;
    if (problem != null) fatalProblem = problem;
  }

  bool _isAuthorizationProblem(AnalyticsProblem? problem) =>
      problem?.kind == AnalyticsProblemKind.unauthorized ||
      problem?.kind == AnalyticsProblemKind.forbidden;

  void _invalidateResults() {
    _requestGeneration++;
    _detailGeneration++;
    audience = null;
    venueDetail = null;
    venues = const [];
    markers = const [];
    audienceProblem = null;
    venuesProblem = null;
    detailProblem = null;
    loadingResults = false;
    currentPage = 1;
    lastPage = 1;
    _activeArea = null;
    _notify();
  }

  String _locationMessage(MarketDeviceLocationKind kind) => switch (kind) {
        MarketDeviceLocationKind.denied =>
          'Location permission was denied. Choose another area mode or allow location and try again.',
        MarketDeviceLocationKind.deniedForever =>
          'Location permission is disabled in Settings. Enable it there or choose another area mode.',
        MarketDeviceLocationKind.serviceDisabled =>
          'Location services are disabled. Enable them or choose another area mode.',
        _ => 'Your current location is unavailable. No coordinates were sent.',
      };

  void _onSessionCleared() {
    _requestGeneration++;
    _detailGeneration++;
    access = null;
    audience = null;
    venueDetail = null;
    venues = const [];
    markers = const [];
    _activeArea = null;
    phase = AnalyticsPhase.idle;
    _notify();
  }

  int? _statusCode(dynamic response) {
    try {
      return response.statusCode as int?;
    } catch (_) {
      return null;
    }
  }

  bool _current(int generation) =>
      generation == _requestGeneration && !_disposed;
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
