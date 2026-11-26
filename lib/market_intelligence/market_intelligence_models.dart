import 'package:groovkin/analytics/organizer_analytics_models.dart';
import 'package:groovkin/utils/json_parsers.dart';

enum MarketScopeType { state, city, postal, radius }

const marketRadiusMiles = [10, 25, 50, 100, 300];

class MarketAreaQuery {
  const MarketAreaQuery({
    required this.type,
    this.countryCode,
    this.stateCode,
    this.city,
    this.postalCode,
    this.latitude,
    this.longitude,
    this.radiusMiles = 25,
  });

  final MarketScopeType type;
  final String? countryCode;
  final String? stateCode;
  final String? city;
  final String? postalCode;
  final double? latitude;
  final double? longitude;
  final int radiusMiles;

  String? validate() {
    if (type == MarketScopeType.radius) {
      if (latitude == null ||
          longitude == null ||
          latitude! < -90 ||
          latitude! > 90 ||
          longitude! < -180 ||
          longitude! > 180 ||
          (latitude == 0 && longitude == 0)) {
        return 'Use a valid device location for radius search.';
      }
      if (!marketRadiusMiles.contains(radiusMiles)) {
        return 'Choose a supported radius.';
      }
      return null;
    }
    if (countryCode != 'US' && countryCode != 'CA') {
      return 'Choose United States or Canada.';
    }
    if (type == MarketScopeType.postal) {
      return validateMarketPostal(countryCode!, postalCode ?? '');
    }
    if ((stateCode ?? '').trim().isEmpty) return 'Choose a state or province.';
    if (type == MarketScopeType.city && (city ?? '').trim().isEmpty) {
      return 'Choose a city.';
    }
    return null;
  }

  Map<String, dynamic> toQuery() {
    if (type == MarketScopeType.radius) {
      return {
        'latitude': latitude,
        'longitude': longitude,
        'radius': radiusMiles,
      };
    }
    return {
      'country_code': countryCode,
      if (type != MarketScopeType.postal) 'state_code': stateCode,
      if (type == MarketScopeType.city) 'city': city?.trim(),
      if (type == MarketScopeType.postal)
        'postal_code': normalizeMarketPostal(countryCode!, postalCode ?? ''),
    };
  }
}

String normalizeMarketPostal(String countryCode, String raw) {
  final trimmed = raw.trim();
  if (countryCode == 'CA') {
    return trimmed.replaceAll(RegExp(r'\s+'), '').toUpperCase();
  }
  return trimmed;
}

String? validateMarketPostal(String countryCode, String raw) {
  final value = normalizeMarketPostal(countryCode, raw);
  if (countryCode == 'US') {
    return RegExp(r'^\d{5}$').hasMatch(value)
        ? null
        : 'Enter a valid 5-digit ZIP code.';
  }
  return RegExp(
              r'^[ABCEGHJ-NPRSTVXY]\d[ABCEGHJ-NPRSTV-Z]\d[ABCEGHJ-NPRSTV-Z]\d$')
          .hasMatch(value)
      ? null
      : 'Enter a valid Canadian postal code.';
}

class MarketPreference {
  const MarketPreference(
      {required this.itemId, required this.name, required this.users});

  final int itemId;
  final String name;
  final int users;

  static MarketPreference? fromJson(dynamic raw) {
    final json = parseMap(raw);
    final id = parseInt(json?['item_id']);
    final name = parseString(json?['name']);
    final users = parseInt(json?['users']);
    if (id == null || name == null || users == null) return null;
    return MarketPreference(itemId: id, name: name, users: users);
  }
}

class MarketPreferenceDimension {
  const MarketPreferenceDimension({
    required this.status,
    this.preferences = const [],
    this.note,
  });

  final String status;
  final List<MarketPreference> preferences;
  final String? note;

  factory MarketPreferenceDimension.fromJson(dynamic raw) {
    final json = parseMap(raw) ?? const {};
    final rows =
        json['preferences'] is List ? json['preferences'] as List : const [];
    return MarketPreferenceDimension(
      status: parseString(json['status']) ?? 'unavailable',
      preferences: rows
          .map(MarketPreference.fromJson)
          .whereType<MarketPreference>()
          .toList(),
      note: parseString(json['note']),
    );
  }
}

class MarketAudience {
  const MarketAudience({
    required this.status,
    required this.minimumRespondents,
    required this.music,
    required this.lifestyle,
    this.area = const {},
    this.note,
  });

  final String status;
  final int minimumRespondents;
  final MarketPreferenceDimension music;
  final MarketPreferenceDimension lifestyle;
  final Map<String, dynamic> area;
  final String? note;

  static MarketAudience? tryParseEnvelope(dynamic body) {
    final data = analyticsSuccessData(body);
    if (data == null) return null;
    return MarketAudience(
      status: parseString(data['status']) ?? 'unavailable',
      minimumRespondents: parseInt(data['minimum_respondents']) ?? 20,
      music: MarketPreferenceDimension.fromJson(data['music']),
      lifestyle: MarketPreferenceDimension.fromJson(data['lifestyle']),
      area: parseMap(data['area']) ?? const {},
      note: parseString(data['note']),
    );
  }
}

class MarketVenueItem {
  const MarketVenueItem({required this.id, required this.name});
  final int id;
  final String name;

  static MarketVenueItem? fromJson(dynamic raw) {
    final json = parseMap(raw);
    final id = parseInt(json?['id']);
    final name = parseString(json?['name']);
    if (id == null || name == null) return null;
    return MarketVenueItem(id: id, name: name);
  }
}

class MarketVenueDetail {
  const MarketVenueDetail({
    required this.id,
    required this.venueName,
    this.image,
    this.location = const {},
    this.capacity = const {},
    this.operatingHours = const {},
    this.amenities = const [],
    this.permits = const [],
    this.capabilities = const [],
    this.publicBusinessContact = const {},
  });

  final int id;
  final String venueName;
  final String? image;
  final Map<String, dynamic> location;
  final Map<String, dynamic> capacity;
  final Map<String, dynamic> operatingHours;
  final List<MarketVenueItem> amenities;
  final List<MarketVenueItem> permits;
  final List<MarketVenueItem> capabilities;
  final Map<String, dynamic> publicBusinessContact;

  static MarketVenueDetail? tryParseEnvelope(dynamic body) {
    final data = analyticsSuccessData(body);
    final id = parseInt(data?['id']);
    final name = parseString(data?['venue_name']);
    if (data == null || id == null || name == null) return null;
    List<MarketVenueItem> items(String key) {
      final rows = data[key] is List ? data[key] as List : const [];
      return rows
          .map(MarketVenueItem.fromJson)
          .whereType<MarketVenueItem>()
          .toList();
    }

    return MarketVenueDetail(
      id: id,
      venueName: name,
      image: parseString(data['image']),
      location: parseMap(data['location']) ?? const {},
      capacity: parseMap(data['capacity']) ?? const {},
      operatingHours: parseMap(data['operating_hours']) ?? const {},
      amenities: items('amenities'),
      permits: items('permits'),
      capabilities: items('capabilities'),
      publicBusinessContact:
          parseMap(data['public_business_contact']) ?? const {},
    );
  }
}

abstract final class MarketIntelligencePaths {
  static const audience = 'organizer/market-intelligence/audience';
  static const venues = 'discover-venues';
  static const markers = 'discover-venues/markers';
  static String venue(int id) => 'organizer/market-intelligence/venues/$id';
}
