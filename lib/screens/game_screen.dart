import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../app_state.dart';
import '../game.dart';
import '../sources/players.dart';
import 'cover_view.dart';
import '../history.dart';
import 'end_game_screen.dart';
import 'guess_field.dart';

class GameScreen extends StatefulWidget {
  final GameSession session;
  const GameScreen({super.key, required this.session});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  late final AppState s = context.read<AppState>();
  late final GamePlayer player = s.newPlayer();
  GameSession get g => widget.session;
  GameRound get r => g.current;

  bool _paused = false;
  String? _playError;
  bool _ending = false;

  // Hardcore penalty: time left you must keep listening.
  Duration? _remaining;
  bool _spotifyPlaying = true;
  int? _lastProgressMs;
  Timer? _tick;
  Timer? _poll;
  final _songClock = Stopwatch();

  // Keeps the music on the game's song: Spotify can drop "repeat one" and
  // move on by itself when a song ends, which would put the game one song
  // behind (and the next Next would skip a song).
  Timer? _watch;
  bool _starting = false;
  int _playSeq = 0;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable().catchError((_) {});
    _start();
  }

  @override
  void dispose() {
    _stopPenaltyTimers();
    _watch?.cancel();
    player.dispose().catchError((_) {});
    WakelockPlus.disable().catchError((_) {});
    super.dispose();
  }

  Future<void> _start() async {
    await _playCurrent();
    if (r.penalty && !r.penaltyDone) _startPenalty();
    _watch = Timer.periodic(const Duration(seconds: 5), (_) => _keepOnSong());
  }

  Future<void> _playCurrent({bool resetClock = true}) async {
    final seq = ++_playSeq;
    _starting = true;
    setState(() {
      _playError = null;
      _paused = false;
      _spotifyPlaying = true;
    });
    if (resetClock) {
      _songClock
        ..reset()
        ..start();
    }
    try {
      await player.play(r.track, g.playlist);
      // Loop the song so the player doesn't move on to the next one by
      // itself. Set again for every song: Spotify turns "repeat one" off
      // when a new song is started.
      try {
        await player.setLoop(true);
      } catch (_) {}
    } catch (e) {
      if (mounted) setState(() => _playError = '$e'.replaceFirst('Exception: ', ''));
    } finally {
      // Give the player a moment to report the new song before checking it.
      Future.delayed(const Duration(seconds: 4), () {
        if (seq == _playSeq) _starting = false;
      });
    }
  }

  /// If the player moved on to another song by itself, bring the game's song
  /// back (looping again), so one press of Next is always exactly one song.
  /// During a hardcore penalty, the penalty poll does this check instead.
  Future<void> _keepOnSong() async {
    if (_starting || _ending || _playError != null || !mounted) return;
    if (r.penalty && !r.penaltyDone) return;
    final round = r;
    try {
      final st = await player.state();
      if (st == null || !mounted || _starting || _ending || r != round) return;
      if (!st.isPlayingTrack(round.track)) {
        await _backToSong();
      } else if (st.repeatState != null && st.repeatState != 'track') {
        // Repeat got switched off: turn it back on before the song ends.
        await player.setLoop(true);
      }
    } catch (_) {}
  }

  /// The song ended and the player went on to another one: play the game's
  /// song again from the start.
  Future<void> _backToSong() async {
    if (_starting || _ending || !mounted) return;
    await _playCurrent(resetClock: false);
  }

  Future<void> _togglePause() async {
    try {
      if (_paused) {
        await player.resume();
      } else {
        await player.pause();
      }
      setState(() {
        _paused = !_paused;
        _spotifyPlaying = !_paused;
      });
      _paused ? _songClock.stop() : _songClock.start();
    } catch (e) {
      _toast('$e');
    }
  }

  Future<void> _restart() async {
    try {
      await player.restart();
    } catch (e) {
      _toast('$e');
    }
  }

  void _toast(String msg, {bool error = false}) {
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      content: Text(msg),
      duration: const Duration(milliseconds: 1500),
      backgroundColor: error ? Theme.of(context).colorScheme.error : null,
    ));
  }

  void _guess(Field f, String value) {
    final res = g.guess(f, value);
    if (f == Field.year) {
      final pts = r.yearPoints;
      _toast(pts == YearScoring.exactPoints
          ? 'Exact year! +$pts'
          : pts > 0
              ? 'Close! It was ${r.track.year}. +$pts'
              : 'It was ${r.track.year}. No points.');
    } else if (res == GuessResult.correct) {
      HapticFeedback.lightImpact();
      _toast('Correct! +1');
    } else if (res == GuessResult.wrong) {
      HapticFeedback.heavyImpact();
      final left = g.guessesLeft;
      _toast(
          r.penalty
              ? 'Out of guesses! Now you have to listen...'
              : r.outOfGuesses
                  ? 'Out of guesses, but you got some right. No penalty!'
                  : left == null
                  ? 'Not it, try again'
                  : 'Not it. $left ${left == 1 ? 'guess' : 'guesses'} left',
          error: true);
    }
    setState(() {});
    if (r.penalty) _startPenalty();
  }

  void _giveUp() {
    g.giveUp();
    setState(() {});
    if (r.penalty) _startPenalty();
  }

  // ---- Hardcore penalty timer ----
  // The countdown follows Spotify: it only runs while the song is playing,
  // and ends when the song ends or the cap (counted from the song's start)
  // is reached.

  void _startPenalty() {
    final cap = g.hardcore!.listenCap.inMilliseconds;
    // First estimate from our own clock; corrected by Spotify within seconds.
    final elapsed = _songClock.elapsedMilliseconds;
    // Unknown length: fall back to the cap, but never more than 20 minutes.
    final dur = r.track.durationMs > 0 ? r.track.durationMs : min(cap, 20 * 60000);
    _setRemaining(min(dur, cap) - elapsed);
    _lastProgressMs = null;
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_spotifyPlaying || _remaining == null) return;
      _setRemaining(_remaining!.inMilliseconds - 1000);
    });
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _syncWithSpotify());
    _syncWithSpotify();
  }

  Future<void> _syncWithSpotify() async {
    // Right after a song starts the player may still report the last one.
    if (!r.penalty || r.penaltyDone || _starting) return;
    try {
      final st = await player.state();
      if (st == null || !mounted || r.penaltyDone) return;
      _spotifyPlaying = st.isPlaying;
      _paused = !st.isPlaying;
      // Spotify moved to another song, or the song looped back to the start.
      final otherSong = !st.isPlayingTrack(r.track);
      final looped = _lastProgressMs != null && st.progressMs + 3000 < _lastProgressMs!;
      if (otherSong || looped) {
        _finishPenalty();
        if (otherSong) _backToSong();
        return;
      }
      _lastProgressMs = st.progressMs;
      final cap = g.hardcore!.listenCap.inMilliseconds;
      var dur = st.durationMs ?? r.track.durationMs;
      if (dur <= 0) dur = min(cap, 20 * 60000);
      _setRemaining(min(dur, cap) - st.progressMs);
    } catch (_) {
      // Keep counting down on our own clock if Spotify doesn't answer.
    }
  }

  void _setRemaining(int ms) {
    if (!mounted) return;
    if (ms <= 0) {
      _finishPenalty();
      return;
    }
    setState(() => _remaining = Duration(milliseconds: ms));
  }

  void _finishPenalty() {
    _stopPenaltyTimers();
    if (!mounted || r.penaltyDone) return;
    HapticFeedback.mediumImpact();
    setState(() {
      r.penaltyDone = true;
      _remaining = null;
    });
    _toast('Done! You can move on now.');
  }

  void _stopPenaltyTimers() {
    _tick?.cancel();
    _poll?.cancel();
    _tick = null;
    _poll = null;
  }

  Future<void> _next() async {
    if (!g.canMoveOn) return;
    _stopPenaltyTimers();
    _remaining = null;
    if (!g.next()) {
      _end();
      return;
    }
    setState(() {});
    await _playCurrent();
  }

  Future<void> _end() async {
    if (_ending) return;
    _ending = true;
    _stopPenaltyTimers();
    _watch?.cancel();
    try {
      await player.pause();
      await player.setLoop(false);
    } catch (_) {}
    var newBest = false;
    final played = g.rounds.any((r) => r.finished || r.points > 0 || r.wrongGuesses > 0);
    if (played) {
      try {
        newBest = await GameHistory.add(GameRecord.fromSession(g));
      } catch (_) {}
    }
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => EndGameScreen(session: g, newBest: newBest)));
  }

  Future<bool> _confirmEnd() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('End the game?'),
        content: Text('You have ${g.totalPoints} points so far.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep playing')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('End game')),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final lib = s.library!;
    final t = r.track;
    final finished = r.finished;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmEnd()) _end();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('Song ${g.index + 1} of ${g.order.length}'),
          actions: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Chip(
                avatar: const Icon(Icons.star, size: 18),
                label: Text('${g.totalPoints}'),
              ),
            ),
            TextButton(
              onPressed: () async {
                if (await _confirmEnd()) _end();
              },
              child: const Text('End game'),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Center(child: CoverView(track: t, revealed: finished, hint: r.hintUsed)),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(
                  tooltip: 'From the start',
                  onPressed: r.penalty && !r.penaltyDone ? null : _restart,
                  icon: const Icon(Icons.replay)),
              IconButton.filledTonal(
                tooltip: _paused ? 'Play' : 'Pause',
                onPressed: _togglePause,
                icon: Icon(_paused ? Icons.play_arrow : Icons.pause),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(r.excluded ? 'not scored' : '${r.points} / ${r.maxPoints} this song',
                    style: Theme.of(context).textTheme.bodySmall),
              ),
            ]),
            if (g.hardcore != null && !finished && !r.excluded)
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '${g.hardcore!.superHard ? 'Super hard' : 'Hardcore'}: ${g.guessesLeft} wrong ${g.guessesLeft == 1 ? 'guess' : 'guesses'} left'
                    '${g.hardcore!.superHard || r.anyCorrect ? '' : ' · get 1 right to be safe'}',
                    style: TextStyle(color: Theme.of(context).colorScheme.tertiary),
                  ),
                ),
              ),
            if (r.penalty) _PenaltyBanner(remaining: _remaining, done: r.penaltyDone, paused: _paused),
            if (_playError != null)
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: ListTile(
                  title: const Text('Couldn\'t play this song'),
                  subtitle: Text('$_playError\n\n${player.hint}'),
                  trailing: TextButton(onPressed: _playCurrent, child: const Text('Retry')),
                ),
              ),
            const SizedBox(height: 12),
            if (g.index > 0)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => showLastSong(context, g.rounds[g.rounds.length - 2]),
                  icon: const Icon(Icons.history),
                  label: const Text('View last song'),
                ),
              ),
            if (finished)
              _Answer(round: r)
            else if (r.excluded)
              Card(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: ListTile(
                  leading: const Icon(Icons.translate),
                  title: Text('${r.excludedLanguage} song: not scored'),
                  subtitle: const Text('Just listen along. Tap "Reveal" to see what it is, '
                      'or skip to the next song.'),
                ),
              )
            else ...[
              GuessField(
                key: ValueKey('song${g.index}'),
                label: 'Song name',
                icon: Icons.music_note,
                options: lib.songs,
                done: r.songOk,
                doneText: t.name,
                onPick: (v) => _guess(Field.song, v),
              ),
              const SizedBox(height: 12),
              GuessField(
                key: ValueKey('artist${g.index}'),
                label: 'Artist',
                icon: Icons.person,
                options: lib.artists,
                done: r.artistOk,
                doneText: t.artistText,
                unavailableText: r.askArtist ? null : 'No artist info for this song (not scored)',
                onPick: (v) => _guess(Field.artist, v),
              ),
              const SizedBox(height: 12),
              GuessField(
                key: ValueKey('album${g.index}'),
                label: 'Album',
                icon: Icons.album,
                options: lib.albums,
                done: r.albumOk,
                doneText: t.album,
                unavailableText: r.askAlbum ? null : 'No album info for this song (not scored)',
                onPick: (v) => _guess(Field.album, v),
              ),
              if (r.askYear) ...[
                const SizedBox(height: 12),
                GuessField(
                  key: ValueKey('year${g.index}'),
                  label: 'Album year (one try)',
                  icon: Icons.calendar_today,
                  options: lib.years,
                  done: r.yearGuess != null,
                  doneText: 'You said ${r.yearGuess}: +${r.yearPoints}',
                  onPick: (v) => _guess(Field.year, v),
                ),
              ],
            ],
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(children: [
              if (!finished) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: r.hintUsed || r.excluded ? null : () => setState(() => r.hintUsed = true),
                    icon: const Icon(Icons.lightbulb_outline),
                    label: const Text('Hint'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _giveUp,
                    icon: const Icon(Icons.flag_outlined),
                    label: Text(r.excluded ? 'Reveal' : 'Give up'),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: FilledButton.icon(
                  onPressed: g.canMoveOn ? _next : null,
                  icon: Icon(!g.canMoveOn
                      ? (r.penalty ? Icons.lock_clock : Icons.lock)
                      : g.hasNext
                          ? Icons.skip_next
                          : Icons.emoji_events),
                  label: Text(!g.canMoveOn
                      ? (r.penalty ? _fmt(_remaining) : 'Answer first')
                      : g.hasNext
                          ? 'Next'
                          : 'Results'),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

String _fmt(Duration? d) {
  if (d == null) return '...';
  final m = d.inMinutes;
  final sec = d.inSeconds % 60;
  return '$m:${sec.toString().padLeft(2, '0')}';
}

class _PenaltyBanner extends StatelessWidget {
  final Duration? remaining;
  final bool done;
  final bool paused;
  const _PenaltyBanner({required this.remaining, required this.done, required this.paused});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      color: done ? cs.secondaryContainer : cs.tertiaryContainer,
      child: ListTile(
        leading: Icon(done ? Icons.lock_open : Icons.headphones, size: 32),
        title: Text(done ? 'Penalty served' : 'Hardcore: keep listening'),
        subtitle: Text(done
            ? 'Tap Next when you\'re ready.'
            : paused
                ? 'Paused. The timer only runs while the song plays.'
                : 'Next unlocks when the song ends or the time limit is up.'),
        trailing: done
            ? null
            : Text(_fmt(remaining), style: Theme.of(context).textTheme.headlineSmall),
      ),
    );
  }
}

/// The full answer, shown when you've got everything or given up.
/// Bottom sheet with the song you just moved on from.
void showLastSong(BuildContext context, GameRound round) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(children: [
          CoverView(track: round.track, revealed: true, hint: false, size: 180),
          const SizedBox(height: 8),
          _Answer(round: round, past: true),
        ]),
      ),
    ),
  );
}

