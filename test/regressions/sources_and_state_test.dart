import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spotiguess/app_state.dart';
import 'package:spotiguess/game.dart';
import 'package:spotiguess/history.dart';
import 'package:spotiguess/language.dart';
import 'package:spotiguess/models.dart';
import 'package:spotiguess/services/spotify_auth.dart';
import 'package:spotiguess/sources/files_source.dart';
import 'package:spotiguess/sources/musicbrainz.dart';
import 'package:spotiguess/sources/subsonic_source.dart';

http.Response js(Object o, [int c = 200]) => http.Response(jsonEncode(o), c, headers: {'content-type': 'application/json; charset=utf-8'});
http.Response sub(Map o) => js({'subsonic-response': {'status': 'ok', ...o}});
GameRecord rec(String id, int pts) => GameRecord(date: DateTime(2026), playlistId: id, playlistName: id, points: pts, maxPoints: 100, songs: 1, perfect: 0, hints: 0, giveUps: 0, penalties: 0, advanced: false, hardcore: false, superHard: false);
int farFuture() => DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch;
Map<String, Object> login({bool expired = false}) => {'client_id': 'c' * 32, 'access_token': 'a', 'refresh_token': 'r1', 'expires_at': expired ? 1000 : farFuture()};

http.Response spotify(http.Request r) => switch (r.url.path) {
  '/v1/me' => js({'display_name': 'x'}),
  '/v1/me/playlists' => js({'items': [{'id': 'p1', 'name': 'Mix', 'snapshot_id': 's'}], 'next': null}),
  '/v1/me/player/devices' => js({'devices': []}),
  _ => js({}),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('files source + spotify login: playlists load at startup', () async {
    SharedPreferences.setMockInitialValues({...login(), 'source': 'files', 'music_folders': ['/m/one', '/m/two']});
    await http.runWithClient(() async {
      final s = AppState();
      await s.init();
      expect(s.sourceReady, true);
      expect(s.playlists, isNotEmpty);
    }, () => MockClient((r) async => spotify(r)));
  });
  test('control: files source without spotify login', () async {
    SharedPreferences.setMockInitialValues({'source': 'files', 'music_folders': ['/m/one']});
    final s = AppState();
    await s.init();
    expect(s.playlists, isNotEmpty);
  });
  test('disconnecting server keeps spotify playlists', () async {
    SharedPreferences.setMockInitialValues({...login(), 'subsonic_url': 'http://x', 'subsonic_user': 'u', 'subsonic_pass': 'p'});
    await http.runWithClient(() async {
      final s = AppState();
      await s.init();
      expect(s.playlists.length, 1, reason: 'precondition');
      await s.disconnectServer();
      expect(s.playlists.length, 1);
    }, () => MockClient((r) async => spotify(r)));
  });
  test('late spotify error does not show on Files', () async {
    SharedPreferences.setMockInitialValues({...login(), 'music_folders': ['/m/one']});
    final gate = Completer<void>();
    await http.runWithClient(() async {
      final s = AppState();
      final i = s.init();
      while (!s.loadingPlaylists) { await Future.delayed(const Duration(milliseconds: 5)); }
      await s.setSource(SourceKind.files);
      gate.complete();
      await i;
      expect(s.playlistsError, isNull);
    }, () => MockClient((r) async {
      if (r.url.path == '/v1/me/playlists') { await gate.future; return js({'error': {'message': 'boom'}}, 500); }
      return spotify(r);
    }));
  });
  test('temporary 503 on token refresh keeps login', () async {
    SharedPreferences.setMockInitialValues(login(expired: true));
    await http.runWithClient(() async {
      final a = SpotifyAuth();
      await a.load();
      try { await a.accessToken(); } catch (_) {}
      expect(a.isLoggedIn, true);
    }, () => MockClient((r) async => http.Response('down', 503)));
  });
  test('parallel calls with expired token refresh once', () async {
    SharedPreferences.setMockInitialValues(login(expired: true));
    var n = 0; var valid = 'r1';
    await http.runWithClient(() async {
      final a = SpotifyAuth();
      await a.load();
      await Future.wait([for (var i = 0; i < 2; i++) a.accessToken().then((_) => 'ok', onError: (e) => '$e')]);
      expect(n, 1);
      expect(a.isLoggedIn, true);
    }, () => MockClient((r) async {
      n++;
      await Future.delayed(const Duration(milliseconds: 5));
      if (r.bodyFields['refresh_token'] != valid) return js({'error': 'invalid_grant'}, 400);
      valid = 'r${n + 1}';
      return js({'access_token': 'new', 'refresh_token': valid, 'expires_in': 3600});
    }));
  });
  test('auto device choice avoids restricted devices', () async {
    SharedPreferences.setMockInitialValues(login());
    await http.runWithClient(() async {
      final s = AppState();
      await s.auth.load();
      await s.loadDevices();
      expect(s.selectedDevice?.name, 'Phone');
    }, () => MockClient((r) async => js({'devices': [
      {'id': 'tv', 'name': 'TV', 'type': 'TV', 'is_restricted': true}, {'id': 'ph', 'name': 'Phone', 'type': 'Smartphone'}]})));
  });

  test('failed server login does not count as connected', () async {
    await http.runWithClient(() async {
      final s = SubsonicSource();
      try { await s.connect('http://nope.example', 'me', 'bad'); } catch (_) {}
      expect(s.isConfigured, false);
    }, () => MockClient((r) async => throw const SocketException('x')));
  });
  test('server on a host starting with rest', () async {
    final hosts = <String>[];
    await http.runWithClient(() async {
      final s = SubsonicSource();
      try { await s.connect('https://rest.example.com', 'me', 'p'); } catch (_) {}
      expect(hosts, ['rest.example.com']);
    }, () => MockClient((r) async { hosts.add(r.url.host); return sub({}); }));
  });
  test('one broken album does not kill the library', () async {
    await http.runWithClient(() async {
      final s = SubsonicSource();
      await s.connect('http://h', 'me', 'p');
      final t = await s.tracks(const PlaylistInfo(id: 'sub:all', name: ''));
      expect(t.length, 2);
    }, () => MockClient((r) async => switch (r.url.pathSegments.last) {
      'getAlbumList2' => sub({'albumList2': {'album': [{'id': '1'}, {'id': '2'}, {'id': '3'}]}}),
      'getAlbum' => r.url.queryParameters['id'] == '2' ? http.Response('', 500) : sub({'album': {'song': [{'id': 's${r.url.queryParameters['id']}', 'title': 't'}]}}),
      _ => sub({}),
    }));
  });
  test('loose songs in the root are reachable in Browse folders', () async {
    await http.runWithClient(() async {
      final s = SubsonicSource();
      await s.connect('http://h', 'me', 'p');
      expect(await s.rootFolders(), isNotEmpty);
    }, () => MockClient((r) async => switch (r.url.pathSegments.last) {
      'getMusicFolders' => sub({'musicFolders': {'musicFolder': [{'id': 1}]}}),
      'getIndexes' => sub({'indexes': {'child': [{'id': 's', 'title': 'loose', 'isDir': false}]}}),
      _ => sub({}),
    }));
  });
  test('blank title from server is answerable', () async {
    await http.runWithClient(() async {
      final s = SubsonicSource();
      await s.connect('http://h', 'me', 'p');
      final t = await s.tracks(const PlaylistInfo(id: 'sub:starred', name: ''));
      expect(GuessLibrary.fromTracks(t).songs, isNotEmpty);
    }, () => MockClient((r) async => r.url.pathSegments.last == 'getStarred2' ? sub({'starred2': {'song': [{'id': 's', 'title': ' '}]}}) : sub({})));
  });

  test('file names with real numbers keep them', () {
    expect(parseFileName('50 Cent - In Da Club').artist, '50 Cent');
  });
  test('overlapping folders do not duplicate songs', () {
    final d = Directory.systemTemp.createTempSync('m');
    Directory('${d.path}/sub').createSync();
    File('${d.path}/sub/a.mp3').writeAsStringSync('');
    expect(listMusicFiles([d.path, '${d.path}/sub']).length, 1);
  });
  test('videos are not music', () {
    final d = Directory.systemTemp.createTempSync('m');
    for (final n in ['VID_1.mp4', 'clip.mov', 'film.mkv', 'a.mp3']) { File('${d.path}/$n').writeAsStringSync(''); }
    final l = listMusicFiles([d.path]);
    expect(l.length, 1);
  });
  test('MusicBrainz busy (503) is not a "not found" answer', () async {
    final mb = MusicBrainz(client: MockClient((r) async => http.Response('busy', 503)), gap: Duration.zero);
    await expectLater(mb.lookup('a', 'b'), throwsA(anything));
  });
  test('emoji titles are not Arabic', () {
    expect(detectScripts('I ❤️ You'), isEmpty);
  });
  test('best score survives 300 more games', () async {
    await GameHistory.add(rec('fav', 90));
    for (var i = 0; i < 300; i++) { await GameHistory.add(rec('other', 1)); }
    await GameHistory.add(rec('fav', 5));
    expect(GameHistory.bestFor(await GameHistory.load(), 'fav')!.points, 90);
  });
  test('one unreadable record does not wipe the history', () async {
    final good = rec('x', 9).toJson();
    SharedPreferences.setMockInitialValues({'history': jsonEncode([good, {'d': 1}, good])});
    await GameHistory.add(rec('x', 1));
    expect((await GameHistory.load()).length, 3);
  });
  test('random fuzz: game rules never break', () {
    // invariants over many random games
    final names = ['', ' ', 'A', 'a ', '❤️', '東京', 'x' * 500, "Don't", '???'];
    var games = 0;
    for (var seed = 0; seed < 2000; seed++) {
      int r(int n) => (seed * 7919 + (games++) * 104729 + (games * games) % 1000003) % n;
      final ts = [for (var i = 0; i < 1 + r(5); i++) Track(uri: 'u$i', name: names[2 + r(7)], artists: [if (r(4) > 0) names[r(9)]], album: names[r(9)], year: r(2) == 0 ? null : '${1990 + r(30)}', coverUrl: null, isLocal: false, durationMs: 1, position: i)];
      final lib = GuessLibrary.fromTracks(ts);
      final hc = r(2) == 0 ? null : HardcoreRules(maxWrongGuesses: 1 + r(3), listenCap: const Duration(minutes: 1), superHard: r(2) == 0);
      final g = GameSession(playlist: PlaylistInfo.liked, tracks: ts, advanced: r(2) == 0, hardcore: hc);
      for (var k = 0; k < 60; k++) {
        final f = Field.values[r(4)];
        if (!(f == Field.year && !g.current.askYear)) {
          final o = [lib.songs, lib.artists, lib.albums, lib.years][f.index];
          if (o.isNotEmpty) g.guess(f, o[r(o.length)]);
        }
        if (r(15) == 0) g.giveUp();
        if (g.current.penalty) g.current.penaltyDone = true;
        final c = g.current;
        if (c.points > c.maxPoints || c.points < 0) fail('points $seed');
        if (c.perfect && c.points != c.maxPoints) fail('perfect $seed');
        if (hc != null && c.finished && !g.canMoveOn) fail('stuck $seed');
        // every asked question must be answerable from the lists
        if (c.askArtist && !c.track.artists.any((a) => lib.artists.any((x) => x.toLowerCase() == a.trim().toLowerCase()))) fail('artist missing $seed');
        if (c.askAlbum && !lib.albums.any((x) => x.toLowerCase() == c.track.album.trim().toLowerCase())) fail('album missing $seed');
        if (g.canMoveOn && r(3) == 0) g.next();
      }
    }
  });
  test('numbers are dropped when the folder numbers its tracks', () {
    final d = Directory.systemTemp.createTempSync('m');
    for (final n in ['01 First', '12 Twelfth']) {
      File('${d.path}/$n.mp3').writeAsStringSync('');
    }
    final titles = readTagsForPaths(listMusicFiles([d.path]), d.path).map((t) => t['title']);
    expect(titles, ['First', 'Twelfth']);
    expect(parseFileName('99 Problems').title, '99 Problems');
    expect(parseFileName('12. Title').title, 'Title');
  });
  test('a busy MusicBrainz is asked again next time, "not found" is not', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (c) async => Directory.systemTemp.path);
    final d = Directory.systemTemp.createTempSync('m');
    File('${d.path}/Foo.mp3').writeAsStringSync('');
    var status = 503, calls = 0;
    final src = FilesSource()
      ..musicBrainz = MusicBrainz(gap: Duration.zero, client: MockClient((r) async {
        calls++;
        return http.Response('{"recordings": []}', status);
      }));
    final p = PlaylistInfo(id: 'files:${d.path}', name: 'x');
    await src.tracks(p);
    expect(calls, 2); // one retry
    status = 200;
    await src.tracks(p);
    expect(calls, 3);
    await src.tracks(p);
    expect(calls, 3); // remembered as not found
  });
  test('albums that fail are counted and mentioned', () async {
    await http.runWithClient(() async {
      final s = AppState()..source = SourceKind.server;
      await s.server.connect('http://h', 'me', 'p');
      await s.selectPlaylist(const PlaylistInfo(id: 'sub:all', name: ''));
      expect(s.tracks.length, 1);
      expect(s.tracksNote, contains('1 album'));
    }, () => MockClient((r) async => switch (r.url.pathSegments.last) {
      'getAlbumList2' => sub({'albumList2': {'album': [{'id': '1'}, {'id': '2'}]}}),
      'getAlbum' => r.url.queryParameters['id'] == '2' ? http.Response('', 500) : sub({'album': {'song': [{'id': 's', 'title': 't'}]}}),
      _ => sub({}),
    }));
  });
  test('an invalid login does log you out', () async {
    SharedPreferences.setMockInitialValues(login(expired: true));
    await http.runWithClient(() async {
      final a = SpotifyAuth();
      await a.load();
      await expectLater(a.accessToken(), throwsA(anything));
      expect(a.isLoggedIn, false);
    }, () => MockClient((r) async => js({'error': 'invalid_grant'}, 400)));
  });
}
