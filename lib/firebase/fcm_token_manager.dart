import 'dart:async';

import 'package:dio/dio.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:get_storage/get_storage.dart';
import 'package:groovkin/config/groovkin_environment.dart';

const int kMaximumFcmTokenLength = 4096;

class AuthSessionSnapshot {
  const AuthSessionSnapshot({
    required this.userId,
    required this.accessToken,
  });

  final String userId;
  final String accessToken;

  static AuthSessionSnapshot? fromStorage(GetStorage storage) {
    final userId = storage.read('userId')?.toString().trim();
    final token = storage.read('token')?.toString().trim();
    if (userId == null ||
        userId.isEmpty ||
        userId == 'null' ||
        token == null ||
        token.isEmpty ||
        token == 'null') {
      return null;
    }
    return AuthSessionSnapshot(userId: userId, accessToken: token);
  }

  bool sameCredentials(AuthSessionSnapshot? other) =>
      other != null &&
      userId == other.userId &&
      accessToken == other.accessToken;
}

abstract interface class DeviceTokenApi {
  Future<bool> register(AuthSessionSnapshot session, String deviceToken);

  Future<bool> unregister(AuthSessionSnapshot session, String deviceToken);
}

abstract interface class FcmTokenSource {
  Stream<String> get tokenRefreshes;

  Future<bool> permissionGranted();

  Future<String?> getToken();

  Future<void> deleteToken();
}

class FirebaseFcmTokenSource implements FcmTokenSource {
  FirebaseFcmTokenSource([this._providedMessaging]);

  final FirebaseMessaging? _providedMessaging;
  FirebaseMessaging get _messaging =>
      _providedMessaging ?? FirebaseMessaging.instance;

  @override
  Stream<String> get tokenRefreshes => _messaging.onTokenRefresh;

  @override
  Future<bool> permissionGranted() async {
    final status =
        (await _messaging.getNotificationSettings()).authorizationStatus;
    return status == AuthorizationStatus.authorized ||
        status == AuthorizationStatus.provisional;
  }

  @override
  Future<String?> getToken() => _messaging.getToken();

  @override
  Future<void> deleteToken() => _messaging.deleteToken();
}

/// Uses a dedicated Dio instance so a late 401 from a previous account cannot
/// clear the newly authenticated session through the app-wide interceptor.
class LaravelDeviceTokenApi implements DeviceTokenApi {
  LaravelDeviceTokenApi({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              validateStatus: (status) => status != null && status < 500,
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 5),
              sendTimeout: const Duration(seconds: 5),
            ));

  final Dio _dio;

  @override
  Future<bool> register(
    AuthSessionSnapshot session,
    String deviceToken,
  ) {
    return _send('PUT', session, deviceToken);
  }

  @override
  Future<bool> unregister(
    AuthSessionSnapshot session,
    String deviceToken,
  ) {
    return _send('DELETE', session, deviceToken);
  }

  Future<bool> _send(
    String method,
    AuthSessionSnapshot session,
    String deviceToken,
  ) async {
    final target =
        '${GroovkinEnvironment.current.apiBaseUrl}notifications/device-token';
    if (!GroovkinEnvironment.current.allowsRequest(target)) return false;
    try {
      final response = await _dio.request<Object?>(
        target,
        data: <String, String>{'device_token': deviceToken},
        options: Options(
          method: method,
          headers: <String, String>{
            Headers.acceptHeader: 'application/json',
            Headers.contentTypeHeader: 'application/json',
            'Authorization': 'Bearer ${session.accessToken}',
          },
        ),
      );
      final data = response.data;
      final successfulEnvelope =
          data is Map && data['status'] == true && data['data'] == null;
      return response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300 &&
          successfulEnvelope;
    } catch (_) {
      return false;
    }
  }
}

/// Owns the one-device-token-per-account lifecycle.
///
/// Operations are serialized. This guarantees that if an old registration is
/// already in flight during an account change, the new account's PUT is the
/// final ownership operation.
class FcmTokenManager {
  FcmTokenManager({
    required DeviceTokenApi api,
    required FcmTokenSource tokenSource,
    required AuthSessionSnapshot? Function() sessionReader,
    this.operationTimeout = const Duration(seconds: 5),
  })  : _api = api,
        _tokenSource = tokenSource,
        _sessionReader = sessionReader;

  factory FcmTokenManager.production() {
    final storage = GetStorage();
    return FcmTokenManager(
      api: LaravelDeviceTokenApi(),
      tokenSource: FirebaseFcmTokenSource(),
      sessionReader: () => AuthSessionSnapshot.fromStorage(storage),
    );
  }

