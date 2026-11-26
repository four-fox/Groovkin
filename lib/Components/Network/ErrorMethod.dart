import 'dart:convert';

import 'package:bot_toast/bot_toast.dart';
import 'package:dio/dio.dart';
import 'package:get/get.dart' as getx;
import 'package:groovkin/Components/colors.dart';
import 'package:groovkin/auth/session_cleanup.dart';
import 'package:groovkin/services/socket_io_class.dart';

import 'API.dart';

dynamic returnResponse(Response? responseData, {bool suppressToast = false}) {
  final previous = _suppressTransportToast;
  _suppressTransportToast = suppressToast;
  try {
    return _dispatchResponse(responseData);
  } finally {
    _suppressTransportToast = previous;
  }
}

dynamic _dispatchResponse(Response? responseData) {
  if (responseData == null) {
    _showTransportError('Internet Error');
    return null;
  }
  if (!API.toastsSilencedForTests) {
    BotToast.closeAllLoading();
  }
  switch (responseData.statusCode) {
    case 200:
      var responseJson = json.decode(responseData.data.toString());
      return responseJson;
    case 400:
      _showTransportError(_responseMessage(responseData));
      return responseData;
    case 401:
      if (_responseMessage(responseData) == "Unauthenticated.") {
        _showTransportError("Session has been expired!! Please Sign in again");
        SocketIoClass().disconnect();
        onSessionRevoked?.call();
        API().sp.erase();
      } else {
        _showTransportError(_responseMessage(responseData));
      }
      return responseData;
    case 404:
      _showTransportError(_responseMessage(responseData));
      return responseData;
    case 410:
      _showTransportError(_responseMessage(responseData));
      if (!API.toastsSilencedForTests) {
        getx.Get.back();
      }
      return responseData;
    case 403:
      _showTransportError(_responseMessage(responseData));
      return responseData;
    case 409:
      _showTransportError(_responseMessage(responseData) ??
          'That action conflicts with the current record. Refresh and try again.');
      return responseData;
    case 422:
      final payload = responseData.data;
      final details = payload is Map ? payload["data"] : null;
      if (details == null) {
        _showTransportError(_responseMessage(responseData) ??
            'Please check the entered information and try again.');
        return responseData;
      }
      _showTransportError(details.toString());
      return responseData;
    case 429:
      _showTransportError(_responseMessage(responseData) ??
          'Too many requests. Wait a moment, then try again.');
      return responseData;
    case 503:
      _showTransportError(_responseMessage(responseData) ??
          'Groovkin is temporarily unavailable. Try again shortly.');
      return responseData;
    case 500:
    default:
      final payload = responseData.data;
      final details = payload is Map ? payload["data"] : null;
      _showTransportError(details?.toString() ??
          'Error occurred while Communication with Server with StatusCode : ${responseData.statusCode}');
      return responseData;
  }
}

String? _responseMessage(Response responseData) {
  final payload = responseData.data;
  if (payload is Map && payload["message"] != null) {
    return payload["message"].toString();
  }
  return null;
}

bool _suppressTransportToast = false;

void _showTransportError(String? text) {
  if (_suppressTransportToast || API.toastsSilencedForTests) return;
  bottomToast(text: text);
}
