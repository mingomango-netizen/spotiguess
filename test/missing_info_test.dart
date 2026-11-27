import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:spotiguess/game.dart';
import 'package:spotiguess/models.dart';
import 'package:spotiguess/sources/files_source.dart';
import 'package:spotiguess/sources/musicbrainz.dart';

Track mk({List<String> a = const ['Artist'], String al = 'Album', String? y}) => Track(
    uri: 'file:/x.mp3', name: 'Song', artists: a, album: al, year: y,
    coverUrl: null, isLocal: false, durationMs: 0, position: 0, mediaUrl: '/x.mp3');

void main() {
  test('missing album and artist are skipped and not scored', () {
    final r = GameRound(mk(a: [Track.unknownArtist], al: ''), askYear: false);
    expect(r.askArtist, false);
    expect(r.askAlbum, false);
    expect(r.maxPoints, 1);
    expect(r.guess(Field.album, ''), GuessResult.alreadyDone);
    expect(r.guess(Field.song, 'Song'), GuessResult.correct);
    expect(r.finished, true); // nothing else to guess
    expect(r.perfect, true);
    expect(r.points, 1);
  });

  test('super hard only needs the questions that exist', () {
    final g = GameSession(
        playlist: PlaylistInfo.liked, tracks: [mk(al: '')], advanced: false,
        hardcore: const HardcoreRules(maxWrongGuesses: 1, listenCap: Duration(minutes: 1), superHard: true));
    g.guess(Field.song, 'Song');
    g.guess(Field.artist, 'Artist');
    expect(g.current.finished, true);
    expect(g.current.penalty, false);
  });

  test('unknown artist is not offered in the dropdown', () {
    final lib = GuessLibrary.fromTracks([mk(a: [Track.unknownArtist]), mk(a: ['Real'])]);
    expect(lib.artists, ['Real']);
  });

  test('file names like "03 - Artist - Title" are understood', () {
    final p = parseFileName('03 - The Band - Great Song');
    expect(p.artist, 'The Band');
    expect(p.title, 'Great Song');
    expect(parseFileName('Just A Title').artist, isNull);
  });

  test('MusicBrainz lookup takes a confident match and prefers the original album', () async {
    late Uri asked;
    final client = MockClient((req) async {
      asked = req.url;
      return http.Response(jsonEncode({
        'recordings': [
          {'score': 60, 'title': 'Song', 'artist-credit': [{'name': 'Artist'}], 'releases': []},
          {
            'score': 100,
            'title': 'Song (Remastered)',
            'first-release-date': '1999-04-02',
            'artist-credit': [{'name': 'Artist'}],
            'releases': [
              {'id': 'comp', 'title': 'Greatest Hits', 'status': 'Official', 'date': '2005',
                'release-group': {'primary-type': 'Album', 'secondary-types': ['Compilation']}},
              {'id': 'orig', 'title': 'First Album', 'status': 'Official', 'date': '1999-04-02',
                'release-group': {'primary-type': 'Album'}},
            ],
          },
        ],
      }), 200);
    });
    final mb = MusicBrainz(client: client, gap: Duration.zero);
    final info = await mb.lookup('Song', 'Artist');
    expect(asked.host, 'musicbrainz.org');
    expect(info!.album, 'First Album');
    expect(info.year, '1999');
    expect(info.coverUrl, contains('/release/orig/'));

    // File tags win; only missing parts are filled.
    final merged = mergeOnline(mk(al: '', y: null), info);
    expect(merged.album, 'First Album');
    expect(merged.year, '1999');
    expect(merged.artists, ['Artist']);
  });

  test('MusicBrainz lookup rejects a different song', () async {
    final client = MockClient((req) async => http.Response(jsonEncode({
          'recordings': [
            {'score': 95, 'title': 'Another Song', 'artist-credit': [{'name': 'Artist'}], 'releases': []}
          ]
        }), 200));
    expect(await MusicBrainz(client: client, gap: Duration.zero).lookup('Song', 'Artist'), isNull);
  });
}
