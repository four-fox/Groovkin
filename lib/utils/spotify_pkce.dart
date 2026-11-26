import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

abstract final class SpotifyPkce {
  static const _alphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';

  static String generateRandom({int length = 64}) {
    if (length < 32) {
      throw ArgumentError.value(length, 'length', 'must be at least 32');
    }
    final random = Random.secure();
    return List.generate(
      length,
      (_) => _alphabet[random.nextInt(_alphabet.length)],
    ).join();
  }

  static String challengeFor(String verifier) => base64Url
      .encode(sha256.convert(utf8.encode(verifier)).bytes)
      .replaceAll('=', '');

  static Uri authorizationUri({
    required String clientId,
    required String redirectUri,
    required String verifier,
    required String state,
  }) =>
      Uri.https('accounts.spotify.com', '/authorize', {
        'client_id': clientId,
        'response_type': 'code',
        'redirect_uri': redirectUri,
        'scope': 'user-read-email user-top-read user-read-private',
        'show_dialog': 'true',
        'code_challenge_method': 'S256',
        'code_challenge': challengeFor(verifier),
        'state': state,
      });
}