class _Answer extends StatelessWidget {
  final GameRound round;
  final bool past;
  const _Answer({required this.round, this.past = false});

  @override
  Widget build(BuildContext context) {
    final t = round.track;
    final tt = Theme.of(context).textTheme;
    Widget row(IconData icon, String label, String value, bool? ok) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Icon(icon, size: 20),
            const SizedBox(width: 12),
            SizedBox(width: 64, child: Text(label, style: tt.bodySmall)),
            Expanded(child: Text(value, style: tt.titleMedium)),
            if (ok != null)
              Icon(ok ? Icons.check_circle : Icons.cancel,
                  color: ok ? Colors.greenAccent : Colors.redAccent, size: 20),
          ]),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              round.excluded
                  ? 'This was the song'
                  : round.outOfGuesses
                  ? 'Out of guesses! Here\'s the answer'
                  : round.gaveUp
                      ? 'Here\'s the answer'
                      : past
                          ? 'Last song: ${round.points} / ${round.maxPoints}'
                          : 'You got it!',
              style: tt.titleLarge),
          const SizedBox(height: 8),
          row(Icons.music_note, 'Song', t.name, round.askSong ? round.songOk : null),
          row(Icons.person, 'Artist', t.hasArtist ? t.artistText : '(unknown)',
              round.askArtist ? round.artistOk : null),
          row(Icons.album, 'Album', t.hasAlbum ? t.album : '(unknown)',
              round.askAlbum ? round.albumOk : null),
          row(Icons.calendar_today, 'Year', t.year ?? '(unknown)',
              round.askYear ? round.yearPoints > 0 : null),
        ]),
      ),
    );
  }
}
