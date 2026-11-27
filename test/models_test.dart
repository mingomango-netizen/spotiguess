import 'package:flutter_test/flutter_test.dart';
import 'package:spotiguess/models.dart';

void main() {
  test('parses a normal track', () {
    final t = Track.fromJson({
      'type': 'track',
      'name': 'Song A',
      'uri': 'spotify:track:1',
      'is_local': false,
      'duration_ms': 200000,
      'artists': [{'name': 'Artist 1'}, {'name': 'Artist 2'}],
      'album': {'name': 'Album X', 'release_date': '1999-05-01', 'images': [{'url': 'http://img'}]},
    }, 0)!;
    expect(t.artists, ['Artist 1', 'Artist 2']);
    expect(t.year, '1999');
    expect(t.coverUrl, 'http://img');
  });

  test('parses a local file with no year or cover', () {
    final t = Track.fromJson({
      'name': 'My Demo',
      'uri': 'spotify:local:Me:Demos:My+Demo:180',
      'is_local': true,
      'artists': [{'name': 'Me'}],
      'album': {'name': 'Demos', 'release_date': null, 'images': []},
    }, 4)!;
    expect(t.isLocal, true);
    expect(t.year, isNull);
    expect(t.coverUrl, isNull);
    expect(t.position, 4);
  });

  test('skips podcast episodes', () {
    expect(Track.fromJson({'type': 'episode', 'name': 'x', 'uri': 'spotify:episode:1'}, 0), isNull);
  });

  test('library lists are unique, case-insensitive and sorted', () {
    Track mk(String n, List<String> a, String al, String? y) => Track(
        uri: 'u$n', name: n, artists: a, album: al, year: y,
        coverUrl: null, isLocal: false, durationMs: 0, position: 0);
    final lib = GuessLibrary.fromTracks([
      mk('b song', ['Zed', 'Amy'], 'Al', '2001'),
      mk('A song', ['amy'], 'Al', null),
      mk('B Song', ['Bob'], 'Other', '1990'),
    ]);
    expect(lib.songs, ['A song', 'b song']);
    expect(lib.artists, ['Amy', 'Bob', 'Zed']);
    expect(lib.albums, ['Al', 'Other']);
    expect(lib.years, ['1990', '2001']);
  });
}
