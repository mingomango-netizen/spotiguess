import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';
import 'musicbrainz.dart';

/// Music files in folders you pick on this device. Each folder is a playlist.
class FilesSource {
  static const _kFolders = 'music_folders';
  static const _notFound = 'not found';
  List<String> folders = [];

  /// Look up missing artist/album/year/cover online (MusicBrainz).
  bool lookupOnline = true;
  MusicBrainz musicBrainz = MusicBrainz();

  Future<void> setLookupOnline(bool v) async {
    lookupOnline = v;
    (await SharedPreferences.getInstance()).setBool('files_lookup', v);
  }

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    folders = p.getStringList(_kFolders) ?? [];
    lookupOnline = p.getBool('files_lookup') ?? true;
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_kFolders, folders);
  }

  /// Asks for permission to read music (Android) and lets you pick a folder.
  Future<String?> addFolder() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      final audio = await Permission.audio.request();
      if (!audio.isGranted) {
        // Android 12 and older use the storage permission instead.
        final storage = await Permission.storage.request();
        if (!storage.isGranted && !audio.isGranted) {
          throw Exception('Spotiguess needs permission to read your music files.');
        }
      }
    }
    final dir = await FilePicker.getDirectoryPath(dialogTitle: 'Pick a music folder');
    if (dir == null) return null;
    if (!folders.contains(dir)) {
      folders.add(dir);
      await _save();
    }
    return dir;
  }

  Future<void> removeFolder(String dir) async {
    folders.remove(dir);
    await _save();
  }

  static String folderName(String dir) {
    final parts = dir.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty).toList();
    return parts.isEmpty ? dir : parts.last;
  }

  List<PlaylistInfo> playlists() => [
        if (folders.length > 1)
          const PlaylistInfo(id: 'files:all', name: 'All my music files'),
        for (final f in folders) PlaylistInfo(id: 'files:$f', name: folderName(f)),
      ];

  /// Reads every music file's tags (title, artist, album, year, cover).
  /// Runs in the background so the app stays smooth.
  Future<List<Track>> tracks(PlaylistInfo p,
      {void Function(int, int)? onProgress, void Function(String)? onPhase}) async {
    final dirs = p.id == 'files:all' ? List.of(folders) : [p.id.substring('files:'.length)];
    final cache = await getApplicationCacheDirectory();
    final coverDir = Directory('${cache.path}${Platform.pathSeparator}covers');
    await coverDir.create(recursive: true);

    final paths = await Isolate.run(() => listMusicFiles(dirs));
    onProgress?.call(0, paths.length);
    final out = <Track>[];
    const chunk = 40;
    for (var i = 0; i < paths.length; i += chunk) {
      final part = paths.sublist(i, (i + chunk).clamp(0, paths.length));
      final coverPath = coverDir.path;
      final maps = await Isolate.run(() => readTagsForPaths(part, coverPath));
      for (final m in maps) {
        out.add(Track(
          uri: 'file:${m['path']}',
          mediaUrl: m['path'] as String,
          name: m['title'] as String,
          artists: (m['artists'] as List).cast<String>(),
          album: m['album'] as String,
          year: m['year'] as String?,
          coverUrl: m['cover'] as String?,
          isLocal: false,
          durationMs: m['duration'] as int,
          position: out.length,
        ));
      }
      onProgress?.call(out.length, paths.length);
    }
    if (lookupOnline) await _fillFromOnline(out, onProgress: onProgress, onPhase: onPhase);
    return out;
  }

  /// For songs missing artist, album or year: try to find them online.
  /// Results (including "not found") are remembered, so each file is only
  /// looked up once.
  Future<void> _fillFromOnline(List<Track> tracks,
      {void Function(int, int)? onProgress, void Function(String)? onPhase}) async {
    final prefs = await SharedPreferences.getInstance();
    final missing = [
      for (var i = 0; i < tracks.length; i++)
        if (!tracks[i].hasArtist || !tracks[i].hasAlbum || tracks[i].year == null) i
    ];
    if (missing.isEmpty) return;
    onPhase?.call('Looking up missing song info online');
    var done = 0;
    var networkDown = false;
    for (final i in missing) {
      final t = tracks[i];
      final key = 'mb_${md5.convert(utf8.encode(t.uri))}';
      OnlineInfo? info;
      var cached = prefs.getString(key);
      // Older versions also saved this when MusicBrainz was just busy.
      if (cached == 'none') cached = null;
      if (cached != null) {
        if (cached != _notFound) info = OnlineInfo.fromJson(jsonDecode(cached) as Map<String, dynamic>);
      } else if (!networkDown) {
        try {
          info = await musicBrainz.lookup(t.name, t.hasArtist ? t.artists.first : null);
          await prefs.setString(key, info == null ? _notFound : jsonEncode(info.toJson()));
        } catch (_) {
          networkDown = true; // offline or busy: stop trying, use what the files have
        }
      }
      if (info != null) tracks[i] = mergeOnline(t, info);
      onProgress?.call(++done, missing.length);
    }
  }
}

