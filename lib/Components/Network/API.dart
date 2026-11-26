// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:core';
import 'package:bot_toast/bot_toast.dart';
import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:get_storage/get_storage.dart';
import 'package:groovkin/Components/Network/interceptors_service.dart';
import 'package:groovkin/config/groovkin_environment.dart';
import 'package:groovkin/Components/Network/redacting_log.dart';
import 'package:groovkin/Components/colors.dart';
import 'ErrorMethod.dart';
import 'Url.dart';

String dummyProfile =
    "https://www.itdp.org/wp-content/uploads/2021/06/avatar-man-icon-profile-placeholder-260nw-1229859850-e1623694994111.jpg";

class API {
  /// SingleTon
  static final API _singleton = API._internal();
  var sp = GetStorage();
  late Dio dio;

  factory API() {
    return _singleton;
  }

  API._internal() : dio = Dio() {
    dio = Dio(BaseOptions(
      validateStatus: (statusCode) => statusCode! < 500,
      connectTimeout: const Duration(seconds: 180),
      receiveTimeout: const Duration(seconds: 180),
    ));
    dio.interceptors.add(InterceptorsServices());
    if (kDebugMode) {
      dio.interceptors.add(RedactingDioLogger());
    }
  }

  Response _environmentBlock(String target) {
    return Response(
      requestOptions: RequestOptions(path: target),
      statusCode: 0,
      data: const {
        'status': false,
        'message': 'This build is not allowed to contact that server.',
        'error_code': 'ENVIRONMENT_BLOCKED',
      },
    );
  }

  Response? _rejectUnsafe(String target) {
    if (GroovkinEnvironment.current.allowsRequest(target)) return null;
    return _environmentBlock(target);
  }

  /// Staging and mock do not follow redirects. Production keeps Dio's default.
  Options _withoutRedirects(Options options) {
    if (GroovkinEnvironment.current.runtime == GroovkinRuntime.production) {
      return options;
    }
    return options.copyWith(followRedirects: false, maxRedirects: 0);
  }

  Response? _rejectRedirect(Response response) {
    final allowed = GroovkinEnvironment.current.allowsCompletedExchange(
      statusCode: response.statusCode,
      redirectLocations: [
        for (final hop in response.redirects) hop.location.toString(),
      ],
    );
    if (allowed) return null;
    return _environmentBlock(response.requestOptions.uri.toString());
  }

  /// Replaced in tests so image uploads can be checked without a live host.
  @visibleForTesting
  static HttpClientAdapter? imageTransportForTests;

  /// Unit tests have no toast navigator. Production leaves this false.
  @visibleForTesting
  static bool silenceToastsForTests = false;

  /// Library-safe view of [silenceToastsForTests] for other Groovkin code.
  static bool get toastsSilencedForTests => silenceToastsForTests;

  ///Get
  Future<dynamic> getApi({
    url,
    fullUrl,
    Map<String, dynamic>? queryParameters,
    bool isLoader = true,
    bool isFromSpotify = false,
    bool suppressErrorToast = false,
  }) async {
    dio.options.headers['Authorization'] = isFromSpotify
        ? "Bearer ${sp.read('accessToken')}"
        : "Bearer ${sp.read('token')}";
    dio.options.headers['Accept'] = "application/json";
    if (url != "") {
      final target = fullUrl ?? Url().baseUrl + url;
      final blocked = _rejectUnsafe(target);
      if (blocked != null) return blocked;
      try {
        if (isLoader == true) {
          showLoading();
        }

        final response = await dio.get(
          target,
          queryParameters: queryParameters,
          options: _withoutRedirects(Options(
            extra: {'suppressErrorToast': suppressErrorToast},
          )),
        );
        final redirected = _rejectRedirect(response);
        if (redirected != null) {
          _closeApiLoading();
          return redirected;
        }

        _closeApiLoading();
        return response;
      } on DioException catch (e) {
        _closeApiLoading();
        final redirected =
            e.response == null ? null : _rejectRedirect(e.response!);
        if (redirected != null) return redirected;
        if (e.response == null) {
          // Pure network failure (no HTTP response). Return a synthetic
          // status-0 response so callers can distinguish connectivity
          // problems from backend validation errors.
          return Response(
            requestOptions: e.requestOptions,
            statusCode: 0,
            data: {
              "status": false,
              "message": "Network error",
              "data": e.message,
            },
          );
        }
        return returnResponse(
          e.response!,
          suppressToast:
              e.requestOptions.extra['suppressErrorToast'] == true,
        );
      }
    }
  }

