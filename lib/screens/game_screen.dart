import 'dart:async';
import 'dart:math';

import 'package:clock/clock.dart';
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

  // Hardcore penalty: time left you must keep listening. The clock only runs
  // while the game's song is playing.
  Duration? _remaining;
  final _listened = clock.stopwatch();
  int _requiredMs = 0;
  Timer? _tick;
  Timer? _poll;

  // Play was tapped during a penalty, but the player still isn't playing.
  bool _resumeAsked = false;
  int _resumeMisses = 0;

  // Keeps the music on the game's song: Spotify can drop "repeat one" and
  // move on by itself when a song ends, which would put the game one song
  // behind (and the next Next would skip a song).
  Timer? _watch;
  bool _starting = false;
  int _playSeq = 0;

  // How often in a row the song had to be brought back without ever being
  // seen playing. After a few tries it clearly can't play, so we stop.
  static const _maxBackTries = 3;
  int _backTries = 0;

  DateTime? _lastNext;
  DateTime? _lastToggle;

  /// The game on screen now, so a finished one never stops a newer one's music.
  static _GameScreenState? _live;

  @override
  void initState() {
    super.initState();
    _live = this;
    WakelockPlus.enable().catchError((_) {});
    _start();
  }

  @override
  void dispose() {
    _ending = true;
    if (_live == this) _live = null;
    _stopPenaltyTimers();
    _watch?.cancel();
    player.dispose().catchError((_) {});
    WakelockPlus.disable().catchError((_) {});
    super.dispose();
  }

  Future<void> _start() async {
    await _playCurrent();
    if (!mounted || _ending) return;
    _watch = Timer.periodic(const Duration(seconds: 5), (_) => _keepOnSong());
  }

  Future<void> _playCurrent() async {
    final seq = ++_playSeq;
    _starting = true;
    setState(() {
      _playError = null;
      _paused = false;
    });
    try {
      await player.play(r.track, g.playlist);
      if (_ending) {
        // The game ended while this song was still loading.
        if (_live == null || _live == this) await _silence();
        return;
      }
      if (seq != _playSeq) return;
      // Loop the song so the player doesn't move on to the next one by
      // itself. Set again for every song: Spotify turns "repeat one" off
      // when a new song is started.
      try {
        await player.setLoop(true);
      } catch (_) {}
    } catch (e) {
      // An error from a song we already left says nothing about this one.
      if (!mounted || _ending || seq != _playSeq) return;
      setState(() => _playError = '$e'.replaceFirst('Exception: ', ''));
      if (r.penalty && !r.penaltyDone) _releasePenalty();
    } finally {
      // Give the player a moment to report the new song before checking it.
      Future.delayed(const Duration(seconds: 4), () {
        if (seq == _playSeq) _starting = false;
      });
    }
  }

  /// Stops the music and turns repeat off again. Each step is tried even if
  /// the other fails (Spotify can refuse to pause what is already paused).
  Future<void> _silence() async {
    try {
      await player.pause();
    } catch (_) {}
    try {
      await player.setLoop(false);
    } catch (_) {}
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
        return;
      }
      _backTries = 0;
      // Paused or resumed from outside the game (headphones, the Spotify app).
      if (_paused == st.isPlaying && !_justToggled) setState(() => _paused = !st.isPlaying);
      if (st.repeatState != null && st.repeatState != 'track') {
        // Repeat got switched off: turn it back on before the song ends.
        await player.setLoop(true);
      }
    } catch (_) {}
  }

  /// The player went on to another song: play the game's song again from the
  /// start.
  Future<void> _backToSong() async {
    if (_starting || _ending || !mounted || _backTries >= _maxBackTries) return;
    _backTries++;
    await _playCurrent();
  }

  /// The player can report the old state for a moment after a tap.
  bool get _justToggled =>
      _lastToggle != null && clock.now().difference(_lastToggle!) < const Duration(seconds: 3);

  Future<void> _togglePause() async {
    _lastToggle = clock.now();
    try {
      if (_paused) {
        await player.resume();
      } else {
        await player.pause();
      }
      if (!mounted) return;
      _lastToggle = clock.now();
      setState(() => _paused = !_paused);
      _resumeAsked = !_paused;
      _resumeMisses = 0;
      if (_paused) _listened.stop();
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
    if (!mounted) return;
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
  // You listen for the length of the song or the time limit, whichever is
  // shorter, counted from when the penalty starts. Only time with the game's
  // song playing counts, so jumping around or changing song doesn't help.

  void _startPenalty() {
    if (r.penaltyDone) return;
    // A song that can't play can't be listened to either.
    if (_playError != null) {
      _releasePenalty();
      return;
    }
    _setRequired(r.track.durationMs);
    _listened.reset();
    if (!_paused) _listened.start();
    _backTries = 0;
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _updateRemaining());
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _syncWithPlayer());
    _updateRemaining();
    _syncWithPlayer();
  }

  void _setRequired(int durationMs) {
    final cap = g.hardcore!.listenCap.inMilliseconds;
    // Unknown length: fall back to the cap, but never more than 20 minutes.
    _requiredMs = min(durationMs > 0 ? durationMs : 20 * 60000, cap);
  }

  Future<void> _syncWithPlayer() async {
    // Right after a song starts the player may still report the last one.
    if (!r.penalty || r.penaltyDone || _starting) return;
    final round = r;
    try {
      final st = await player.state();
      if (st == null || !mounted || _ending || _starting || r != round || r.penaltyDone) return;
      if (!st.isPlayingTrack(r.track)) {
        _listened.stop();
        if (_backTries >= _maxBackTries) {
          _releasePenalty();
        } else {
          await _backToSong();
          if (mounted && !_ending && _playError == null && !r.penaltyDone) _listened.start();
        }
        return;
      }
      _backTries = 0;
      if (r.track.durationMs <= 0 && (st.durationMs ?? 0) > 0) _setRequired(st.durationMs!);
      if (!_justToggled) {
        setState(() => _paused = !st.isPlaying);
        st.isPlaying ? _listened.start() : _listened.stop();
        if (st.isPlaying) {
          _resumeAsked = false;
        } else if (_resumeAsked && ++_resumeMisses >= 2) {
          // Play did nothing (e.g. the stream broke): start the song again,
          // which either works or shows that it can't be played.
          _resumeAsked = false;
          await _playCurrent();
          return;
        }
      }
      if (st.repeatState != null && st.repeatState != 'track') await player.setLoop(true);
    } catch (_) {
      // Keep counting down on our own clock if the player doesn't answer.
    }
  }

  void _updateRemaining() {
    if (!mounted || r.penaltyDone) return;
    final ms = _requiredMs - _listened.elapsedMilliseconds;
    if (ms <= 0) {
      _finishPenalty('Done! You can move on now.');
    } else {
      setState(() => _remaining = Duration(milliseconds: ms));
    }
  }

  void _releasePenalty() => _finishPenalty('This song can\'t be played, so you can move on.');

  void _finishPenalty(String message) {
    _stopPenaltyTimers();
    if (!mounted || r.penaltyDone) return;
    HapticFeedback.mediumImpact();
    setState(() {
      r.penaltyDone = true;
      _remaining = null;
    });
    _toast(message);
  }

  void _stopPenaltyTimers() {
    _tick?.cancel();
    _poll?.cancel();
    _tick = null;
    _poll = null;
    _listened.stop();
  }

  Future<void> _next() async {
    if (!g.canMoveOn || _ending) return;
    // A double tap is one press, not two songs.
    final now = clock.now();
    if (_lastNext != null && now.difference(_lastNext!) < const Duration(milliseconds: 600)) return;
    _lastNext = now;
    _stopPenaltyTimers();
    _remaining = null;
    _backTries = 0;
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
    // Don't keep the results waiting if the player is slow to answer.
    await _silence().timeout(const Duration(seconds: 3), onTimeout: () {});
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
                  correct: r.yearPoints > 0,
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
                : 'Next unlocks when the time is up. Only time with this song playing counts.'),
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
