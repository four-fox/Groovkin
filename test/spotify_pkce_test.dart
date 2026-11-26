import 'package:flutter_test/flutter_test.dart';
import 'package:groovkin/utils/spotify_pkce.dart';

void main() {
  test('creates the RFC 7636 S256 challenge without padding', () {
    const verifier = 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk';

    expect(
      SpotifyPkce.challengeFor(verifier),
      'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
    );
  });

  test('authorization request uses PKCE and state without a secret', () {
    final uri = SpotifyPkce.authorizationUri(
      clientId: 'public-client-id',
      redirectUri: 'groovkin://callback',
      verifier: 'a' * 64,
      state: 'state-value',
    );

    expect(uri.scheme, 'https');
    expect(uri.host, 'accounts.spotify.com');
    expect(uri.queryParameters['code_challenge_method'], 'S256');
    expect(uri.queryParameters['code_challenge'], isNotEmpty);
    expect(uri.queryParameters['state'], 'state-value');
    expect(uri.queryParameters, isNot(contains('client_secret')));
  });

  test('random verifier and state values have sufficient entropy', () {
    final verifier = SpotifyPkce.generateRandom();
    final state = SpotifyPkce.generateRandom(length: 32);

    expect(verifier, hasLength(64));
    expect(state, hasLength(32));
    expect(verifier, isNot(state));
  });
}