  ///Post
  Future<dynamic> postApi(
    formData,
    url, {
    fullUrl,
    auth = true,
    multiPart = false,
    showProgress = true,
    suppressErrorToast = false,
    context,
    /*required RoundedLoadingButtonController postButton*/
  }) async {
    final target = fullUrl ?? Url().baseUrl + url;
    final blocked = _rejectUnsafe(target);
    if (blocked != null) return blocked;
    logRedacted(target);

    try {
      if (auth == true) {
        dio.options.headers['Authorization'] = "Bearer ${sp.read('token')}";
        // dio.options.headers['Accept'] = "application/json";
      }

      if (showProgress) {
        showLoading();
      }

      dynamic response = await dio.post(
        target,
        data: formData,
        options: _withoutRedirects(multiPart == true
            ? Options(
                headers: {
                  Headers.acceptHeader: "application/json",
                },
                extra: {'suppressErrorToast': suppressErrorToast},
                contentType: 'multipart/form-data',
              )
            : Options(
                headers: {
                  Headers.acceptHeader: "application/json",
                },
                extra: {'suppressErrorToast': suppressErrorToast},
              )),
        onSendProgress: (int progress, int total) {},
      );
      final redirected = _rejectRedirect(response);
      if (redirected != null) {
        _closeApiLoading();
        return redirected;
      }

      _closeApiLoading();

      return response;
    } on DioException catch (e) {
      _closeApiLoading();
      final redirected =
          e.response == null ? null : _rejectRedirect(e.response!);
      if (redirected != null) return redirected;
      logRedacted(e.toString());
      return returnResponse(
        e.response,
        suppressToast: e.requestOptions.extra['suppressErrorToast'] == true,
      );
    } catch (e) {
      _closeApiLoading();
      logRedacted(e.toString());
      _showApiText('The request could not be completed. Please try again.');
      return Response(
        requestOptions: RequestOptions(path: target),
        statusCode: 0,
        data: const {
          'status': false,
          'message': 'The request could not be completed. Please try again.',
        },
      );
    }
  }

  Future<Response> jsonPostApi(
    String url, {
    Map<String, dynamic>? body,
    Map<String, dynamic>? headers,
    bool auth = true,
    bool showProgress = false,
    bool suppressErrorToast = false,
  }) async {
    try {
      final target = Url().baseUrl + url;
      final blocked = _rejectUnsafe(target);
      if (blocked != null) return blocked;
      if (auth == true) {
        dio.options.headers['Authorization'] = "Bearer ${sp.read('token')}";
      }
      final requestHeaders = <String, dynamic>{
        Headers.acceptHeader: "application/json",
        Headers.contentTypeHeader: "application/json",
        ...?headers,
      };
      if (showProgress) showLoading();
      final response = await dio.post(
        target,
        data: body ?? <String, dynamic>{},
        options: _withoutRedirects(Options(
          headers: requestHeaders,
          extra: {'suppressErrorToast': suppressErrorToast},
        )),
      );
      final redirected = _rejectRedirect(response);
      if (redirected != null) {
        if (showProgress) _closeApiLoading();
        return redirected;
      }
      if (showProgress) _closeApiLoading();
      return response;
    } on DioException catch (e) {
      if (showProgress) _closeApiLoading();
      final redirected =
          e.response == null ? null : _rejectRedirect(e.response!);
      if (redirected != null) return redirected;
      return e.response ??
          Response(
            requestOptions: e.requestOptions,
            statusCode: 0,
            data: {
              "status": false,
              "message": "Network error",
              "data": e.message,
            },
          );
    }
  }

  Future<Response> jsonDeleteApi(
    String url, {
    Map<String, dynamic>? headers,
    bool auth = true,
    bool showProgress = false,
  }) async {
    try {
      final target = Url().baseUrl + url;
      final blocked = _rejectUnsafe(target);
      if (blocked != null) return blocked;
      if (auth == true) {
        dio.options.headers['Authorization'] = "Bearer ${sp.read('token')}";
      }
      final requestHeaders = <String, dynamic>{
        Headers.acceptHeader: "application/json",
        Headers.contentTypeHeader: "application/json",
        ...?headers,
      };
      if (showProgress) showLoading();
      final response = await dio.delete(
        target,
        options: _withoutRedirects(Options(headers: requestHeaders)),
      );
      final redirected = _rejectRedirect(response);
      if (redirected != null) {
        if (showProgress) _closeApiLoading();
        return redirected;
      }
      if (showProgress) _closeApiLoading();
      return response;
    } on DioException catch (e) {
      if (showProgress) _closeApiLoading();
      final redirected =
          e.response == null ? null : _rejectRedirect(e.response!);
      if (redirected != null) return redirected;
      return e.response ??
          Response(
            requestOptions: e.requestOptions,
            statusCode: 0,
            data: {
              "status": false,
              "message": "Network error",
              "data": e.message,
            },
          );
    }
  }

