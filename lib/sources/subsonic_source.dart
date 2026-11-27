import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';

/// Any Subsonic-compatible music server: Nextcloud Music, Navidrome,
/// Airsonic, Gonic, Ampache... Songs stream into the built-in player.
class SubsonicSource {
  String? url;
  String? user;
  String? _password;

  /// Nextcloud Music only accepts the plain (hex-encoded) password form.
  bool _plainAuth = false;

  bool get isConfigured => url != null && user != null && _password != null;

  String get serverName => url == null ? '' : Uri.tryParse(url!)?.host ?? url!;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    url = p.getString('subsonic_url');
    user = p.getString('subsonic_user');
    _password = p.getString('subsonic_pass');
    _plainAuth = p.getBool('subsonic_plain') ?? false;
  }

  /// Checks the login works, then saves it.
  Future<void> connect(String serverUrl, String username, String password) async {
    var u = serverUrl.trim();
    if (!u.startsWith('http://') && !u.startsWith('https://')) u = 'https://$u';
    u = u.replaceAll(RegExp(r'/+$'), '');
    url = u;
    user = username.trim();
    _password = password;
    _plainAuth = false;
    try {
      await _get('ping');
    } on SubsonicException catch (e) {
      // 41 = token login not supported (e.g. Nextcloud Music): use the other form.
      if (e.code != 41 && e.code != 40) rethrow;
      _plainAuth = true;
      await _get('ping');
    }
    final p = await SharedPreferences.getInstance();
    await p.setString('subsonic_url', url!);
    await p.setString('subsonic_user', user!);
    await p.setString('subsonic_pass', _password!);
    await p.setBool('subsonic_plain', _plainAuth);
  }

  Future<void> disconnect() async {
    url = user = _password = null;
    final p = await SharedPreferences.getInstance();
    for (final k in ['subsonic_url', 'subsonic_user', 'subsonic_pass', 'subsonic_plain']) {
      await p.remove(k);
    }
  }

  Map<String, String> _auth() {
    final base = {'u': user!, 'v': '1.16.1', 'c': 'spotiguess', 'f': 'json'};
    if (_plainAuth) {
      final hex = utf8.encode(_password!).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      return {...base, 'p': 'enc:$hex'};
    }
    final salt = List.generate(12, (_) => Random.secure().nextInt(36).toRadixString(36)).join();
    final token = md5.convert(utf8.encode('$_password$salt')).toString();
    return {...base, 't': token, 's': salt};
  }

  /// Nextcloud users paste their Nextcloud address or the full API address.
  String get _apiBase {
    final u = url!;
    if (u.contains('/rest')) return u.substring(0, u.indexOf('/rest'));
    return u;
  }

  Uri _uri(String method, [Map<String, String> extra = const {}]) {
    final base = Uri.parse('$_apiBase/rest/$method');
    return base.replace(queryParameters: {..._auth(), ...extra});
  }

  Future<Map<String, dynamic>> _get(String method, [Map<String, String> extra = const {}]) async {
    final http.Response res;
    try {
      res = await http.get(_uri(method, extra)).timeout(const Duration(seconds: 30));
    } catch (e) {
      throw SubsonicException(0, 'Couldn\'t reach the server. Check the address.');
    }
    if (res.statusCode == 404) {
      throw SubsonicException(0,
          'No music server found at that address. For Nextcloud, use https://your-cloud/apps/music/subsonic');
    }
    if (res.statusCode >= 400) throw SubsonicException(0, 'Server error ${res.statusCode}');
    Map<String, dynamic> body;
    try {
      body = (jsonDecode(utf8.decode(res.bodyBytes)) as Map)['subsonic-response'] as Map<String, dynamic>;
    } catch (_) {
      throw SubsonicException(0, 'That address didn\'t answer like a music server.');
    }
    if (body['status'] != 'ok') {
      final err = (body['error'] as Map?) ?? const {};
      throw SubsonicException((err['code'] as num?)?.toInt() ?? 0,
          (err['message'] as String?) ?? 'The server refused the request.');
    }
    return body;
  }

  String streamUrl(String id) => _uri('stream', {'id': id}).toString();
  String coverUrl(String id) => _uri('getCoverArt', {'id': id, 'size': '600'}).toString();

  Future<List<PlaylistInfo>> playlists() async {
    final out = <PlaylistInfo>[
      const PlaylistInfo(id: 'sub:starred', name: 'Favourites (starred songs)'),
      const PlaylistInfo(id: 'sub:random', name: '300 random songs from your library'),
    ];
    final j = await _get('getPlaylists');
    final list = ((j['playlists'] as Map?)?['playlist'] as List?) ?? const [];
    for (final p in list) {
      final m = p as Map<String, dynamic>;
      out.add(PlaylistInfo(
        id: 'sub:pl:${m['id']}',
        name: (m['name'] as String?) ?? 'Playlist',
        trackCount: (m['songCount'] as num?)?.toInt(),
        imageUrl: m['coverArt'] != null ? coverUrl('${m['coverArt']}') : null,
      ));
    }
    return out;
  }

  Future<List<Track>> tracks(PlaylistInfo p) async {
    List songs;
    if (p.id == 'sub:starred') {
      final j = await _get('getStarred2');
      songs = ((j['starred2'] as Map?)?['song'] as List?) ?? const [];
    } else if (p.id == 'sub:random') {
      final j = await _get('getRandomSongs', {'size': '300'});
      songs = ((j['randomSongs'] as Map?)?['song'] as List?) ?? const [];
    } else {
      final j = await _get('getPlaylist', {'id': p.id.substring('sub:pl:'.length)});
      songs = ((j['playlist'] as Map?)?['entry'] as List?) ?? const [];
    }
    final out = <Track>[];
    for (final s in songs) {
      final m = s as Map<String, dynamic>;
      if (m['isVideo'] == true) continue;
      final id = '${m['id']}';
      // Newer servers list each artist separately.
      final multi = ((m['artists'] as List?) ?? const [])
          .map((a) => ((a as Map)['name'] as String?)?.trim() ?? '')
          .where((a) => a.isNotEmpty)
          .toList();
      final artists = multi.isNotEmpty ? multi : [((m['artist'] as String?) ?? 'Unknown artist').trim()];
      final year = (m['year'] as num?)?.toInt();
      out.add(Track(
        uri: 'subsonic:$id',
        mediaUrl: streamUrl(id),
        name: ((m['title'] as String?) ?? 'Untitled').trim(),
        artists: artists,
        album: ((m['album'] as String?) ?? '').trim(),
        year: year != null && year > 1000 ? '$year' : null,
        coverUrl: m['coverArt'] != null ? coverUrl('${m['coverArt']}') : null,
        isLocal: false,
        durationMs: (((m['duration'] as num?) ?? 0) * 1000).toInt(),
        position: out.length,
      ));
    }
    return out;
  }
}

class SubsonicException implements Exception {
  final int code;
  final String message;
  SubsonicException(this.code, this.message);
  @override
  String toString() => code == 40 ? 'Wrong username or password.' : message;
}
