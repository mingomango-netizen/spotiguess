import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Spotify login using Authorization Code with PKCE (no client secret needed).
class SpotifyAuth {
  static const redirectUri = 'spotiguess://callback';
  static const callbackScheme = 'spotiguess';
  static const scopes = [
    'playlist-read-private',
    'playlist-read-collaborative',
    'user-library-read',
    'user-read-playback-state',
    'user-modify-playback-state',
    'user-read-currently-playing',
  ];

  static const _kClientId = 'client_id';
  static const _kAccess = 'access_token';
  static const _kRefresh = 'refresh_token';
  static const _kExpires = 'expires_at';

  String? clientId;
  String? _accessToken;
  String? _refreshToken;
  DateTime? _expiresAt;

  bool get isLoggedIn => _refreshToken != null;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    clientId = p.getString(_kClientId);
    _accessToken = p.getString(_kAccess);
    _refreshToken = p.getString(_kRefresh);
    final e = p.getInt(_kExpires);
    _expiresAt = e == null ? null : DateTime.fromMillisecondsSinceEpoch(e);
  }

  Future<void> setClientId(String id) async {
    clientId = id.trim();
    final p = await SharedPreferences.getInstance();
    await p.setString(_kClientId, clientId!);
  }

  Future<void> login() async {
    final id = clientId;
    if (id == null || id.isEmpty) throw Exception('Add your Spotify Client ID first.');
    final verifier = _randomString(64);
    final challenge = base64UrlEncode(sha256.convert(utf8.encode(verifier)).bytes)
        .replaceAll('=', '');
    final state = _randomString(16);
    final url = Uri.https('accounts.spotify.com', '/authorize', {
      'client_id': id,
      'response_type': 'code',
      'redirect_uri': redirectUri,
      'code_challenge_method': 'S256',
      'code_challenge': challenge,
      'scope': scopes.join(' '),
      'state': state,
    });
    final result = await FlutterWebAuth2.authenticate(
      url: url.toString(),
      callbackUrlScheme: callbackScheme,
    );
    final params = Uri.parse(result).queryParameters;
    if (params['error'] != null) throw Exception('Spotify said: ${params['error']}');
    if (params['state'] != state) throw Exception('Login failed (state mismatch).');
    final code = params['code'];
    if (code == null) throw Exception('Login failed (no code returned).');
    await _tokenRequest({
      'grant_type': 'authorization_code',
      'code': code,
      'redirect_uri': redirectUri,
      'client_id': id,
      'code_verifier': verifier,
    });
  }

  /// The refresh in progress, shared by everyone who needs a token: Spotify
  /// retires the old refresh token, so using it twice would log you out.
  Future<void>? _refreshing;

  /// Returns a valid access token, refreshing it if needed.
  Future<String> accessToken() async {
    if (_accessToken != null &&
        _expiresAt != null &&
        DateTime.now().isBefore(_expiresAt!.subtract(const Duration(minutes: 1)))) {
      return _accessToken!;
    }
    if (_refreshToken == null) throw Exception('Not logged in.');
    await (_refreshing ??= _tokenRequest({
      'grant_type': 'refresh_token',
      'refresh_token': _refreshToken!,
      'client_id': clientId!,
    }).whenComplete(() => _refreshing = null));
    final token = _accessToken;
    if (token == null) throw Exception('Not logged in.');
    return token;
  }

  Future<void> logout() async {
    _accessToken = null;
    _refreshToken = null;
    _expiresAt = null;
    final p = await SharedPreferences.getInstance();
    await p.remove(_kAccess);
    await p.remove(_kRefresh);
    await p.remove(_kExpires);
  }

  Future<void> _tokenRequest(Map<String, String> body) async {
    final res = await http.post(
      Uri.https('accounts.spotify.com', '/api/token'),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: body,
    ).timeout(const Duration(seconds: 15),
        onTimeout: () => throw Exception('Spotify didn\'t answer. Check your connection.'));
    final refreshing = body['grant_type'] == 'refresh_token';
    // Logged out (or in again) while waiting: this answer is out of date.
    if (refreshing && body['refresh_token'] != _refreshToken) return;
    if (res.statusCode != 200) {
      // Only "invalid_grant" means the login itself is no longer valid.
      // Anything else (e.g. an outage) can work again in a moment.
      if (refreshing && res.body.contains('invalid_grant')) {
        await logout();
        throw Exception('Your Spotify login has expired. Please log in again.');
      }
      throw Exception('Spotify login failed (${res.statusCode}): ${res.body}');
    }
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    _accessToken = j['access_token'] as String;
    _refreshToken = (j['refresh_token'] as String?) ?? _refreshToken;
    _expiresAt = DateTime.now().add(Duration(seconds: (j['expires_in'] as num).toInt()));
    final p = await SharedPreferences.getInstance();
    await p.setString(_kAccess, _accessToken!);
    if (_refreshToken != null) await p.setString(_kRefresh, _refreshToken!);
    await p.setInt(_kExpires, _expiresAt!.millisecondsSinceEpoch);
  }

  static String _randomString(int length) {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final r = Random.secure();
    return List.generate(length, (_) => chars[r.nextInt(chars.length)]).join();
  }
}
