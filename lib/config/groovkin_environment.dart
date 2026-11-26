import 'package:flutter/foundation.dart';

/// Selects where this process may send Groovkin traffic.
///
/// Release builds with no define keep the existing production URLs.
/// Debug and profile builds with no define fail closed.
/// `GROOVKIN_ENV=staging` or `mock` never falls back to production.
/// Staging does not make Firebase, RevenueCat, or Spotify safe: those stay off.
enum GroovkinRuntime { production, staging, mock }

class GroovkinEnvironmentException implements Exception {
  GroovkinEnvironmentException(this.message);

  final String message;

  @override
  String toString() => 'GroovkinEnvironmentException: $message';
}

class GroovkinStartup {
  const GroovkinStartup._({required this.environment, this.blockMessage});

  final GroovkinEnvironment environment;

  /// Set when the process must show the configuration screen and skip SDKs.
  final String? blockMessage;

  bool get blocked => blockMessage != null;
}

class GroovkinEnvironment {
  GroovkinEnvironment._({
    required this.runtime,
    required this.releaseBuild,
    required this.apiBaseUrl,
    required this.socketOrigin,
    required this.imageBaseUrl,
    required this.networkEnabled,
    required this.allowsFirebase,
    required this.allowsRevenueCat,
    required this.allowsSpotify,
    required this.allowsSockets,
    required this.allowsProductionMail,
  });

  static const productionHost = 'groovkin.gologonow.app';
  static const productionApiBase = 'https://groovkin.gologonow.app/api/';
  static const productionSocketOrigin = 'https://groovkin.gologonow.app';
  static const productionImageBase = 'https://groovkin.gologonow.app/';

  static const defineName = 'GROOVKIN_ENV';
  static const stagingApiDefine = 'GROOVKIN_STAGING_API_BASE';
  static const stagingSocketDefine = 'GROOVKIN_STAGING_SOCKET_ORIGIN';

  final GroovkinRuntime runtime;

  /// True when this process was resolved as a release build.
  final bool releaseBuild;
  final String apiBaseUrl;
  final String socketOrigin;
  final String imageBaseUrl;
  final bool networkEnabled;
  final bool allowsFirebase;
  final bool allowsRevenueCat;
  final bool allowsSpotify;
  final bool allowsSockets;
  final bool allowsProductionMail;

  /// Release binaries keep the historical production URLs if something reads
  /// configuration before [install]. Debug and profile binaries start closed.
  static GroovkinEnvironment _current =
      kReleaseMode ? _production(true) : failClosed();

  static GroovkinEnvironment get current => _current;

  /// Call before Dio, sockets, Firebase, or RevenueCat are initialized.
  static void install(GroovkinEnvironment environment) {
    _current = environment;
  }

  static void resetForTests() {
    _current = kReleaseMode ? _production(true) : failClosed();
  }

  /// Non-production runtime used before a valid environment is installed
  /// and after a debug or profile configuration failure.
  static GroovkinEnvironment failClosed() => _mock(false);

  static GroovkinStartup installResolved({
    required bool releaseMode,
    String environmentName = '',
    String stagingApiBase = '',
    String stagingSocketOrigin = '',
  }) {
    try {
      final environment = resolve(
        releaseMode: releaseMode,
        environmentName: environmentName,
        stagingApiBase: stagingApiBase,
        stagingSocketOrigin: stagingSocketOrigin,
      );
      install(environment);
      return GroovkinStartup._(environment: environment);
    } on GroovkinEnvironmentException catch (error) {
      final safe = failClosed();
      install(safe);
      return GroovkinStartup._(
        environment: safe,
        blockMessage: error.message,
      );
    }
  }

  static GroovkinEnvironment resolve({
    required bool releaseMode,
    String environmentName = '',
    String stagingApiBase = '',
    String stagingSocketOrigin = '',
  }) {
    final name = environmentName.trim().toLowerCase();
    if (name.isEmpty) {
      if (!releaseMode) {
        throw GroovkinEnvironmentException(
          'Debug and profile builds require '
          '--dart-define=GROOVKIN_ENV=mock or staging. '
          'Production is not selected automatically.',
        );
      }
      return _production(true);
    }
    if (name == 'production') {
      return _production(releaseMode);
    }
    return switch (name) {
      'staging' => _staging(releaseMode, stagingApiBase, stagingSocketOrigin),
      'mock' => _mock(releaseMode),
      _ => throw GroovkinEnvironmentException(
          'GROOVKIN_ENV must be production, staging, or mock.',
        ),
    };
  }

  /// Groovkin API calls. Staging allows only the configured API origin.
  /// The socket origin is not an API destination.
  bool allowsRequest(String target) {
    if (!networkEnabled) return false;
    final uri = Uri.tryParse(target.trim());
    if (uri == null || uri.host.isEmpty) return false;
    if (runtime == GroovkinRuntime.production) return true;
    if (runtime == GroovkinRuntime.mock) return false;
    final httpUri = _httpUri(target);
    if (httpUri == null || isProductionHost(httpUri.host)) return false;
    return _sameOrigin(httpUri, Uri.parse(apiBaseUrl));
  }

