import 'package:bot_toast/bot_toast.dart';
import 'package:dio/dio.dart';
import 'package:get/get.dart' as getx;
import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/Components/Network/backend_error.dart';
import 'package:groovkin/Routes/app_pages.dart';
import 'package:groovkin/auth/session_cleanup.dart';
import 'package:groovkin/services/socket_io_class.dart';

import '../colors.dart';

class InterceptorsServices extends Interceptor {
  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    handler.next(err);
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    if (response.statusCode == 401) {
      final payload = response.data;
      final message = payload is Map ? payload['message']?.toString() : null;
      if (message == 'Unauthenticated.') {
        SocketIoClass().disconnect();
        onSessionRevoked?.call();
        API().sp.erase();
        API().sp.write("intro", true);
        getx.Get.offAllNamed(Routes.loginScreen);
        bottomToast(text: "Token Expired!!");
      }
    }

    final suppressToast =
        response.requestOptions.extra['suppressErrorToast'] == true ||
            API.toastsSilencedForTests;
    if (response.statusCode! > 400 && !suppressToast) {
      BotToast.closeAllLoading();
      BotToast.showText(text: backendErrorMessage(response));
    }

    handler.next(response);
  }
}
