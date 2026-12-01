import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:spotiguess/game.dart';
import 'package:spotiguess/language.dart';
import 'package:spotiguess/models.dart';

Track mk(String n, {List<String> a = const ['Artist'], String al = 'Album', String? y = '2000'}) =>
    Track(uri: 'u$n', name: n, artists: a, album: al, year: y,
        coverUrl: null, isLocal: false, durationMs: 0, position: 0);

void main() {
  test('one point per correct field, retries allowed, wrong guesses counted', () {
    final r = GameRound(mk('Song', a: ['A', 'B']), askYear: false);
    expect(r.guess(Field.song, 'nope'), GuessResult.wrong);
    expect(r.guess(Field.song, ' song '), GuessResult.correct);
    expect(r.guess(Field.song, 'Song'), GuessResult.alreadyDone);
    expect(r.guess(Field.artist, 'b'), GuessResult.correct); // any credited artist counts
    expect(r.finished, false);
    r.guess(Field.album, 'Album');
    expect(r.points, 3);
    expect(r.wrongGuesses, 1);
    expect(r.finished, true);
    expect(r.perfect, true);
  });

  test('year: 2 points exact, 1 within 2 years, one try only', () {
    expect(YearScoring.pointsFor('2000', '2000'), 2);
    expect(YearScoring.pointsFor('2002', '2000'), 1);
    expect(YearScoring.pointsFor('1997', '2000'), 0);
    final r = GameRound(mk('S'), askYear: true);
    expect(r.guess(Field.year, '1999'), GuessResult.correct);
    expect(r.yearPoints, 1);
    expect(r.guess(Field.year, '2000'), GuessResult.alreadyDone);
    expect(r.maxPoints, 5);
  });

  test('give up keeps points earned and finishes the round', () {
    final r = GameRound(mk('S'), askYear: false);
    r.guess(Field.artist, 'Artist');
    r.giveUp();
    expect(r.finished, true);
    expect(r.points, 1);
    expect(r.guess(Field.song, 'S'), GuessResult.alreadyDone);
  });

  test('songs without a year skip the year question in advanced mode', () {
    final g = GameSession(
        playlist: PlaylistInfo.liked,
        tracks: [mk('a', y: null), mk('b')],
        advanced: true,
        random: Random(1));
    final asks = <bool>[g.current.askYear];
    g.next();
    asks.add(g.current.askYear);
    expect(asks..sort((x, y) => x ? 1 : -1), [false, true]);
    expect(g.hasNext, false);
    expect(g.next(), false);
  });

  test('session totals', () {
    final g = GameSession(playlist: PlaylistInfo.liked, tracks: [mk('a'), mk('b')], advanced: false);
    g.current.guess(Field.song, g.current.track.name);
    g.current.hintUsed = true;
    g.next();
    g.current.giveUp();
    expect(g.totalPoints, 1);
    expect(g.maxPoints, 6);
    expect(g.hintsUsed, 1);
    expect(g.giveUps, 1);
  });

  test('hardcore: running out of guesses triggers the listening penalty', () {
    final g = GameSession(
        playlist: PlaylistInfo.liked, tracks: [mk('a'), mk('b')], advanced: false,
        hardcore: const HardcoreRules(
            maxWrongGuesses: 2, listenCap: Duration(minutes: 5), superHard: true));
    g.guess(Field.song, 'wrong');
    expect(g.guessesLeft, 1);
    expect(g.current.penalty, false);
    g.guess(Field.artist, 'Artist'); // correct guesses don't use up tries
    g.guess(Field.album, 'nope');
    expect(g.current.penalty, true);
    expect(g.current.finished, true);
    expect(g.current.canMoveOn, false);
    expect(g.current.points, 1);
    g.current.penaltyDone = true;
    expect(g.current.canMoveOn, true);
  });

  test('hardcore: you cannot skip a song before answering it', () {
    HardcoreRules rules() => const HardcoreRules(maxWrongGuesses: 3, listenCap: Duration(minutes: 5));

    // One wrong guess, guesses left: Next stays locked and next() refuses.
    final g = GameSession(playlist: PlaylistInfo.liked, tracks: [mk('a'), mk('b')],
        advanced: false, hardcore: rules());
    expect(g.canMoveOn, false);
    g.guess(Field.song, 'wrong');
    expect(g.guessesLeft, 2);
    expect(g.canMoveOn, false);
    expect(() => g.next(), throwsStateError);
    expect(g.index, 0);
    // A correct answer on one field isn't enough either.
    g.guess(Field.song, g.current.track.name);
    expect(g.canMoveOn, false);
    // Answering everything unlocks Next.
    g.guess(Field.artist, 'Artist');
    g.guess(Field.album, 'Album');
    expect(g.canMoveOn, true);
    expect(g.next(), true);

    // Giving up with one right answer (no penalty) also unlocks Next.
    final s = GameSession(playlist: PlaylistInfo.liked, tracks: [mk('a'), mk('b')],
        advanced: false, hardcore: rules());
    s.guess(Field.artist, 'Artist');
    expect(s.canMoveOn, false);
    s.giveUp();
    expect(s.current.penalty, false);
    expect(s.canMoveOn, true);

    // Running out of guesses with one right answer (no penalty) unlocks it too.
    final o = GameSession(playlist: PlaylistInfo.liked, tracks: [mk('a'), mk('b')],
        advanced: false, hardcore: rules());
    o.guess(Field.artist, 'Artist');
    for (var i = 0; i < 3; i++) {
      o.guess(Field.song, 'wrong');
    }
    expect(o.current.outOfGuesses, true);
    expect(o.current.penalty, false);
    expect(o.canMoveOn, true);

    // Normal mode: skipping any time is fine.
    final n = GameSession(playlist: PlaylistInfo.liked, tracks: [mk('a'), mk('b')], advanced: false);
    expect(n.canMoveOn, true);
    expect(n.next(), true);
  });

  test('hardcore: giving up also means listening; normal mode does not', () {
    final h = GameSession(playlist: PlaylistInfo.liked, tracks: [mk('a')], advanced: false,
        hardcore: const HardcoreRules(maxWrongGuesses: 3, listenCap: Duration(minutes: 5)));
    h.giveUp();
    expect(h.current.penalty, true);
    final n = GameSession(playlist: PlaylistInfo.liked, tracks: [mk('a')], advanced: false);
    n.giveUp();
    expect(n.current.penalty, false);
    expect(n.current.canMoveOn, true);
  });

  test('hardcore: getting everything right before running out means no penalty', () {
    final g = GameSession(playlist: PlaylistInfo.liked, tracks: [mk('a')], advanced: false,
        hardcore: const HardcoreRules(maxWrongGuesses: 1, listenCap: Duration(minutes: 5)));
    g.guess(Field.song, 'a');
    g.guess(Field.artist, 'Artist');
    g.guess(Field.album, 'Album');
    expect(g.current.penalty, false);
    expect(g.current.canMoveOn, true);
  });

  test('hardcore (not super hard): one right answer is enough to avoid the penalty', () {
    HardcoreRules rules() => const HardcoreRules(maxWrongGuesses: 1, listenCap: Duration(minutes: 5));
    final a = GameSession(playlist: PlaylistInfo.liked, tracks: [mk('a')], advanced: false, hardcore: rules());
    a.guess(Field.artist, 'Artist');
    a.guess(Field.song, 'wrong');
    expect(a.current.outOfGuesses, true);
    expect(a.current.finished, true);
    expect(a.current.penalty, false);
    expect(a.current.canMoveOn, true);

    final b = GameSession(playlist: PlaylistInfo.liked, tracks: [mk('a')], advanced: false, hardcore: rules());
    b.guess(Field.song, 'wrong');
    expect(b.current.penalty, true);

    final c = GameSession(playlist: PlaylistInfo.liked, tracks: [mk('a')], advanced: false, hardcore: rules());
    c.guess(Field.album, 'Album');
    c.giveUp();
    expect(c.current.penalty, false);
  });

  test('detects writing systems', () {
    expect(detectScripts('さくら'), {Script.japanese});
    expect(detectScripts('東京'), {Script.han});
    expect(detectScripts('사랑'), {Script.korean});
    expect(detectScripts('Кино'), {Script.cyrillic});
    expect(detectScripts('Hello world'), isEmpty);
  });

  test('excluded language: song is played but not scored, and never penalised', () {
    final g = GameSession(playlist: PlaylistInfo.liked, tracks: [mk('夜に駆ける', a: ['YOASOBI'])],
        advanced: true, excludedScripts: {Script.japanese, Script.han},
        hardcore: const HardcoreRules(maxWrongGuesses: 1, listenCap: Duration(minutes: 5)));
    final r = g.current;
    expect(r.excluded, true);
    expect(r.maxPoints, 0);
    expect(r.askYear, false);
    expect(g.guess(Field.song, 'wrong'), GuessResult.alreadyDone);
    g.giveUp();
    expect(r.penalty, false);
    expect(r.canMoveOn, true);
    expect(g.canMoveOn, true); // unscored songs can always be skipped
    expect(g.unscored, 1);
    expect(g.giveUps, 0);
  });

  test('excluded language can skip those songs completely', () {
    final tracks = [mk('さくら'), mk('Plain')];
    final g = GameSession(playlist: PlaylistInfo.liked, tracks: tracks, advanced: false,
        excludedScripts: {Script.japanese}, skipExcluded: true);
    expect(g.order.map((t) => t.name), ['Plain']);
    expect(g.current.excluded, false);
  });
}
