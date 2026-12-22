import 'language.dart';

/// A song from a playlist or Liked Songs.
class Track {
  final String uri;
  final String name;
  final List<String> artists;
  final String album;
  final String? year;
  final String? coverUrl;
  final bool isLocal;
  final int durationMs;

  /// Position in the playlist (used to play local files through the playlist).
  final int position;

  /// Where to play it from, for music files and servers (file path or URL).
  final String? mediaUrl;

  /// False when Spotify says the song can't be played in your country.
  final bool isPlayable;

  const Track({
    required this.uri,
    required this.name,
    required this.artists,
    required this.album,
    required this.year,
    required this.coverUrl,
    required this.isLocal,
    required this.durationMs,
    required this.position,
    this.isPlayable = true,
    this.mediaUrl,
  });

  String get artistText => artists.join(', ');

  static const unknownArtist = 'Unknown artist';

  bool get hasArtist => artists.any((a) => a.trim().isNotEmpty && a != unknownArtist);
  bool get hasAlbum => album.trim().isNotEmpty;

  /// Writing systems used in the song's name, artists and album.
  Set<Script> get scripts => detectScripts('$name ${artists.join(' ')} $album');

  Map<String, dynamic> toCache() => {
        'u': uri, 'n': name, 'a': artists, 'al': album, 'y': year,
        'c': coverUrl, 'l': isLocal, 'd': durationMs, 'p': position, 'pl': isPlayable, 'm': mediaUrl,
      };

  factory Track.fromCache(Map<String, dynamic> j) => Track(
        uri: j['u'] as String,
        name: j['n'] as String,
        artists: (j['a'] as List).cast<String>(),
        album: j['al'] as String,
        year: j['y'] as String?,
        coverUrl: j['c'] as String?,
        isLocal: j['l'] as bool,
        durationMs: j['d'] as int,
        position: j['p'] as int,
        isPlayable: j['pl'] as bool? ?? true,
        mediaUrl: j['m'] as String?,
      );

  static Track? fromJson(Map<String, dynamic>? t, int position) {
    if (t == null) return null;
    if (t['type'] != null && t['type'] != 'track') return null; // skip podcasts
    final name = (t['name'] as String?)?.trim() ?? '';
    final uri = t['uri'] as String? ?? '';
    if (name.isEmpty || uri.isEmpty) return null;
    final artists = ((t['artists'] as List?) ?? const [])
        .map((a) => ((a as Map)['name'] as String?)?.trim() ?? '')
        .where((n) => n.isNotEmpty)
        .toList();
    final album = (t['album'] as Map?) ?? const {};
    final release = album['release_date'] as String?;
    final images = (album['images'] as List?) ?? const [];
    return Track(
      uri: uri,
      name: name,
      artists: artists,
      album: (album['name'] as String?)?.trim() ?? '',
      year: (release != null && release.length >= 4 && release != '0000')
          ? release.substring(0, 4)
          : null,
      coverUrl: images.isNotEmpty ? (images.first as Map)['url'] as String? : null,
      isLocal: t['is_local'] == true,
      durationMs: (t['duration_ms'] as num?)?.toInt() ?? 0,
      position: position,
      isPlayable: t['is_local'] == true || t['is_playable'] != false,
    );
  }
}

/// A playlist the player can pick. Liked Songs is a special entry.
class PlaylistInfo {
  final String id;
  final String name;
  final int? trackCount;
  final String? imageUrl;
  final bool isLiked;

  /// Changes whenever the playlist changes; used to reuse cached songs.
  final String? snapshotId;

  const PlaylistInfo({
    required this.id,
    required this.name,
    this.trackCount,
    this.imageUrl,
    this.isLiked = false,
    this.snapshotId,
  });

  static const liked = PlaylistInfo(id: 'liked', name: 'Liked Songs', isLiked: true);

  String get contextUri => 'spotify:playlist:$id';
}

/// A Spotify Connect device (phone, computer, speaker...).
class SpotifyDevice {
  final String id;
  final String name;
  final String type;
  final bool isActive;
  final bool isRestricted;

  const SpotifyDevice({
    required this.id,
    required this.name,
    required this.type,
    required this.isActive,
    required this.isRestricted,
  });

  factory SpotifyDevice.fromJson(Map<String, dynamic> j) => SpotifyDevice(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? 'Unknown device',
        type: j['type'] as String? ?? 'Unknown',
        isActive: j['is_active'] == true,
        isRestricted: j['is_restricted'] == true,
      );
}

/// The answer lists the dropdowns use, built from a playlist's songs
/// (local files included, using their tags).
class GuessLibrary {
  final List<String> songs;
  final List<String> artists;
  final List<String> albums;
  final List<String> years;

  const GuessLibrary(this.songs, this.artists, this.albums, this.years);

  factory GuessLibrary.fromTracks(List<Track> tracks) {
    List<String> uniq(Iterable<String> xs) {
      final seen = <String, String>{};
      for (final x in xs) {
        final v = x.trim();
        if (v.isEmpty) continue;
        seen.putIfAbsent(v.toLowerCase(), () => v);
      }
      final list = seen.values.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      return list;
    }

    return GuessLibrary(
      uniq(tracks.map((t) => t.name)),
      uniq(tracks.expand((t) => t.artists).where((a) => a != Track.unknownArtist)),
      uniq(tracks.map((t) => t.album)),
      uniq(tracks.map((t) => t.year ?? '')),
    );
  }
}

/// What's playing right now in whichever player the game uses.
class PlaybackState {
  final bool isPlaying;
  final int progressMs;
  final int? durationMs;
  final String? uri;

  /// The song's original address when Spotify plays a regional copy of it.
  final String? linkedFromUri;

  /// Spotify's repeat mode ('off', 'context' or 'track'); null if unknown.
  final String? repeatState;

  const PlaybackState({
    required this.isPlaying,
    required this.progressMs,
    this.durationMs,
    this.uri,
    this.linkedFromUri,
    this.repeatState,
  });

  /// Whether this is [t] playing. Unknown when nothing is playing, so that
  /// counts as yes: only a clearly different song is a no. Spotify can write
  /// a local file's address in different ways, so for those any local file
  /// counts, but a song from Spotify's catalogue doesn't.
  bool isPlayingTrack(Track t) =>
      uri == null || uri == t.uri || linkedFromUri == t.uri ||
      (t.isLocal && !uri!.startsWith('spotify:track:'));
}