/// Fills only the parts the file was missing; file tags always win.
Track mergeOnline(Track t, OnlineInfo i) => Track(
      uri: t.uri,
      mediaUrl: t.mediaUrl,
      name: t.name,
      artists: t.hasArtist || i.artists.isEmpty ? t.artists : i.artists,
      album: t.hasAlbum ? t.album : (i.album ?? ''),
      year: t.year ?? i.year,
      coverUrl: t.coverUrl ?? i.coverUrl,
      isLocal: t.isLocal,
      durationMs: t.durationMs,
      position: t.position,
      isPlayable: t.isPlayable,
    );

/// Files the tag reader accepts that are nearly always videos.
const _videoExtensions = {'.mp4', '.mov', '.mkv'};

List<String> listMusicFiles(List<String> dirs) {
  final exts = supportedFileExtensions
      .map((e) => e.toLowerCase())
      .where((e) => !_videoExtensions.contains(e))
      .toList();
  final out = <String>{}; // a set, because added folders can overlap
  void walk(Directory dir) {
    final List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } catch (_) {
      return; // a folder we may not read: skip just that one
    }
    for (final e in entries) {
      if (e is Directory) {
        walk(e);
      } else if (e is File) {
        final l = e.path.toLowerCase();
        if (exts.any(l.endsWith) && !l.contains('${Platform.pathSeparator}.')) out.add(e.path);
      }
    }
  }

  for (final d in dirs) {
    walk(Directory(d));
  }
  return out.toList()..sort();
}

/// Whether the files in this folder start with track numbers ("01 Title"),
/// so "12 Title" next to them is track 12 and not part of the name.
bool _hasTrackNumbers(Directory dir) {
  try {
    return dir.listSync(followLinks: false).any(
        (e) => e is File && RegExp(r'^0\d[\s.\-_]').hasMatch(e.path.split(RegExp(r'[\\/]')).last));
  } catch (_) {
    return false;
  }
}

/// Splits "A; B" or "A / B" style tags into separate artists.
List<String> splitArtists(String? raw) {
  if (raw == null) return [];
  return raw
      .split(RegExp(r'\s*;\s*|\s+/\s+|\u0000'))
      .map((a) => a.trim())
      .where((a) => a.isNotEmpty)
      .toList();
}

List<Map<String, Object?>> readTagsForPaths(List<String> paths, String coverDir) {
  final out = <Map<String, Object?>>[];
  final numbered = <String, bool>{};
  for (final path in paths) {
    final file = File(path);
    final fileName = path.split(RegExp(r'[\\/]')).last;
    final baseName = fileName.contains('.') ? fileName.substring(0, fileName.lastIndexOf('.')) : fileName;
    final parsed = parseFileName(baseName,
        trackNumbers: numbered.putIfAbsent(file.parent.path, () => _hasTrackNumbers(file.parent)));
    String title = parsed.title;
    List<String> artists = [];
    String album = '';
    String? year;
    String? cover;
    int duration = 0;
    try {
      final m = readMetadata(file, getImage: true);
      if ((m.title ?? '').trim().isNotEmpty) title = m.title!.trim();
      artists = splitArtists(m.artist ?? m.albumArtist);
      if (artists.isEmpty && parsed.artist != null && (m.title ?? '').trim().isEmpty) {
        artists = [parsed.artist!];
      }
      album = (m.album ?? '').trim();
      final y = m.year?.year;
      if (y != null && y > 1000) year = '$y';
      duration = m.duration?.inMilliseconds ?? 0;
      if (m.pictures.isNotEmpty) {
        final pic = m.pictures.first;
        final name = md5.convert(utf8.encode(path)).toString();
        final ext = pic.mimetype.contains('png') ? 'png' : 'jpg';
        final f = File('$coverDir${Platform.pathSeparator}$name.$ext');
        if (!f.existsSync()) f.writeAsBytesSync(pic.bytes);
        cover = 'file://${f.path}';
      }
    } catch (_) {
      // Unreadable tags: fall back to the file name ("Artist - Title").
      if (parsed.artist != null) artists = [parsed.artist!];
    }
    out.add({
      'path': path,
      'title': title,
      'artists': artists.isEmpty ? [Track.unknownArtist] : artists,
      'album': album,
      'year': year,
      'cover': cover,
      'duration': duration,
    });
  }
  return out;
}
