import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

const _redacted = '[redacted]';

final RegExp _bearer = RegExp(
  r'Bearer\s+\S+',
  caseSensitive: false,
);

final RegExp _jwt = RegExp(
  r'eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}',
);

final RegExp _assignedSecret = RegExp(
  r'(authorization|proxy-authorization|cookie|set-cookie|password|passwd|token|secret|otp|api[_-]?key|credential)\s*[:=]\s*[^\s&"]+',
  caseSensitive: false,
);

bool isSensitiveLogKey(String key) {
  final normalized = key.toLowerCase().replaceAll('-', '_');
  const exact = {
    'authorization',
    'proxy_authorization',
    'cookie',
    'set_cookie',
    'token',
    'access_token',
    'refresh_token',
    'id_token',
    'password',
    'password_confirmation',
    'current_password',
    'otp',
    'secret',
    'client_secret',
    'api_key',
    'apikey',
    'device_token',
    'fcm_token',
    'bearer',
    'credential',
    'credentials',
  };
  if (exact.contains(normalized)) return true;
  return normalized.contains('password') ||
      normalized.contains('token') ||
      normalized.contains('secret') ||
      normalized.contains('authorization') ||
      normalized.contains('cookie') ||
      normalized.endsWith('_otp') ||
      normalized == 'otp';
}

Map<String, Object?> redactHeaders(Map<dynamic, dynamic> headers) {
  return {
    for (final entry in headers.entries)
      entry.key.toString(): isSensitiveLogKey(entry.key.toString())
          ? _redacted
          : _redactValue(entry.value),
  };
}

/// Log text with credentials, bearer tokens, and sensitive fields removed.
String redactForLog(Object? value) {
  final redacted = _redactValue(value);
  try {
    if (redacted is String) return _redactString(redacted);
    return _redactString(jsonEncode(redacted));
  } catch (_) {
    return _redactString('$redacted');
  }
}

String redactUri(Uri uri) {
  final sensitive = uri.queryParameters.keys.where(isSensitiveLogKey).toList();
  final cleaned = sensitive.isEmpty
      ? uri
      : uri.replace(
          queryParameters: {
            for (final entry in uri.queryParameters.entries)
              entry.key: isSensitiveLogKey(entry.key) ? _redacted : entry.value,
          },
        );
  return _redactString(cleaned.toString());
}

Object? _redactValue(Object? value) {
  if (value is String) {
    final decoded = _tryDecodeJson(value);
    if (decoded != null) return _redactValue(decoded);
    return _redactString(value);
  }
  if (value is Map) {
    return {
      for (final entry in value.entries)
        entry.key.toString(): isSensitiveLogKey(entry.key.toString())
            ? _redacted
            : _redactValue(entry.value),
    };
  }
  if (value is List) {
    return [for (final item in value) _redactValue(item)];
  }
  return value;
}

Object? _tryDecodeJson(String value) {
  final trimmed = value.trim();
  if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) return null;
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is Map || decoded is List) return decoded;
  } catch (_) {}
  return null;
}

String _redactString(String input) {
  return input
      .replaceAll(_bearer, 'Bearer $_redacted')
      .replaceAll(_jwt, _redacted)
      .replaceAllMapped(_assignedSecret, (match) {
    final label = match.group(1) ?? 'secret';
    return '$label=$_redacted';
  });
}

List<String> redactedHttpLog({
  String? method,
  Uri? uri,
  int? statusCode,
  Object? body,
  Map<dynamic, dynamic>? headers,
}) {
  final lines = <String>[
    [
      if (method != null && method.isNotEmpty) method,
      if (uri != null) redactUri(uri),
      if (statusCode != null) statusCode.toString(),
    ].join(' '),
  ];
  if (headers != null && headers.isNotEmpty) {
    lines.add(redactForLog(redactHeaders(headers)));
  }
  if (body != null) lines.add(redactForLog(body));
  return lines;
}

/// Debug-only Dio log. Release builds write nothing. Debug lines are redacted.
class RedactingDioLogger extends Interceptor {
  RedactingDioLogger({
    this.write,
    bool? enabled,
  }) : enabled = enabled ?? kDebugMode;

  final void Function(String message)? write;
  final bool enabled;

  void record({
    String? method,
    Uri? uri,
    int? statusCode,
    Object? body,
    Map<dynamic, dynamic>? headers,
  }) {
    if (!enabled) return;
    final sink = write ?? logRedacted;
    for (final line in redactedHttpLog(
      method: method,
      uri: uri,
      statusCode: statusCode,
      body: body,
      headers: headers,
    )) {
      sink(line);
    }
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    record(
      method: options.method,
      uri: options.uri,
      body: options.data,
    );
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    record(
      method: response.requestOptions.method,
      uri: response.requestOptions.uri,
      statusCode: response.statusCode,
      body: response.data,
    );
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    record(
      method: err.requestOptions.method,
      uri: err.requestOptions.uri,
      statusCode: err.response?.statusCode,
      body: err.response?.data ?? err.message,
    );
    handler.next(err);
  }
}

void logRedacted(String message) {
  if (!kDebugMode) return;
  debugPrint(redactForLog(message));
}
