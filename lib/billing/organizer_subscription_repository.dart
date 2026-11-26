import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/billing/organizer_subscription_models.dart';

abstract class OrganizerSubscriptionTransport {
  Future<SubscriptionHttpResult> get(String path);

  Future<SubscriptionHttpResult> post(
    String path,
    Map<String, dynamic> body,
  );
}

class ApiOrganizerSubscriptionTransport
    implements OrganizerSubscriptionTransport {
  @override
  Future<SubscriptionHttpResult> get(String path) async {
    try {
      final response = await API().getApi(
        url: path,
        isLoader: false,
        suppressErrorToast: true,
      );
      return SubscriptionHttpResult(
        statusCode: (response?.statusCode as int?) ?? 0,
        data: response?.data,
      );
    } catch (_) {
      return const SubscriptionHttpResult(statusCode: 0);
    }
  }

  @override
  Future<SubscriptionHttpResult> post(
    String path,
    Map<String, dynamic> body,
  ) async {
    try {
      final response = await API().jsonPostApi(
        path,
        body: body,
        showProgress: false,
        suppressErrorToast: true,
      );
      return SubscriptionHttpResult(
        statusCode: response.statusCode ?? 0,
        data: response.data,
      );
    } catch (_) {
      return const SubscriptionHttpResult(statusCode: 0);
    }
  }
}

/// Reads Laravel subscription routes. It does not purchase, cache Premium,
/// or connect to the paywall. Callers must not treat a verify acknowledgement
/// as Advanced Analytics access.
class OrganizerSubscriptionRepository {
  OrganizerSubscriptionRepository({OrganizerSubscriptionTransport? transport})
      : _transport = transport ?? ApiOrganizerSubscriptionTransport();

  final OrganizerSubscriptionTransport _transport;

  Future<SubscriptionOutcome<SubscriptionCatalog>> fetchCatalog() {
    return _get(
      OrganizerSubscriptionPaths.catalog,
      SubscriptionCatalog.tryParseEnvelope,
    );
  }

  Future<SubscriptionOutcome<SubscriptionStatus>> fetchStatus() {
    return _get(
      OrganizerSubscriptionPaths.status,
      SubscriptionStatus.tryParseEnvelope,
    );
  }

  Future<SubscriptionOutcome<SubscriptionVerification>> verifyGoogle(
    GoogleVerifyRequest request,
  ) {
    final invalid = validateGoogleVerify(request);
    if (invalid != null) return Future.value(_invalid(invalid));
    return _post(
      OrganizerSubscriptionPaths.verifyGoogle,
      request.toJson(),
      SubscriptionVerification.tryParseEnvelope,
    );
  }

  Future<SubscriptionOutcome<SubscriptionVerification>> verifyApple(
    AppleVerifyRequest request,
  ) {
    final invalid = validateAppleVerify(request);
    if (invalid != null) return Future.value(_invalid(invalid));
    return _post(
      OrganizerSubscriptionPaths.verifyApple,
      request.toJson(),
      SubscriptionVerification.tryParseEnvelope,
    );
  }

  Future<SubscriptionOutcome<SubscriptionRestore>> restore(
    SubscriptionRestoreRequest request,
  ) {
    final invalid = validateRestore(request);
    if (invalid != null) return Future.value(_invalid(invalid));
    return _post(
      OrganizerSubscriptionPaths.restore,
      request.toJson(),
      SubscriptionRestore.tryParseEnvelope,
    );
  }

  Future<SubscriptionOutcome<T>> _get<T>(
    String path,
    T? Function(dynamic body) parse,
  ) async {
    return _finish(await _transport.get(path), parse);
  }

  Future<SubscriptionOutcome<T>> _post<T>(
    String path,
    Map<String, dynamic> body,
    T? Function(dynamic body) parse,
  ) async {
    return _finish(await _transport.post(path, body), parse);
  }

  SubscriptionOutcome<T> _finish<T>(
    SubscriptionHttpResult http,
    T? Function(dynamic body) parse,
  ) {
    final problem = classifySubscriptionHttp(http);
    if (problem != null) return SubscriptionOutcome.failure(problem);
    final value = parse(http.data);
    if (value == null) {
      return SubscriptionOutcome.failure(
        SubscriptionProblem(
          kind: SubscriptionProblemKind.incomplete,
          statusCode: http.statusCode,
          message: 'Subscription response was incomplete.',
        ),
      );
    }
    return SubscriptionOutcome.success(value);
  }

  SubscriptionOutcome<T> _invalid<T>(String message) {
    return SubscriptionOutcome.failure(
      SubscriptionProblem(
        kind: SubscriptionProblemKind.validation,
        statusCode: 0,
        message: message,
        errorCode: 'VALIDATION_ERROR',
      ),
    );
  }
}
