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

/// Music files in folders you pick on this device. Each folder is a playlist.
class FilesSource {
  static const _kFolders = 'music_folders';
  List<String> folders = [];

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    folders = p.getStringList(_kFolders) ?? [];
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
  Future<List<Track>> tracks(PlaylistInfo p, {void Function(int, int)? onProgress}) async {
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
    return out;
  }
}

List<String> listMusicFiles(List<String> dirs) {
  final exts = supportedFileExtensions.map((e) => e.toLowerCase()).toList();
  final out = <String>[];
  for (final d in dirs) {
    final dir = Directory(d);
    if (!dir.existsSync()) continue;
    try {
      for (final e in dir.listSync(recursive: true, followLinks: false)) {
        if (e is File) {
          final l = e.path.toLowerCase();
          if (exts.any(l.endsWith) && !l.contains('${Platform.pathSeparator}.')) out.add(e.path);
        }
      }
    } catch (_) {}
  }
  out.sort();
  return out;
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
  for (final path in paths) {
    final file = File(path);
    final fileName = path.split(RegExp(r'[\\/]')).last;
    final baseName = fileName.contains('.') ? fileName.substring(0, fileName.lastIndexOf('.')) : fileName;
    String title = baseName;
    List<String> artists = [];
    String album = '';
    String? year;
    String? cover;
    int duration = 0;
    try {
      final m = readMetadata(file, getImage: true);
      if ((m.title ?? '').trim().isNotEmpty) title = m.title!.trim();
      artists = splitArtists(m.artist ?? m.albumArtist);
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
      // Unreadable tags: fall back to the file name.
    }
    out.add({
      'path': path,
      'title': title,
      'artists': artists.isEmpty ? ['Unknown artist'] : artists,
      'album': album,
      'year': year,
      'cover': cover,
      'duration': duration,
    });
  }
  return out;
}
