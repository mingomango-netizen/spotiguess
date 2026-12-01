import 'dart:math';

import 'language.dart';
import 'models.dart';

String _norm(String s) => s.trim().toLowerCase();

enum Field { song, artist, album, year }

enum GuessResult { correct, wrong, alreadyDone }

/// Scoring for the year question (advanced mode). One try per song.
class YearScoring {
  static const exactPoints = 2;
  static const closePoints = 1;
  static const closeRange = 2;

  static int pointsFor(String guess, String answer) {
    final g = int.tryParse(guess.trim());
    final a = int.tryParse(answer.trim());
    if (g == null || a == null) return 0;
    final diff = (g - a).abs();
    if (diff == 0) return exactPoints;
    if (diff <= closeRange) return closePoints;
    return 0;
  }
}

/// Hardcore mode: run out of guesses (or give up) and you must keep
/// listening until the song ends or the time cap is reached.
class HardcoreRules {
  final int maxWrongGuesses;
  final Duration listenCap;

  /// Super hard: you must get song, artist AND album to avoid the penalty.
  /// Otherwise getting at least one of them right is enough.
  final bool superHard;

  const HardcoreRules({
    required this.maxWrongGuesses,
    required this.listenCap,
    this.superHard = false,
  });
}

/// One song in a game: what you got right, hints, give-ups.
class GameRound {
  final Track track;
  final bool askYear;

  bool songOk = false;
  bool artistOk = false;
  bool albumOk = false;

  /// Your year guess (null = not tried yet) and the points it earned.
  String? yearGuess;
  int yearPoints = 0;

  int wrongGuesses = 0;
  bool hintUsed = false;
  bool gaveUp = false;

  /// Hardcore: ran out of guesses or gave up, so you have to keep listening.
  bool penalty = false;

  /// Hardcore: the forced listening is over, Next is unlocked.
  bool penaltyDone = false;

  /// Hardcore: ran out of guesses (with or without a penalty).
  bool outOfGuesses = false;

  bool get anyCorrect => songOk || artistOk || albumOk;

  bool get canMoveOn => !penalty || penaltyDone;

  /// Set when the song is in a language you chose not to be scored on:
  /// no questions, no points, no hardcore penalty. Holds the language name.
  final String? excludedLanguage;

  GameRound(this.track, {required bool askYear, this.excludedLanguage})
      : askYear = askYear && excludedLanguage == null;

  bool get excluded => excludedLanguage != null;

  /// Songs with no artist or album info (e.g. untagged files) skip that
  /// question: it's grayed out and doesn't count towards the score.
  bool get askSong => !excluded;
  bool get askArtist => !excluded && track.hasArtist;
  bool get askAlbum => !excluded && track.hasAlbum;

  bool get yearDone => !askYear || yearGuess != null;
  bool get _artistDone => artistOk || !askArtist;
  bool get _albumDone => albumOk || !askAlbum;

  /// Everything that can be guessed on this song is right.
  bool get allRight => songOk && _artistDone && _albumDone;

  bool isDone(Field f) => switch (f) {
        Field.song => songOk,
        Field.artist => artistOk,
        Field.album => albumOk,
        Field.year => yearGuess != null,
      };

  /// Everything answered (or given up): the answer can be shown.
  bool get finished => gaveUp || penalty || outOfGuesses || (allRight && yearDone);

  bool get perfect => allRight && (!askYear || yearPoints == YearScoring.exactPoints);

  int get points => (songOk ? 1 : 0) + (artistOk ? 1 : 0) + (albumOk ? 1 : 0) + yearPoints;

  int get maxPoints => (askSong ? 1 : 0) + (askArtist ? 1 : 0) + (askAlbum ? 1 : 0) + (askYear ? YearScoring.exactPoints : 0);

