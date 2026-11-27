import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spotiguess/models.dart';
import 'package:spotiguess/sources/files_source.dart';
import 'package:spotiguess/sources/subsonic_source.dart';

void main() {
  test('music files: finds audio files in subfolders and reads their tags', () {
    final dir = '${Directory.current.path}/test/fixtures/music';
    final paths = listMusicFiles([dir]);
    expect(paths.length, 3); // notes.txt is ignored
    final tmp = Directory.systemTemp.createTempSync('covers');
    final tags = readTagsForPaths(paths, tmp.path);
    final byTitle = {for (final t in tags) t['title']: t};
    final one = byTitle['Paper Moon']!;
    expect(one['artists'], ['Lena Ray', 'Guest Star']);
    expect(one['album'], 'Glass Houses');
    expect(one['year'], '2019');
    expect(one['cover'], startsWith('file://'));
    final two = byTitle['Midnight Train']!;
    expect(two['artists'], ['The Night Owls']);
    expect(two['year'], '2014');
    expect(two['cover'], isNull);
    // No tags: the file name becomes the song name.
    final none = byTitle['No Tags Song']!;
    expect(none['artists'], ['Unknown artist']);
  });

  test('splitArtists keeps names with commas together', () {
    expect(splitArtists('Earth, Wind & Fire'), ['Earth, Wind & Fire']);
    expect(splitArtists('A; B / C'), ['A', 'B', 'C']);
  });

  group('music server (Subsonic)', () {
    late HttpServer server;
    final seen = <Map<String, String>>[];

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      seen.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) {
        final q = req.uri.queryParameters;
        seen.add(q);
        Map<String, dynamic> body;
        // Like Nextcloud Music: token login is refused, plain password works.
        if (q.containsKey('t')) {
          body = {'status': 'failed', 'error': {'code': 41, 'message': 'Token auth not supported'}};
        } else if (q['p'] != 'enc:${utf8.encode('pw').map((b) => b.toRadixString(16)).join()}') {
          body = {'status': 'failed', 'error': {'code': 40, 'message': 'Wrong'}};
        } else {
          final method = req.uri.pathSegments.last;
          body = {'status': 'ok', ...switch (method) {
            'getPlaylists' => {'playlists': {'playlist': [{'id': '7', 'name': 'Road trip', 'songCount': 2}]}},
            'getAlbumList2' => {'albumList2': {'album': [{'id': 'a1'}, {'id': 'a2'}]}},
            'getAlbum' => {'album': {'song': [
                {'id': 'song-${q['id']}', 'title': 'Track ${q['id']}', 'artist': 'Band', 'album': 'Album ${q['id']}'}]}},
            'getMusicFolders' => {'musicFolders': {'musicFolder': [{'id': 1, 'name': 'Music'}]}},
            'getIndexes' => {'indexes': {'index': [{'name': 'B', 'artist': [{'id': 'd1', 'name': 'Band folder'}]}]}},
            'getMusicDirectory' => q['id'] == 'd1'
                ? {'directory': {'child': [
                    {'id': 'd2', 'isDir': true, 'title': 'Album folder'},
                    {'id': 'f1', 'isDir': false, 'title': 'Loose song', 'artist': 'Band'}]}}
                : {'directory': {'child': [
                    {'id': 'f2', 'isDir': false, 'title': 'Deep song', 'album': 'LP'}]}},
            'getPlaylist' => {'playlist': {'entry': [
                {'id': 's1', 'title': 'Song One', 'artist': 'Band', 'album': 'LP', 'year': 2001, 'duration': 200, 'coverArt': 'c1'},
                {'id': 's2', 'title': 'Duet', 'artists': [{'name': 'X'}, {'name': 'Y'}], 'album': 'EP', 'duration': 180},
              ]}},
            _ => <String, dynamic>{},
          }};
        }
        req.response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'subsonic-response': body}))
          ..close();
      });
    });

    tearDown(() => server.close(force: true));

    test('falls back to the plain password form (Nextcloud) and loads a playlist', () async {
      final s = SubsonicSource();
      await s.connect('http://127.0.0.1:${server.port}/apps/music/subsonic/', 'me', 'pw');
      expect(s.isConfigured, true);
      final lists = await s.playlists();
      expect(lists.map((p) => p.name), contains('Road trip'));
      final tracks = await s.tracks(lists.firstWhere((p) => p.name == 'Road trip'));
      expect(tracks.length, 2);
      expect(tracks[0].year, '2001');
      expect(tracks[0].durationMs, 200000);
      expect(tracks[0].mediaUrl, contains('/apps/music/subsonic/rest/stream'));
      expect(tracks[0].coverUrl, contains('getCoverArt'));
      expect(tracks[1].artists, ['X', 'Y']);
      expect(tracks[1].year, isNull);
      // Settings were saved for next time.
      final again = SubsonicSource();
      await again.load();
      expect(again.isConfigured, true);
    });

    test('whole library, folders and sub-folders', () async {
      final s = SubsonicSource();
      await s.connect('http://127.0.0.1:${server.port}', 'me', 'pw');
      final lists = await s.playlists();
      expect(lists.first.id, 'sub:all');
      final all = await s.tracks(lists.first);
      expect(all.map((t) => t.name), ['Track a1', 'Track a2']);

      final roots = await s.rootFolders();
      expect(roots.single.name, 'Band folder');
      final inside = await s.listFolder('d1');
      expect(inside.folders.single.name, 'Album folder');
      expect(inside.songs, 1);
      final folderSongs = await s.tracks(const PlaylistInfo(id: 'sub:dir:d1', name: 'Band folder'));
      expect(folderSongs.map((t) => t.name).toSet(), {'Loose song', 'Deep song'});
      // A song without an artist is marked unknown (so it's grayed out in the game).
      expect(folderSongs.firstWhere((t) => t.name == 'Deep song').hasArtist, false);
    });

    test('wrong password gives a clear message', () async {
      final s = SubsonicSource();
      await expectLater(
        s.connect('http://127.0.0.1:${server.port}', 'me', 'nope'),
        throwsA(predicate((e) => e.toString() == 'Wrong username or password.')),
      );
    });
  });

  test('cached tracks keep the media address', () {
    const t = Track(uri: 'file:/a.mp3', name: 'a', artists: ['b'], album: '', year: null,
        coverUrl: null, isLocal: false, durationMs: 1, position: 0, mediaUrl: '/a.mp3');
    expect(Track.fromCache(t.toCache()).mediaUrl, '/a.mp3');
  });
}
