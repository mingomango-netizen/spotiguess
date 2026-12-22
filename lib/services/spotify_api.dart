import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models.dart';
import 'spotify_auth.dart';

class SpotifyApiException implements Exception {
  final int status;
  final String message;
  SpotifyApiException(this.status, this.message);
  @override
  String toString() => message;
}

/// Thin wrapper around the Spotify Web API.
class SpotifyApi {
  final SpotifyAuth auth;
  SpotifyApi(this.auth);

  static const _host = 'api.spotify.com';

  Future<dynamic> _send(String method, String path,
      {Map<String, String>? query, Object? body, int attempt = 0}) async {
    final token = await auth.accessToken();
    final uri = path.startsWith('https://')
        ? Uri.parse(path)
        : Uri.https(_host, '/v1$path', query);
    final headers = {
      'Authorization': 'Bearer $token',
      if (body != null) 'Content-Type': 'application/json',
    };
    final encoded = body == null ? null : jsonEncode(body);
    final http.Response res;
    try {
      res = await switch (method) {
        'PUT' => http.put(uri, headers: headers, body: encoded),
        'POST' => http.post(uri, headers: headers, body: encoded),
        _ => http.get(uri, headers: headers),
      }.timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw SpotifyApiException(0, 'Spotify didn\'t answer. Check your connection.');
    }
    if (res.statusCode == 429 && attempt < 3) {
      final wait = int.tryParse(res.headers['retry-after'] ?? '') ?? 2;
      await Future.delayed(Duration(seconds: wait.clamp(1, 10)));
      return _send(method, path, query: query, body: body, attempt: attempt + 1);
    }
    if (res.statusCode >= 400) {
      String msg = 'Spotify error ${res.statusCode}';
      try {
        final e = (jsonDecode(res.body) as Map)['error'];
        if (e is Map && e['message'] != null) msg = '${e['message']} (${res.statusCode})';
      } catch (_) {}
      throw SpotifyApiException(res.statusCode, msg);
    }
    if (res.body.isEmpty) return null;
    try {
      return jsonDecode(res.body);
    } catch (_) {
      return null;
    }
  }

  Future<String> displayName() async {
    final j = await _send('GET', '/me') as Map<String, dynamic>;
    return (j['display_name'] as String?) ?? (j['id'] as String? ?? 'you');
  }

  Future<List<PlaylistInfo>> playlists() async {
    final out = <PlaylistInfo>[];
    String? next = 'first';
    while (next != null) {
      final j = (next == 'first'
          ? await _send('GET', '/me/playlists', query: {'limit': '50'})
          : await _send('GET', next)) as Map<String, dynamic>;
      for (final p in (j['items'] as List? ?? const [])) {
        if (p == null) continue;
        final m = p as Map<String, dynamic>;
        final images = (m['images'] as List?) ?? const [];
        final count = (m['items'] as Map?)?['total'] ?? (m['tracks'] as Map?)?['total'];
        out.add(PlaylistInfo(
          id: m['id'] as String,
          name: (m['name'] as String?) ?? 'Untitled',
          trackCount: (count as num?)?.toInt(),
          imageUrl: images.isNotEmpty ? (images.first as Map)['url'] as String? : null,
          snapshotId: m['snapshot_id'] as String?,
        ));
      }
      next = j['next'] as String?;
    }
    return out;
  }

  /// A cheap fingerprint of Liked Songs (count + newest addition), so a
  /// cached copy can be reused when nothing changed.
  Future<String> likedFingerprint() async {
    final j = await _send('GET', '/me/tracks', query: {'limit': '1', 'market': 'from_token'})
        as Map<String, dynamic>;
    final items = (j['items'] as List?) ?? const [];
    final first = items.isEmpty ? null : (items.first as Map)['added_at'];
    return '${j['total']}|$first';
  }

