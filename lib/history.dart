import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'game.dart';

/// A finished game, saved for the history screen.
class GameRecord {
  final DateTime date;
  final String playlistId;
  final String playlistName;
  final int points;
  final int maxPoints;
  final int songs;
  final int perfect;
  final int hints;
  final int giveUps;
  final int penalties;
  final bool advanced;
  final bool hardcore;
  final bool superHard;

  const GameRecord({
    required this.date,
    required this.playlistId,
    required this.playlistName,
    required this.points,
    required this.maxPoints,
    required this.songs,
    required this.perfect,
    required this.hints,
    required this.giveUps,
    required this.penalties,
    required this.advanced,
    required this.hardcore,
    required this.superHard,
  });

  factory GameRecord.fromSession(GameSession g) => GameRecord(
        date: DateTime.now(),
        playlistId: g.playlist.id,
        playlistName: g.playlist.name,
        points: g.totalPoints,
        maxPoints: g.maxPoints,
        songs: g.rounds.length,
        perfect: g.perfectSongs,
        hints: g.hintsUsed,
        giveUps: g.giveUps,
        penalties: g.penalties,
        advanced: g.advanced,
        hardcore: g.hardcore != null,
        superHard: g.hardcore?.superHard ?? false,
      );

  /// Share of the possible points you got, 0..1.
  double get accuracy => maxPoints == 0 ? 0 : points / maxPoints;

  String get modeLabel => [
        if (superHard) 'Super hard' else if (hardcore) 'Hardcore',
        if (advanced) 'Year',
      ].join(' · ');

  Map<String, dynamic> toJson() => {
        'd': date.millisecondsSinceEpoch, 'id': playlistId, 'n': playlistName,
        'p': points, 'm': maxPoints, 's': songs, 'pf': perfect, 'h': hints,
        'g': giveUps, 'pe': penalties, 'a': advanced, 'hc': hardcore, 'sh': superHard,
      };

  factory GameRecord.fromJson(Map<String, dynamic> j) => GameRecord(
        date: DateTime.fromMillisecondsSinceEpoch(j['d'] as int),
        playlistId: j['id'] as String,
        playlistName: j['n'] as String,
        points: j['p'] as int,
        maxPoints: j['m'] as int,
        songs: j['s'] as int,
        perfect: j['pf'] as int,
        hints: j['h'] as int,
        giveUps: j['g'] as int,
        penalties: j['pe'] as int,
        advanced: j['a'] as bool,
        hardcore: j['hc'] as bool,
        superHard: j['sh'] as bool,
      );
}

/// Saved games, newest first.
class GameHistory {
  static const _key = 'history';
  static const maxRecords = 300;

  static Future<List<GameRecord>> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    if (raw == null) return [];
    final List list;
    try {
      list = jsonDecode(raw) as List;
    } catch (_) {
      return [];
    }
    final out = <GameRecord>[];
    for (final e in list) {
      try {
        out.add(GameRecord.fromJson(e as Map<String, dynamic>));
      } catch (_) {
        // Skip a damaged entry, keep the rest.
      }
    }
    return out;
  }

  /// Saves a game. Returns true if it's a new best score for that playlist.
  static Future<bool> add(GameRecord r) async {
    final all = await load();
    final prevBest = bestFor(all, r.playlistId);
    all.insert(0, r);
    _trim(all);
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(all.map((e) => e.toJson()).toList()));
    return prevBest != null && r.points > prevBest.points;
  }

  /// Drops the oldest games over the limit, but never a playlist's best one.
  static void _trim(List<GameRecord> all) {
    if (all.length <= maxRecords) return;
    final best = <String, GameRecord>{};
    for (final r in all) {
      final b = best[r.playlistId];
      if (b == null || r.points > b.points) best[r.playlistId] = r;
    }
    for (var i = all.length - 1; i >= 0 && all.length > maxRecords; i--) {
      if (!identical(best[all[i].playlistId], all[i])) all.removeAt(i);
    }
  }

  static GameRecord? bestFor(List<GameRecord> all, String playlistId) {
    GameRecord? best;
    for (final r in all) {
      if (r.playlistId == playlistId && (best == null || r.points > best.points)) best = r;
    }
    return best;
  }

  static Future<void> clear() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_key);
  }
}
