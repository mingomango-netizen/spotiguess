import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide Fake;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spotiguess/app_state.dart';
import 'package:spotiguess/game.dart';
import 'package:spotiguess/models.dart';
import 'package:spotiguess/screens/game_screen.dart';
import 'package:spotiguess/screens/guess_field.dart';
import 'package:spotiguess/sources/players.dart';

class Fake implements GamePlayer {
  final log = <String>[];
  Object? pauseError;
  Future<void> Function(Track)? onPlay;
  PlaybackState? st;
  String? uri;
  int ms = 1000;
  bool playing = true;
  bool loop = false;
  bool broken = false;
  @override String get hint => 'hint';
  @override Future<void> play(Track t, PlaylistInfo from) async { log.add('play ${t.name}'); await onPlay?.call(t); uri = t.uri; playing = true; }
  @override Future<void> pause() async { log.add('pause'); if (pauseError != null) throw pauseError!; playing = false; }
  @override Future<void> resume() async { log.add('resume'); playing = !broken; }
  @override Future<void> restart() async { log.add('restart'); ms = 0; }
  @override Future<void> setLoop(bool on) async { log.add('loop $on'); loop = on; }
  @override Future<PlaybackState?> state() async => PlaybackState(isPlaying: playing, progressMs: ms, durationMs: 180000, uri: uri, repeatState: loop ? 'track' : 'off');
  @override Future<void> dispose() async { log.add('dispose'); }
}
class _Hang extends Fake { @override Future<void> pause() => Completer<void>().future; }
class _Skips extends Fake { @override Future<PlaybackState?> state() async => const PlaybackState(isPlaying: true, progressMs: 0, uri: 'spotify:track:other'); }
class S extends AppState { final Fake f; S(this.f); @override GamePlayer newPlayer() => f; }

Track mk(int i, {String? n, int dur = 180000, String? artist, bool local = false}) => Track(uri: 'u$i', name: n ?? 'Song $i', artists: [artist ?? 'Artist $i'], album: 'Album $i', year: '200$i', coverUrl: null, isLocal: local, durationMs: dur, position: i);

Future<GameSession> open(WidgetTester t, Fake f, {bool hard = false, List<Track>? tracks, bool adv = false, Duration cap = const Duration(minutes: 5), bool superHard = false}) async {
  SharedPreferences.setMockInitialValues({});
  final ts = tracks ?? [for (var i = 0; i < 5; i++) mk(i)];
  final s = S(f)..tracks = ts..library = GuessLibrary.fromTracks(ts);
  final g = GameSession(playlist: const PlaylistInfo(id: 'p', name: 'P'), tracks: ts, advanced: adv,
      hardcore: hard ? HardcoreRules(maxWrongGuesses: 3, listenCap: cap, superHard: superHard) : null);
  await t.pumpWidget(ChangeNotifierProvider<AppState>.value(value: s, child: MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => GameScreen(session: g))), child: const Text('go'))))));
  await t.tap(find.text('go'));
  await t.pump(); await t.pump(const Duration(seconds: 1));
  return g;
}
Future<void> close(WidgetTester t) async { await t.pumpWidget(const SizedBox()); await t.pump(const Duration(seconds: 10)); }

