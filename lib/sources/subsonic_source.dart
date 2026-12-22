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
    // Try the login on a separate copy, so a failed one is never kept.
    final probe = SubsonicSource()
      ..url = u
      ..user = username.trim()
      .._password = password;
    try {
      await probe._get('ping');
    } on SubsonicException catch (e) {
      // 41 = token login not supported (e.g. Nextcloud Music): use the other form.
      if (e.code != 41 && e.code != 40) rethrow;
      probe._plainAuth = true;
      await probe._get('ping');
    }
    url = probe.url;
    user = probe.user;
    _password = probe._password;
    _plainAuth = probe._plainAuth;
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
    final m = RegExp(r'^(https?://[^/]+.*?)/rest(?:/.*)?$').firstMatch(url!);
    return m?.group(1) ?? url!;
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
      const PlaylistInfo(id: 'sub:all', name: 'Whole library (every song)'),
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

  // ---- Browsing ----

  /// Stands for the songs that sit next to the top-level folders.
  static const _looseId = 'spotiguess-loose';

  /// Songs directly in the top level of the library, outside any folder.
  Future<List> _looseSongs() async {
    final j = await _get('getMusicFolders');
    final out = <dynamic>[];
    for (final f in ((j['musicFolders'] as Map?)?['musicFolder'] as List?) ?? const []) {
      final idx = await _get('getIndexes', {'musicFolderId': '${(f as Map)['id']}'});
      out.addAll(((idx['indexes'] as Map?)?['child'] as List?) ?? const []);
    }
    return out;
  }

  /// Top-level folders of the library (from the server's folder view).
  Future<List<BrowseEntry>> rootFolders() async {
    final j = await _get('getMusicFolders');
    final folders = ((j['musicFolders'] as Map?)?['musicFolder'] as List?) ?? const [];
    final out = <BrowseEntry>[];
    var loose = false;
    for (final f in folders) {
      final fid = '${(f as Map)['id']}';
      final idx = await _get('getIndexes', {'musicFolderId': fid});
      final indexes = (idx['indexes'] as Map?) ?? const {};
      if (((indexes['child'] as List?) ?? const []).isNotEmpty) loose = true;
      for (final group in (indexes['index'] as List?) ?? const []) {
        for (final a in ((group as Map)['artist'] as List?) ?? const []) {
          final m = a as Map;
          out.add(BrowseEntry(id: '${m['id']}', name: '${m['name'] ?? '?'}', isFolder: true));
        }
      }
    }
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (loose) out.add(const BrowseEntry(id: _looseId, name: 'Songs not in a folder', isFolder: true));
    return out;
  }

  /// Sub-folders of a folder, plus how many songs sit directly in it.
  Future<({List<BrowseEntry> folders, int songs})> listFolder(String id) async {
    if (id == _looseId) return (folders: <BrowseEntry>[], songs: (await _looseSongs()).length);
    final j = await _get('getMusicDirectory', {'id': id});
    final children = ((j['directory'] as Map?)?['child'] as List?) ?? const [];
    final folders = <BrowseEntry>[];
    var songs = 0;
    for (final c in children) {
      final m = c as Map;
      if (m['isDir'] == true) {
        folders.add(BrowseEntry(
            id: '${m['id']}', name: '${m['title'] ?? m['album'] ?? '?'}', isFolder: true,
            coverUrl: m['coverArt'] != null ? coverUrl('${m['coverArt']}') : null));
      } else if (m['isVideo'] != true) {
        songs++;
      }
    }
    return (folders: folders, songs: songs);
  }

  Future<List<BrowseEntry>> artists() async {
    final j = await _get('getArtists');
    final out = <BrowseEntry>[];
    for (final group in ((j['artists'] as Map?)?['index'] as List?) ?? const []) {
      for (final a in ((group as Map)['artist'] as List?) ?? const []) {
        final m = a as Map;
        out.add(BrowseEntry(
          id: '${m['id']}',
          name: '${m['name'] ?? '?'}',
          isFolder: false,
          count: (m['albumCount'] as num?)?.toInt(),
          coverUrl: m['coverArt'] != null ? coverUrl('${m['coverArt']}') : null,
        ));
      }
    }
    return out;
  }

  // ---- Loading songs ----

  /// Albums or folders that couldn't be loaded the last time.
  int lastFailed = 0;

  /// Loads several things at once. One that keeps failing is left out and
  /// counted in [lastFailed]; if all of them fail, so does this.
  Future<List<Map<String, dynamic>>> _getAll(String method, List<String> ids) async {
    Object? error;
    Future<Map<String, dynamic>?> one(String id) async {
      try {
        return await _get(method, {'id': id});
      } catch (_) {
        try {
          return await _get(method, {'id': id});
        } catch (e) {
          error = e;
          return null;
        }
      }
    }

    final res = (await Future.wait(ids.map(one))).nonNulls.toList();
    if (error != null && res.isEmpty) throw error!;
    lastFailed += ids.length - res.length;
    return res;
  }

  Future<List<Track>> tracks(PlaylistInfo p, {void Function(int, int)? onProgress}) async {
    lastFailed = 0;
    List songs;
    if (p.id == 'sub:all') {
      songs = await _wholeLibrary(onProgress);
    } else if (p.id.startsWith('sub:dir:')) {
      songs = await _folderSongs(p.id.substring('sub:dir:'.length), onProgress);
    } else if (p.id.startsWith('sub:artist:')) {
      final j = await _get('getArtist', {'id': p.id.substring('sub:artist:'.length)});
      final albums = ((j['artist'] as Map?)?['album'] as List?) ?? const [];
      songs = await _albumsSongs(albums.map((a) => '${(a as Map)['id']}').toList(), onProgress);
    } else if (p.id == 'sub:starred') {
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
    final seen = <String>{};
    for (final s in songs) {
      final m = s as Map<String, dynamic>;
      if (m['isVideo'] == true || m['isDir'] == true) continue;
      if (!seen.add('${m['id']}')) continue;
      out.add(_toTrack(m, out.length));
    }
    return out;
  }

  /// Every album in the library (500 at a time), then each album's songs.
  Future<List> _wholeLibrary(void Function(int, int)? onProgress) async {
    final ids = <String>[];
    for (var offset = 0;; offset += 500) {
      final j = await _get('getAlbumList2',
          {'type': 'alphabeticalByName', 'size': '500', 'offset': '$offset'});
      final page = ((j['albumList2'] as Map?)?['album'] as List?) ?? const [];
      ids.addAll(page.map((a) => '${(a as Map)['id']}'));
      if (page.length < 500) break;
    }
    return _albumsSongs(ids, onProgress);
  }

  Future<List> _albumsSongs(List<String> albumIds, void Function(int, int)? onProgress) async {
    final out = <dynamic>[];
    var done = 0;
    onProgress?.call(0, albumIds.length);
    const parallel = 6;
    for (var i = 0; i < albumIds.length; i += parallel) {
      final batch = albumIds.skip(i).take(parallel);
      final res = await _getAll('getAlbum', batch.toList());
      for (final j in res) {
        out.addAll(((j['album'] as Map?)?['song'] as List?) ?? const []);
      }
      done += batch.length;
      onProgress?.call(done, albumIds.length);
    }
    return out;
  }

  /// All songs in a folder and its sub-folders.
  Future<List> _folderSongs(String rootId, void Function(int, int)? onProgress) async {
    if (rootId == _looseId) return _looseSongs();
    final out = <dynamic>[];
    var queue = [rootId];
    final visited = <String>{};
    while (queue.isNotEmpty) {
      final next = <String>[];
      const parallel = 6;
      for (var i = 0; i < queue.length; i += parallel) {
        final batch = queue.skip(i).take(parallel).where(visited.add).toList();
        final res = await _getAll('getMusicDirectory', batch);
        for (final j in res) {
          for (final c in ((j['directory'] as Map?)?['child'] as List?) ?? const []) {
            final m = c as Map;
            if (m['isDir'] == true) {
              next.add('${m['id']}');
            } else {
              out.add(m);
            }
          }
        }
        onProgress?.call(out.length, 0);
      }
      queue = next;
    }
    return out;
  }

  /// A song without a title gets its file name, like music files do.
  static String _title(Map<String, dynamic> m) {
    final title = (m['title'] as String?)?.trim() ?? '';
    if (title.isNotEmpty) return title;
    final file = ((m['path'] as String?) ?? '').split('/').last.replaceFirst(RegExp(r'\.\w+$'), '').trim();
    return file.isEmpty ? 'Untitled' : file;
  }

  Track _toTrack(Map<String, dynamic> m, int position) {
    final id = '${m['id']}';
    // Newer servers list each artist separately.
    final multi = ((m['artists'] as List?) ?? const [])
        .map((a) => ((a as Map)['name'] as String?)?.trim() ?? '')
        .where((a) => a.isNotEmpty)
        .toList();
    final single = (m['artist'] as String?)?.trim();
    final artists = multi.isNotEmpty
        ? multi
        : [if (single != null && single.isNotEmpty) single else Track.unknownArtist];
    final year = (m['year'] as num?)?.toInt();
    return Track(
      uri: 'subsonic:$id',
      mediaUrl: streamUrl(id),
      name: _title(m),
      artists: artists,
      album: ((m['album'] as String?) ?? '').trim(),
      year: year != null && year > 1000 ? '$year' : null,
      coverUrl: m['coverArt'] != null ? coverUrl('${m['coverArt']}') : null,
      isLocal: false,
      durationMs: (((m['duration'] as num?) ?? 0) * 1000).toInt(),
      position: position,
    );
  }
}

/// A folder or artist when browsing the server.
class BrowseEntry {
  final String id;
  final String name;
  final bool isFolder;
  final int? count;
  final String? coverUrl;
  const BrowseEntry({required this.id, required this.name, required this.isFolder, this.count, this.coverUrl});
}

class SubsonicException implements Exception {
  final int code;
  final String message;
  SubsonicException(this.code, this.message);
  @override
  String toString() => code == 40 ? 'Wrong username or password.' : message;
}
