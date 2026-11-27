import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spotiguess/game.dart';
import 'package:spotiguess/history.dart';
import 'package:spotiguess/models.dart';

void main() {
  test('saves games and detects a new best per playlist', () async {
    SharedPreferences.setMockInitialValues({});
    Track t(String n) => Track(uri: n, name: n, artists: const ['A'], album: 'B', year: null,
        coverUrl: null, isLocal: false, durationMs: 0, position: 0);
    GameRecord play(int correct) {
      final g = GameSession(playlist: PlaylistInfo.liked, tracks: [t('x')], advanced: false);
      if (correct > 0) g.guess(Field.song, 'x');
      if (correct > 1) g.guess(Field.artist, 'A');
      return GameRecord.fromSession(g);
    }
    expect(await GameHistory.add(play(1)), false); // first game is not a "new best"
    expect(await GameHistory.add(play(0)), false);
    expect(await GameHistory.add(play(2)), true);
    final all = await GameHistory.load();
    expect(all.length, 3);
    expect(all.first.points, 2);
    expect(GameHistory.bestFor(all, 'liked')!.points, 2);
  });

  test('unplayable songs are left out of the game', () {
    final ok = Track.fromJson({'name': 'a', 'uri': 'u1', 'is_playable': true}, 0)!;
    final no = Track.fromJson({'name': 'b', 'uri': 'u2', 'is_playable': false}, 1)!;
    final local = Track.fromJson({'name': 'c', 'uri': 'u3', 'is_local': true, 'is_playable': false}, 2)!;
    final g = GameSession(playlist: PlaylistInfo.liked, tracks: [ok, no, local], advanced: false);
    expect(g.order.map((t) => t.name).toSet(), {'a', 'c'});
  });
}