void main() {
  testWidgets('control: penalty holds for a 3 min song', (t) async {
    final f = Fake(); final g = await open(t, f, hard: true);
    await t.pump(const Duration(seconds: 5));
    await t.tap(find.text('Give up')); await t.pump(const Duration(seconds: 30));
    expect(g.canMoveOn, false);
    await close(t);
  });
  testWidgets('switching song in Spotify does not end the penalty', (t) async {
    final f = Fake(); final g = await open(t, f, hard: true);
    await t.pump(const Duration(seconds: 5));
    await t.tap(find.text('Give up')); await t.pump(const Duration(seconds: 1));
    expect(g.canMoveOn, false);
    f.uri = 'other';
    for (var i = 0; i < 5; i++) { await t.pump(const Duration(seconds: 1)); }
    final free = g.canMoveOn;
    await close(t);
    expect(free, false);
  });
  testWidgets('seeking back in Spotify does not end the penalty', (t) async {
    final f = Fake()..ms = 20000; final g = await open(t, f, hard: true);
    await t.pump(const Duration(seconds: 5));
    await t.tap(find.text('Give up')); await t.pump(const Duration(seconds: 5));
    f.ms = 0;
    for (var i = 0; i < 5; i++) { await t.pump(const Duration(seconds: 1)); }
    final free = g.canMoveOn;
    await close(t);
    expect(free, false);
  });
  testWidgets('guessing for longer than the song does not shorten the penalty', (t) async {
    final f = Fake(); final g = await open(t, f, hard: true);
    await t.pump(const Duration(minutes: 4));
    await t.tap(find.byIcon(Icons.replay)); await t.pump();
    await t.tap(find.text('Give up')); await t.pump(const Duration(seconds: 170));
    expect(g.canMoveOn, false);
    await t.pump(const Duration(seconds: 12));
    expect(g.canMoveOn, true); // 3 minutes listened
    await close(t);
  });
  testWidgets('the time limit shortens the penalty, pausing does not', (t) async {
    final f = Fake(); final g = await open(t, f, hard: true, cap: const Duration(minutes: 1));
    await t.pump(const Duration(seconds: 5));
    await t.tap(find.text('Give up')); await t.pump(const Duration(seconds: 20));
    await t.tap(find.byIcon(Icons.pause)); await t.pump(const Duration(minutes: 5));
    expect(g.canMoveOn, false);
    await t.tap(find.byIcon(Icons.play_arrow)); await t.pump(const Duration(seconds: 30));
    expect(g.canMoveOn, false);
    await t.pump(const Duration(seconds: 15));
    expect(g.canMoveOn, true);
    await close(t);
  });
  testWidgets('a song Spotify keeps skipping releases the penalty', (t) async {
    final f = _Skips(); final g = await open(t, f, hard: true);
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Give up')); await t.pump(const Duration(seconds: 60));
    expect(g.canMoveOn, true);
    await close(t);
  });
  testWidgets('a stream that breaks during the penalty does not trap you', (t) async {
    final f = Fake(); final g = await open(t, f, hard: true);
    await t.pump(const Duration(seconds: 5));
    await t.tap(find.text('Give up')); await t.pump(const Duration(seconds: 10));
    f..broken = true..playing = false..onPlay = (_) async => throw Exception('server gone');
    await t.pump(const Duration(seconds: 5));
    await t.tap(find.byIcon(Icons.play_arrow)); await t.pump(const Duration(seconds: 15));
    expect(g.canMoveOn, true);
    await close(t);
  });
  testWidgets('hardcore: a song that cannot play does not trap you', (t) async {
    final f = Fake()..onPlay = (_) async => throw Exception('file missing'); 
    f.playing = false; f.ms = 0;
    final g = await open(t, f, hard: true);
    f.uri = g.current.track.uri;
    await t.tap(find.text('Give up')); await t.pump();
    for (var i = 0; i < 1200; i++) { await t.pump(const Duration(seconds: 1)); }
    final free = g.canMoveOn;
    await close(t);
    expect(free, true);
  });
  testWidgets('ending while paused still turns repeat off', (t) async {
    final f = Fake(); await open(t, f);
    await t.pump(const Duration(seconds: 5));
    await t.tap(find.byIcon(Icons.pause)); await t.pump();
    f.pauseError = Exception('Player command failed: Restriction violated (403)');
    await t.tap(find.text('End game')); await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'End game')); await t.pump(const Duration(seconds: 1)); await t.pump(const Duration(seconds: 1));
    final l = f.loop;
    await close(t);
    expect(l, false);
  });
  testWidgets('ending while the first song is still loading', (t) async {
    final gate = Completer<void>();
    final f = Fake()..onPlay = (_) => gate.future; await open(t, f);
    await t.tap(find.text('End game')); await t.pump(const Duration(seconds: 1));
    await t.tap(find.widgetWithText(FilledButton, 'End game')); await t.pump(const Duration(seconds: 1)); await t.pump(const Duration(seconds: 1));
    gate.complete(); await t.pump(const Duration(seconds: 1));
    final bad = f.loop || f.playing;
    await t.pumpWidget(const SizedBox()); await t.pump(const Duration(seconds: 10));
    expect(bad, false);
  });
  testWidgets('fast Next: old error is not shown on new song', (t) async {
    final f = Fake(); final first = Completer<void>(); var n = 0;
    f.onPlay = (_) => n++ == 0 ? first.future : Future.value();
    await open(t, f);
    await t.tap(find.text('Next')); await t.pump(const Duration(seconds: 1));
    first.completeError(Exception('old song failed')); await t.pump(const Duration(seconds: 1));
    final shown = find.text('Couldn\'t play this song').evaluate().isNotEmpty;
    await close(t);
    expect(shown, false);
  });
  testWidgets('double tap on Next skips only one song', (t) async {
    final f = Fake(); final g = await open(t, f);
    await t.tap(find.text('Next')); await t.pump(const Duration(milliseconds: 100)); await t.tap(find.text('Next')); await t.pump();
    expect(g.index, 1);
    await close(t);
  });
  testWidgets('pausing from outside updates the button', (t) async {
    final f = Fake(); await open(t, f);
    f.playing = false;
    for (var i = 0; i < 20; i++) { await t.pump(const Duration(seconds: 1)); }
    final stale = find.byIcon(Icons.pause).evaluate().isNotEmpty;
    await close(t);
    expect(stale, false);
  });
  testWidgets('local song: spotify moving on is noticed', (t) async {
    final f = Fake(); await open(t, f, tracks: [mk(0, local: true), mk(1, local: true)]);
    await t.pump(const Duration(seconds: 5));
    final before = f.log.where((e) => e.startsWith('play')).length;
    f.uri = 'spotify:track:other';
    for (var i = 0; i < 12; i++) { await t.pump(const Duration(seconds: 1)); }
    final after = f.log.where((e) => e.startsWith('play')).length;
    await close(t);
    expect(after, before + 1);
  });
  testWidgets('control: normal song moving on is noticed (old bug)', (t) async {
    final f = Fake(); await open(t, f);
    await t.pump(const Duration(seconds: 5));
    f.uri = 'spotify:track:other';
    for (var i = 0; i < 12; i++) { await t.pump(const Duration(seconds: 1)); }
    final n = f.log.where((e) => e.startsWith('play')).length;
    await close(t);
    expect(n, 2);
  });
  testWidgets('hardcore Next stays locked, taps ignored (old bug)', (t) async {
    final f = Fake(); final g = await open(t, f, hard: true);
    await t.tap(find.text('Answer first')); await t.pump();
    final i = g.index; await close(t); expect(i, 0);
  });
  testWidgets('typing without accents finds the answer', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: GuessField(label: 'A', icon: Icons.person, options: const ['Beyoncé', 'Sigur Rós', 'Don’t Stop'], done: false, onPick: (_) {}))));
    final miss = <String>[];
    for (final q in {'beyonce': 'Beyoncé', 'sigur ros': 'Sigur Rós', "don't": 'Don’t Stop', 'beyoncé': 'Beyoncé'}.entries) {
      await t.enterText(find.byType(TextField), q.key); await t.pumpAndSettle();
      if (find.widgetWithText(InkWell, q.value).evaluate().isEmpty) miss.add(q.key);
    }
    expect(miss, isEmpty);
  });
  testWidgets('Enter picks the suggestion', (t) async {
    String? got;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: GuessField(label: 'A', icon: Icons.person, options: const ['Queen'], done: false, onPick: (v) => got = v))));
    await t.enterText(find.byType(TextField), 'queen'); await t.pumpAndSettle();
    await t.testTextInput.receiveAction(TextInputAction.search); await t.pumpAndSettle();
    expect(got, 'Queen');
  });
  testWidgets('results appear even if Spotify never answers', (t) async {
    await open(t, _Hang());
    await t.tap(find.text('End game')); await t.pump(const Duration(seconds: 1));
    await t.tap(find.widgetWithText(FilledButton, 'End game'));
    for (var i = 0; i < 5; i++) { await t.pump(const Duration(seconds: 1)); }
    expect(find.text('Game over'), findsOneWidget);
    await close(t);
  });
  testWidgets('Enter does not spend a guess when several answers match', (t) async {
    String? got;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: GuessField(label: 'A', icon: Icons.person, options: const ['Queen', 'Queens of the Stone Age'], done: false, onPick: (v) => got = v))));
    await t.enterText(find.byType(TextField), 'que'); await t.pumpAndSettle();
    await t.testTextInput.receiveAction(TextInputAction.search); await t.pumpAndSettle();
    expect(got, isNull);
    expect(find.text('Queens of the Stone Age'), findsOneWidget); // list still open
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); await t.pump();
    await t.testTextInput.receiveAction(TextInputAction.search); await t.pumpAndSettle();
    expect(got, 'Queens of the Stone Age');
  });
  testWidgets('a wrong year is not shown with a tick', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: GuessField(label: 'Y', icon: Icons.person, options: const [], done: true, correct: false, doneText: 'x', onPick: (_) {}))));
    expect(find.byIcon(Icons.check_circle), findsNothing);
  });
}