  GuessResult guess(Field f, String value) {
    if (gaveUp || penalty || outOfGuesses || isDone(f)) return GuessResult.alreadyDone;
    if (excluded || (f == Field.artist && !askArtist) || (f == Field.album && !askAlbum)) {
      return GuessResult.alreadyDone;
    }
    final v = _norm(value);
    bool ok;
    switch (f) {
      case Field.song:
        ok = v == _norm(track.name);
        if (ok) songOk = true;
      case Field.artist:
        ok = track.artists.any((a) => _norm(a) == v);
        if (ok) artistOk = true;
      case Field.album:
        ok = v == _norm(track.album);
        if (ok) albumOk = true;
      case Field.year:
        yearGuess = value.trim();
        yearPoints = YearScoring.pointsFor(value, track.year ?? '');
        return yearPoints > 0 ? GuessResult.correct : GuessResult.wrong;
    }
    if (!ok) wrongGuesses++;
    return ok ? GuessResult.correct : GuessResult.wrong;
  }

  void giveUp() => gaveUp = true;
}

/// A whole game: the shuffled song order and every round played so far.
class GameSession {
  final PlaylistInfo playlist;
  final bool advanced;
  final HardcoreRules? hardcore;
  final List<Track> order;

  /// Languages you don't want to be scored on, and whether to skip those
  /// songs completely (otherwise they play unscored).
  final Set<Script> excludedScripts;
  final bool skipExcluded;
  final List<GameRound> rounds = [];
  int index = 0;

  GameSession({
    required this.playlist,
    required List<Track> tracks,
    required this.advanced,
    this.hardcore,
    this.excludedScripts = const {},
    this.skipExcluded = false,
    Random? random,
  }) : order = (tracks
            .where((t) => t.isPlayable)
            .where((t) => !skipExcluded || t.scripts.intersection(excludedScripts).isEmpty)
            .toList()
          ..shuffle(random)) {
    if (order.isNotEmpty) _startRound();
  }

  GameRound get current => rounds.last;
  bool get hasNext => index < order.length - 1;

  void _startRound() {
    final t = order[index];
    final hit = t.scripts.intersection(excludedScripts);
    rounds.add(GameRound(t,
        askYear: advanced && t.year != null,
        excludedLanguage: hit.isEmpty
            ? null
            : (hit.toList()..sort((a, b) => a.index.compareTo(b.index))).first.short));
  }

  /// Makes a guess on the current song, applying hardcore rules.
  GuessResult guess(Field f, String value) {
    final r = current;
    final res = r.guess(f, value);
    final h = hardcore;
    if (h != null && res == GuessResult.wrong && f != Field.year &&
        !r.finished && r.wrongGuesses >= h.maxWrongGuesses) {
      r.outOfGuesses = true;
      if (_deservesPenalty(r, h)) r.penalty = true;
    }
    return res;
  }

  /// Wrong guesses left on this song (hardcore only).
  int? get guessesLeft {
    final h = hardcore;
    if (h == null) return null;
    return (h.maxWrongGuesses - current.wrongGuesses).clamp(0, h.maxWrongGuesses);
  }

  /// Giving up in hardcore mode also means listening to the song.
  void giveUp() {
    current.giveUp();
    final h = hardcore;
    if (h != null && _deservesPenalty(current, h)) current.penalty = true;
  }

  /// Whether you may move on to the next song. In hardcore you can't skip a
  /// song you haven't dealt with: get it right, run out of guesses or give up
  /// first (and then serve any listening penalty). Unscored songs can be skipped.
  bool get canMoveOn {
    final r = current;
    if (!r.canMoveOn) return false;
    return hardcore == null || r.excluded || r.finished;
  }

  static bool _deservesPenalty(GameRound r, HardcoreRules h) =>
      r.excluded ? false : h.superHard ? !r.allRight : !r.anyCorrect;

  /// Moves to the next song. Returns false when the playlist is finished.
  /// Callers check [canMoveOn] first; skipping an unresolved hardcore song
  /// is not allowed.
  bool next() {
    if (!hasNext) return false;
    if (!canMoveOn) throw StateError('Hardcore: finish this song before moving on');
    index++;
    _startRound();
    return true;
  }

  int get totalPoints => rounds.fold(0, (s, r) => s + r.points);
  int get maxPoints => rounds.fold(0, (s, r) => s + r.maxPoints);
  int get hintsUsed => rounds.where((r) => r.hintUsed).length;
  int get giveUps => rounds.where((r) => r.gaveUp && !r.excluded).length;
  int get unscored => rounds.where((r) => r.excluded).length;
  int get penalties => rounds.where((r) => r.penalty).length;
  int get perfectSongs => rounds.where((r) => r.perfect).length;
}
