import 'dart:convert';

import 'package:http/http.dart' as http;

/// Info found online for a song whose file tags are incomplete.
class OnlineInfo {
  final List<String> artists;
  final String? album;
  final String? year;
  final String? coverUrl;
  const OnlineInfo({required this.artists, this.album, this.year, this.coverUrl});

  Map<String, dynamic> toJson() => {'a': artists, 'al': album, 'y': year, 'c': coverUrl};
  factory OnlineInfo.fromJson(Map<String, dynamic> j) => OnlineInfo(
        artists: (j['a'] as List).cast<String>(),
        album: j['al'] as String?,
        year: j['y'] as String?,
        coverUrl: j['c'] as String?,
      );
}

String _norm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), '')
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

/// Looks songs up on MusicBrainz, the free open music database
/// (covers come from the Cover Art Archive). Only confident matches are used.
class MusicBrainz {
  final http.Client client;
  final Duration gap;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  MusicBrainz({http.Client? client, this.gap = const Duration(milliseconds: 1100)})
      : client = client ?? http.Client();

  /// MusicBrainz asks apps to send at most one request per second.
  Future<void> _wait() async {
    final next = _last.add(gap);
    final now = DateTime.now();
    if (next.isAfter(now)) await Future.delayed(next.difference(now));
    _last = DateTime.now();
  }

  Future<OnlineInfo?> lookup(String title, String? artist) async {
    String q(String s) => s.replaceAll('"', ' ').replaceAll('\\', ' ');
    final query = 'recording:"${q(title)}"${artist != null ? ' AND artist:"${q(artist)}"' : ''}';
    Future<http.Response> ask() => client.get(
      Uri.https('musicbrainz.org', '/ws/2/recording', {'query': query, 'fmt': 'json', 'limit': '10'}),
      headers: {'User-Agent': 'Spotiguess/1.7 (personal song guessing game)', 'Accept': 'application/json'},
    ).timeout(const Duration(seconds: 15));
    bool busy(int status) => status == 429 || status >= 500;
    await _wait();
    var res = await ask();
    if (busy(res.statusCode)) {
      await Future.delayed(gap * 2);
      await _wait();
      res = await ask();
    }
    // Busy is not the same as "not found": the caller tries again next time.
    if (busy(res.statusCode)) throw http.ClientException('MusicBrainz answered ${res.statusCode}');
    if (res.statusCode != 200) return null;
    final recs = ((jsonDecode(utf8.decode(res.bodyBytes)) as Map)['recordings'] as List?) ?? const [];
    final wantTitle = _norm(title);
    final wantArtist = artist == null ? null : _norm(artist);
    for (final r in recs) {
      final m = r as Map<String, dynamic>;
      if (((m['score'] as num?) ?? 0) < 90) continue;
      if (_norm((m['title'] as String?) ?? '') != wantTitle) continue;
      final credits = ((m['artist-credit'] as List?) ?? const [])
          .map((c) => ((c as Map)['name'] as String?)?.trim() ?? '')
          .where((n) => n.isNotEmpty)
          .toList();
      if (wantArtist != null && !credits.any((c) => _norm(c) == wantArtist)) continue;
      // Prefer an official album release, then the earliest one.
      final releases = ((m['releases'] as List?) ?? const []).cast<Map<String, dynamic>>().toList();
      int rank(Map<String, dynamic> rel) {
        final group = (rel['release-group'] as Map?) ?? const {};
        var score = 0;
        if (rel['status'] == 'Official') score -= 2;
        if (group['primary-type'] == 'Album') score -= 2;
        if (((group['secondary-types'] as List?) ?? const []).contains('Compilation')) score += 3;
        return score;
      }
      releases.sort((a, b) {
        final c = rank(a).compareTo(rank(b));
        if (c != 0) return c;
        return ((a['date'] as String?) ?? '9999').compareTo((b['date'] as String?) ?? '9999');
      });
      final rel = releases.isEmpty ? null : releases.first;
      final date = (m['first-release-date'] as String?) ?? (rel?['date'] as String?);
      final year = date != null && date.length >= 4 && int.tryParse(date.substring(0, 4)) != null
          ? date.substring(0, 4)
          : null;
      return OnlineInfo(
        artists: credits,
        album: (rel?['title'] as String?)?.trim(),
        year: year,
        coverUrl: rel == null ? null : 'https://coverartarchive.org/release/${rel['id']}/front-500',
      );
    }
    return null;
  }
}

/// "Artist - Title" style file names, used when a file has no tags.
/// Track numbers in front are dropped, but only when they look like one: a
/// number that may belong to the name ("99 Problems", "50 Cent - ...") stays,
/// unless [trackNumbers] says the files in this folder are numbered.
({String? artist, String title}) parseFileName(String baseName, {bool trackNumbers = false}) {
  final number = trackNumbers
      ? RegExp(r'^\d{1,3}[\s.\-_]+')
      : RegExp(r'^(?:0\d{1,2}[\s.\-_]+|\d{1,3}(?:\s*[._](?!\d)\s*|\s+-\s+))');
  final cleaned = baseName.replaceFirst(number, '').trim();
  final i = cleaned.indexOf(' - ');
  if (i > 0) {
    return (artist: cleaned.substring(0, i).trim(), title: cleaned.substring(i + 3).trim());
  }
  return (artist: null, title: cleaned.isEmpty ? baseName : cleaned);
}
