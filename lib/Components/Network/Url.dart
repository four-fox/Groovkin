import 'package:groovkin/config/groovkin_environment.dart';

class Url {
  static final Url _singleton = Url._internal();

  factory Url() => _singleton;

  Url._internal();

  String get baseUrl => GroovkinEnvironment.current.apiBaseUrl;

  String get socketUrl => GroovkinEnvironment.current.socketOrigin;

  String get imageUrl => GroovkinEnvironment.current.imageBaseUrl;
}

/// Relative media stays on the configured image host.
/// An absolute http(s) URL is left unchanged so it is not prefixed twice.
String resolvePublicMediaUrl(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return value;
  final lower = value.toLowerCase();
  if (lower.startsWith('https://') || lower.startsWith('http://')) {
    return value;
  }
  final base = Url().imageUrl;
  if (value.startsWith('/')) {
    final origin = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    return '$origin$value';
  }
  final prefix = base.endsWith('/') ? base : '$base/';
  return '$prefix$value';
}