  /// Socket.IO only. A different socket origin does not allow Dio to use it.
  bool allowsSocket(String target) {
    if (!allowsSockets) return false;
    final uri = Uri.tryParse(target.trim());
    if (uri == null || uri.host.isEmpty) return false;
    if (runtime == GroovkinRuntime.production) return true;
    final httpUri = _httpUri(target);
    if (httpUri == null || isProductionHost(httpUri.host)) return false;
    return _sameOrigin(httpUri, Uri.parse(socketOrigin));
  }

  /// Staging and mock never follow a redirect, including one back to an
  /// allowed host. Production keeps the client's existing redirect behavior.
  bool allowsCompletedExchange({
    required int? statusCode,
    Iterable<String> redirectLocations = const [],
  }) {
    if (runtime == GroovkinRuntime.production) return true;
    if (statusCode != null && statusCode >= 300 && statusCode < 400) {
      return false;
    }
    for (final location in redirectLocations) {
      if (!allowsRequest(location)) return false;
    }
    return true;
  }

  static bool isProductionHost(String host) {
    final normalized = _normalizeHost(host);
    if (normalized.isEmpty) return false;
    return normalized == productionHost ||
        normalized.endsWith('.$productionHost');
  }

  static GroovkinEnvironment _production(bool releaseBuild) {
    return GroovkinEnvironment._(
      runtime: GroovkinRuntime.production,
      releaseBuild: releaseBuild,
      apiBaseUrl: productionApiBase,
      socketOrigin: productionSocketOrigin,
      imageBaseUrl: productionImageBase,
      networkEnabled: true,
      allowsFirebase: true,
      allowsRevenueCat: true,
      allowsSpotify: true,
      allowsSockets: true,
      allowsProductionMail: true,
    );
  }

  static GroovkinEnvironment _mock(bool releaseBuild) {
    return GroovkinEnvironment._(
      runtime: GroovkinRuntime.mock,
      releaseBuild: releaseBuild,
      apiBaseUrl: 'http://127.0.0.1:9/api/',
      socketOrigin: 'http://127.0.0.1:9',
      imageBaseUrl: 'http://127.0.0.1:9/',
      networkEnabled: false,
      allowsFirebase: false,
      allowsRevenueCat: false,
      allowsSpotify: false,
      allowsSockets: false,
      allowsProductionMail: false,
    );
  }

  static GroovkinEnvironment _staging(
    bool releaseBuild,
    String apiBase,
    String socketOrigin,
  ) {
    final api = _apiBase(apiBase);
    final socket = socketOrigin.trim().isEmpty
        ? _origin(Uri.parse(api))
        : _socketOrigin(socketOrigin);
    return GroovkinEnvironment._(
      runtime: GroovkinRuntime.staging,
      releaseBuild: releaseBuild,
      apiBaseUrl: api,
      socketOrigin: socket,
      imageBaseUrl: '${_origin(Uri.parse(api))}/',
      networkEnabled: true,
      allowsFirebase: false,
      allowsRevenueCat: false,
      allowsSpotify: false,
      allowsSockets: true,
      allowsProductionMail: false,
    );
  }

  static String _apiBase(String raw) {
    final text = raw.trim();
    if (text.isEmpty) {
      throw GroovkinEnvironmentException(
        'Staging requires GROOVKIN_STAGING_API_BASE. '
        'The production API is not used as a fallback.',
      );
    }
    final uri = _validatedEndpoint(text, 'GROOVKIN_STAGING_API_BASE');
    var path = uri.path;
    if (path.isEmpty || path == '/') path = '/api/';
    if (!path.endsWith('/')) path = '$path/';
    return '${_origin(uri)}$path';
  }

  static String _socketOrigin(String raw) {
    final uri = _validatedEndpoint(raw.trim(), 'GROOVKIN_STAGING_SOCKET_ORIGIN');
    return _origin(uri);
  }

  static Uri _validatedEndpoint(String text, String label) {
    final uri = Uri.tryParse(text);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw GroovkinEnvironmentException(
        '$label must be an absolute http or https URL.',
      );
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw GroovkinEnvironmentException(
        '$label must use http or https.',
      );
    }
    if (isProductionHost(uri.host)) {
      throw GroovkinEnvironmentException(
        '$label cannot use the production Groovkin host.',
      );
    }
    return uri;
  }

  static String _origin(Uri uri) {
    final port = uri.hasPort ? ':${uri.port}' : '';
    return '${uri.scheme}://${uri.host}$port';
  }

  static Uri? _httpUri(String target) {
    final uri = Uri.tryParse(target.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    return uri;
  }

  static String _normalizeHost(String host) {
    var normalized = host.trim().toLowerCase();
    while (normalized.endsWith('.')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }

  static bool _sameOrigin(Uri left, Uri right) {
    return left.scheme.toLowerCase() == right.scheme.toLowerCase() &&
        _normalizeHost(left.host) == _normalizeHost(right.host) &&
        left.port == right.port;
  }
}
