import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:get/get.dart';
import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/config/groovkin_environment.dart';
import 'package:groovkin/Components/button.dart';
import 'package:groovkin/Components/colors.dart';
import 'package:groovkin/View/authView/autController.dart';
import 'package:groovkin/utils/constant.dart' as con;
import 'package:groovkin/utils/spotify_pkce.dart';
import 'package:http/http.dart' as http;

class SocialSignIn extends StatefulWidget {
  final bool showGoogle, showFacebook, showApple, showSpotify;

  /// Signup screens collect a location and check it before the native SDK.
  /// Login keeps the same buttons for returning users and does not.
  final bool requireLocationCheck;

  const SocialSignIn({
    super.key,
    this.showApple = true,
    this.showFacebook = true,
    this.showGoogle = true,
    this.showSpotify = false,
    this.requireLocationCheck = false,
  });

  @override
  State<SocialSignIn> createState() => _SocialSignInState();
}

class _SocialSignInState extends State<SocialSignIn> {
  late final AuthController _authController;
  String? _accessToken;

  @override
  void initState() {
    super.initState();
    if (Get.isRegistered<AuthController>()) {
      _authController = Get.find();
    } else {
      _authController = Get.put(AuthController());
    }
  }

  Future<bool> _allowSocialStart() async {
    if (!widget.requireLocationCheck) {
      _authController.attachRegistrationLocation = false;
      return true;
    }
    return _authController.prepareRegistrationLocation(context);
  }

  Future<void> loginWithSpotify() async {
    if (!GroovkinEnvironment.current.allowsSpotify) return;
    if (!await _allowSocialStart()) return;
    const clientId = con.clientId;
    const redirectUri = "groovkin://callback";
    final verifier = SpotifyPkce.generateRandom();
    final state = SpotifyPkce.generateRandom(length: 32);
    final authUrl = SpotifyPkce.authorizationUri(
      clientId: clientId,
      redirectUri: redirectUri,
      verifier: verifier,
      state: state,
    );

    // final authUrl = Uri.parse('https://appleid.apple.com/auth/authorize?'
    //     'response_type=code&'
    //     'client_id=com.your.bundle.id&' // Your Services ID
    //     'redirect_uri=$redirectUri&'
    //     'scope=music');

    try {
      // Open browser for Spotify login
      final result = await FlutterWebAuth2.authenticate(
        url: authUrl.toString(),
        callbackUrlScheme: 'groovkin',
        options: const FlutterWebAuth2Options(
          useWebview: false,
        ),
      );

      final callback = Uri.parse(result);
      if (callback.queryParameters['state'] != state) {
        throw const FormatException('Invalid Spotify OAuth state');
      }
      final code = callback.queryParameters['code'];
      if (code == null || code.isEmpty) {
        throw const FormatException('Missing Spotify authorization code');
      }
      // Exchange code for access token
      final response = await http.post(
        Uri.parse("https://accounts.spotify.com/api/token"),
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        body: {
          'grant_type': 'authorization_code',
          'client_id': clientId,
          'code': code,
          'redirect_uri': redirectUri,
          'code_verifier': verifier,
        },
      );
      if (response.statusCode != 200) {
        throw const FormatException('Spotify token exchange failed');
      }
      final data = json.decode(response.body);
      final accessToken = data is Map<String, dynamic>
          ? data['access_token']?.toString()
          : null;
      if (accessToken == null || accessToken.isEmpty) {
        throw const FormatException('Spotify token response was invalid');
      }
      if (!mounted) return;
      setState(() {
        _accessToken = accessToken;
      });
      await API().sp.write("accessToken", _accessToken);
      if (_accessToken != null) {
        await _fetchUserProfile(_accessToken!);
      }
    } catch (_) {
      if (kDebugMode) {
        debugPrint('Spotify sign-in did not complete');
      }
    }
  }

  Future<void> _fetchUserProfile(String accessToken) async {
    final response = await http.get(
      Uri.parse("https://api.spotify.com/v1/me"),
      headers: {
        "Authorization": "Bearer $accessToken",
      },
    );

    if (response.statusCode == 200) {
      final userData = jsonDecode(response.body);
      String email = userData["email"];
      String name = userData["display_name"];
      _authController.emailController.text = email;
      API().sp.write("nameSocial", name);
      API().sp.write("emailSocial", email);
      _authController.sigUp(context,
          signUpPlatform: "spotify", platformId: accessToken);
    }
  }

  @override
  Widget build(BuildContext context) {
    var theme = Theme.of(context);
    return Column(
      children: [
        if (widget.showApple)
          if (Platform.isIOS)
            CustomButtonWithIcon(
              onTap: () async {
                if (!await _allowSocialStart()) return;
                _authController.appleSignIn();
              },
              text: "Continue with Apple",
              iconValue: true,
              bgColor: Colors.transparent,
              gradientClr: true,
              color2: DynamicColor.grayClr.withValues(alpha: 0.4),
              color1: DynamicColor.grayClr.withValues(alpha: 0.1),
              imageIconn: ImageIcon(
                const AssetImage("assets/apple.png"),
                color: theme.primaryColor,
              ),
            ),
        if (widget.showApple)
          if (Platform.isIOS)
            const SizedBox(
              height: 20,
            ),
        if (widget.showFacebook)
          // if (Platform.isAndroid)
          CustomButtonWithIcon(
              onTap: () async {
                if (!await _allowSocialStart()) return;
                _authController.loginWithFacebook();
              },
              text: "Continue with Facebook",
              iconValue: true,
              bgColor: Colors.transparent,
              gradientClr: true,
              color2: DynamicColor.grayClr.withValues(alpha: 0.4),
              color1: DynamicColor.grayClr.withValues(alpha: 0.1),
              imageIconn: ImageIcon(
                const AssetImage("assets/facebook.png"),
                color: theme.primaryColor,
              )),
        const SizedBox(
          height: 20,
        ),
        if (widget.showGoogle)
          // if (Platform.isAndroid)
          CustomButtonWithIcon(
              onTap: () async {
                if (!await _allowSocialStart()) return;
                _authController.googleSignIn();
              },
              text: "Continue with Google",
              iconValue: true,
              bgColor: Colors.transparent,
              gradientClr: true,
              color2: DynamicColor.grayClr.withValues(alpha: 0.4),
              color1: DynamicColor.grayClr.withValues(alpha: 0.1),
              imageIconn: ImageIcon(
                const AssetImage("assets/google.png"),
                color: theme.primaryColor,
              )),
        if (widget.showGoogle)
          // if (Platform.isAndroid)
          const SizedBox(
            height: 20,
          ),
        if (widget.showSpotify)
          CustomButtonWithIcon(
            onTap: () {
              loginWithSpotify();
            },
            text: "Continue with Spotify",
            iconValue: true,
            bgColor: Colors.transparent,
            gradientClr: true,
            color2: DynamicColor.grayClr.withValues(alpha: 0.4),
            color1: DynamicColor.grayClr.withValues(alpha: 0.1),
            imageIconn: ImageIcon(
              const AssetImage("assets/spotify.png"),
              color: theme.primaryColor,
            ),
          ),
      ],
    );
  }
}