  static FcmTokenManager _instance = FcmTokenManager.production();

  static FcmTokenManager get instance => _instance;

  static set instanceForTesting(FcmTokenManager manager) {
    _instance = manager;
  }

  final DeviceTokenApi _api;
  final FcmTokenSource _tokenSource;
  final AuthSessionSnapshot? Function() _sessionReader;
  final Duration operationTimeout;

  StreamSubscription<String>? _refreshSubscription;
  Future<void> _operations = Future<void>.value();
  AuthSessionSnapshot? _boundSession;
  String? _registeredToken;
  bool _started = false;

  Future<void> start() {
    if (!_started) {
      _started = true;
      try {
        _refreshSubscription = _tokenSource.tokenRefreshes.listen(
          (token) => unawaited(_enqueue(() => _register(token))),
          onError: (_) {},
        );
      } catch (_) {
        // Firebase is intentionally unavailable in non-device test shells.
      }
    }
    return syncAuthenticatedSession();
  }

  Future<void> onAuthenticated() => start();

  Future<void> syncAuthenticatedSession() {
    return _enqueue(() async {
      final session = _sessionReader();
      if (session == null) return;
      final oldSession = _boundSession;
      final oldToken = _registeredToken;
      if (oldSession != null &&
          oldToken != null &&
          oldSession.userId != session.userId) {
        await _bestEffortUnregister(oldSession, oldToken);
        _boundSession = null;
        _registeredToken = null;
      }
      bool allowed;
      try {
        allowed =
            await _tokenSource.permissionGranted().timeout(operationTimeout);
      } catch (_) {
        return;
      }
      if (!allowed || !_isCurrent(session)) return;
      String? token;
      try {
        token = await _tokenSource.getToken().timeout(operationTimeout);
      } catch (_) {
        return;
      }
      await _register(token);
    });
  }

  Future<void> _register(String? value) async {
    final token = value?.trim();
    final session = _sessionReader();
    if (session == null ||
        token == null ||
        token.isEmpty ||
        token.length > kMaximumFcmTokenLength ||
        !_isCurrent(session)) {
      return;
    }
    try {
      if (!await _tokenSource.permissionGranted().timeout(operationTimeout)) {
        return;
      }
    } catch (_) {
      return;
    }

    final oldSession = _boundSession;
    final oldToken = _registeredToken;
    if (oldSession != null &&
        oldToken != null &&
        oldSession.userId != session.userId) {
      await _bestEffortUnregister(oldSession, oldToken);
    }

    // Re-check immediately before sending. No request may borrow a session
    // that was replaced while Firebase was resolving its token.
    if (!_isCurrent(session)) return;
    bool registered;
    try {
      registered =
          await _api.register(session, token).timeout(operationTimeout);
    } catch (_) {
      registered = false;
    }
    if (registered) {
      _boundSession = session;
      _registeredToken = token;
    }
  }

  Future<void> beforeLogout({
    Duration networkTimeout = const Duration(seconds: 4),
  }) {
    return _enqueue(() async {
      final session = _sessionReader();
      String? token = _registeredToken;
      if (token == null || token.isEmpty) {
        try {
          token =
              (await _tokenSource.getToken().timeout(operationTimeout))?.trim();
        } catch (_) {
          token = null;
        }
      }

      if (session != null && token != null && token.isNotEmpty) {
        try {
          await _api.unregister(session, token).timeout(networkTimeout);
        } catch (_) {
          // Logout continues. Deleting the Firebase installation token below
          // makes the stale backend token unusable without retaining secrets.
        }
      }
      try {
        await _tokenSource.deleteToken().timeout(operationTimeout);
      } catch (_) {}
      _boundSession = null;
      _registeredToken = null;
    });
  }

  void onSessionRevoked() {
    _boundSession = null;
    _registeredToken = null;
    unawaited(_enqueue(() async {
      try {
        await _tokenSource.deleteToken().timeout(operationTimeout);
      } catch (_) {}
    }));
  }

  Future<void> _bestEffortUnregister(
    AuthSessionSnapshot session,
    String token,
  ) async {
    try {
      await _api.unregister(session, token).timeout(operationTimeout);
    } catch (_) {}
  }

  bool _isCurrent(AuthSessionSnapshot snapshot) =>
      snapshot.sameCredentials(_sessionReader());

  Future<void> _enqueue(Future<void> Function() operation) {
    final result = _operations.then((_) => operation());
    _operations = result.catchError((_) {});
    return result;
  }

  Future<void> dispose() async {
    await _refreshSubscription?.cancel();
    _refreshSubscription = null;
    _started = false;
  }
}