  /// All songs in a playlist (or Liked Songs), local files included.
  ///
  /// Fast path: fetch the first page to learn the total, then download the
  /// remaining pages several at a time instead of one after another.
  /// `market=from_token` drops the long per-country lists from each song,
  /// which makes every page much smaller.
  Future<List<Track>> tracks(PlaylistInfo p, {void Function(int done, int total)? onProgress}) async {
    String path;
    int pageSize;
    if (p.isLiked) {
      path = '/me/tracks';
      pageSize = 50;
    } else {
      path = '/playlists/${p.id}/items';
      pageSize = 50;
    }
    Future<Map<String, dynamic>> page(int offset) async => await _send('GET', path, query: {
          'limit': '$pageSize',
          'offset': '$offset',
          'market': 'from_token',
        }) as Map<String, dynamic>;

    Map<String, dynamic> first;
    try {
      first = await page(0);
    } on SpotifyApiException catch (e) {
      if (p.isLiked || e.status != 404) rethrow;
      path = '/playlists/${p.id}/tracks'; // older endpoint name
      first = await page(0);
    }
    final total = (first['total'] as num?)?.toInt() ?? 0;
    final pages = <int, List>{0: (first['items'] as List?) ?? const []};
    onProgress?.call(pages[0]!.length, total);

    final offsets = [for (var o = pageSize; o < total; o += pageSize) o];
    const parallel = 6;
    var done = pages[0]!.length;
    for (var i = 0; i < offsets.length; i += parallel) {
      final batch = offsets.skip(i).take(parallel).toList();
      final results = await Future.wait(batch.map(page));
      for (var k = 0; k < batch.length; k++) {
        final items = (results[k]['items'] as List?) ?? const [];
        pages[batch[k]] = items;
        done += items.length;
      }
      onProgress?.call(done, total);
    }

    final out = <Track>[];
    for (final offset in pages.keys.toList()..sort()) {
      final items = pages[offset]!;
      for (var k = 0; k < items.length; k++) {
        final m = items[k] as Map<String, dynamic>?;
        final t = (m?['item'] ?? m?['track']) as Map<String, dynamic>?;
        final track = Track.fromJson(t, offset + k);
        if (track != null) out.add(track);
      }
    }
    return out;
  }

  Future<List<SpotifyDevice>> devices() async {
    final j = await _send('GET', '/me/player/devices') as Map<String, dynamic>;
    return (j['devices'] as List? ?? const [])
        .map((d) => SpotifyDevice.fromJson(d as Map<String, dynamic>))
        .where((d) => d.id.isNotEmpty)
        .toList();
  }

  /// Plays one song on the chosen device. Songs from a playlist play inside
  /// the playlist, which is what lets your local files play too.
  Future<void> play(Track t, PlaylistInfo from, String? deviceId) async {
    final Map<String, Object> body;
    if (from.isLiked) {
      body = {'uris': [t.uri]};
    } else {
      body = {
        'context_uri': from.contextUri,
        'offset': t.isLocal ? {'position': t.position} : {'uri': t.uri},
      };
    }
    await _send('PUT', '/me/player/play',
        query: deviceId == null ? null : {'device_id': deviceId}, body: body);
  }

  Future<void> pause(String? deviceId) async {
    await _send('PUT', '/me/player/pause',
        query: deviceId == null ? null : {'device_id': deviceId});
  }

  Map<String, String>? _dev(String? deviceId, [Map<String, String>? extra]) {
    final q = <String, String>{...?extra, if (deviceId != null) 'device_id': deviceId};
    return q.isEmpty ? null : q;
  }

  /// Continue playing whatever is paused.
  Future<void> resume(String? deviceId) => _send('PUT', '/me/player/play', query: _dev(deviceId));

  /// Jump back to the start of the song.
  Future<void> restart(String? deviceId) =>
      _send('PUT', '/me/player/seek', query: _dev(deviceId, {'position_ms': '0'}));

  /// 'track' loops the current song so Spotify doesn't move on by itself.
  Future<void> setRepeat(String state, String? deviceId) =>
      _send('PUT', '/me/player/repeat', query: _dev(deviceId, {'state': state}));

  /// What's playing right now (null if nothing is).
  Future<PlaybackState?> playback() async {
    final j = await _send('GET', '/me/player', query: {'market': 'from_token'});
    if (j is! Map<String, dynamic>) return null;
    final item = j['item'] as Map<String, dynamic>?;
    return PlaybackState(
      isPlaying: j['is_playing'] == true,
      progressMs: (j['progress_ms'] as num?)?.toInt() ?? 0,
      durationMs: (item?['duration_ms'] as num?)?.toInt(),
      uri: item?['uri'] as String?,
      linkedFromUri: (item?['linked_from'] as Map<String, dynamic>?)?['uri'] as String?,
      repeatState: j['repeat_state'] as String?,
    );
  }
}