  ///Post
  Future<dynamic> imagePostApi(
    formData,
    url, {
    bool showProgress = true,
  }) async {
    final target = Url().baseUrl + url;
    final blocked = _rejectUnsafe(target);
    if (blocked != null) return blocked;
    try {
      dio.options.headers['Authorization'] = "Bearer ${sp.read('token')}";
      dio.options.headers['accept'] = "application/json";

      if (showProgress) showLoading();

      final locked =
          GroovkinEnvironment.current.runtime != GroovkinRuntime.production;
      final client = Dio(BaseOptions(
        followRedirects: !locked,
        maxRedirects: locked ? 0 : 5,
        validateStatus: locked ? (code) => code != null && code < 500 : null,
      ));
      final transport = imageTransportForTests;
      if (transport != null) client.httpClientAdapter = transport;
      final response = await client.post(
        target,
        data: formData,
        options: Options(
          headers: {
            Headers.acceptHeader: "application/json",
            'Authorization': "Bearer ${sp.read('token')}"
          },
          contentType: 'multipart/form-data',
        ),
      );
      final redirected = _rejectRedirect(response);
      if (redirected != null) {
        if (showProgress) _closeApiLoading();
        return redirected;
      }

      if (showProgress) _closeApiLoading();

      return response;
    } on DioException catch (e) {
      if (showProgress) _closeApiLoading();
      final redirected =
          e.response == null ? null : _rejectRedirect(e.response!);
      if (redirected != null) return redirected;
      if (!API.silenceToastsForTests) {
        BotToast.showText(
            text:
                "${e.response!.data["message"]}\n${e.response!.data["errors"]["banner_image"]}",
            duration: Duration(seconds: 4),
            contentPadding: EdgeInsets.symmetric(horizontal: 10));
      }
      return e.response;
    }
  }

  /// Delete
  Future<dynamic> delete(
    formData,
    url, {
    fullUrl,
    auth = true,
    multiPart = false,
    showProgress = true,
    context,
    /*required RoundedLoadingButtonController postButton*/
  }) async {
    try {
      final target = fullUrl ?? Url().baseUrl + url;
      final blocked = _rejectUnsafe(target);
      if (blocked != null) return blocked;
      if (auth == true) {
        dio.options.headers['Authorization'] = "Bearer ${sp.read('token')}";
        // dio.options.headers['Accept'] = "application/json";
      }

      if (showProgress) {
        showLoading();
      }

      dynamic response = await dio.delete(
        target,
        data: formData,
        options: _withoutRedirects(multiPart == true
            ? Options(
                headers: {
                  Headers.acceptHeader: "application/json",
                },
                contentType: 'multipart/form-data',
              )
            : Options(
                headers: {
                  Headers.acceptHeader: "application/json",
                },
              )),
      );
      final redirected = _rejectRedirect(response);
      if (redirected != null) {
        _closeApiLoading();
        return redirected;
      }

      _closeApiLoading();

      return response;
    } on DioException catch (e) {
      _closeApiLoading();
      final redirected =
          e.response == null ? null : _rejectRedirect(e.response!);
      if (redirected != null) return redirected;
      return returnResponse(
        e.response,
        suppressToast: e.requestOptions.extra['suppressErrorToast'] == true,
      );
    }
  }

  Future<void> deleteAllKeysExceptOne(
      String keyToKeep, String themeMode) async {
    GetStorage storage = GetStorage();
    List<String> allKeys = storage.getKeys().toList();

    for (String key in allKeys) {
      if (key != keyToKeep && key != themeMode) {
        await storage.remove(key);
      }
    }
  }
}

errorIcon(postButton) async {
  postButton.error();
  Timer(const Duration(seconds: 3), () {
    postButton.reset();
  });
}

class LoaderClass extends StatelessWidget {
  const LoaderClass({super.key, this.colorOne, this.colorTwo});

  final Color? colorOne;
  final Color? colorTwo;

  @override
  Widget build(BuildContext context) {
    return SpinKitFoldingCube(
      itemBuilder: (BuildContext context, int index) {
        return DecoratedBox(
          decoration: BoxDecoration(
            color: index.isEven
                ? colorOne ?? DynamicColor.whiteClr
                : colorTwo ?? DynamicColor.whiteClr,
          ),
        );
      },
    );
  }
}

void closeApiLoading() => _closeApiLoading();

void _closeApiLoading() {
  if (API.silenceToastsForTests) return;
  BotToast.closeAllLoading();
}

void _showApiText(String text) {
  if (API.silenceToastsForTests) return;
  BotToast.showText(text: text);
}

showLoading() {
  if (API.silenceToastsForTests) return;
  return BotToast.showCustomLoading(
      toastBuilder: (_) => Center(
              child: LoaderClass(
            colorOne: DynamicColor.yellowClr,
            colorTwo: DynamicColor.yellowClr.withValues(alpha: 0.6),
          )),
      animationDuration: const Duration(milliseconds: 300));
}
