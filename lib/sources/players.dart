import 'dart:io';

import 'package:audioplayers/audioplayers.dart';

import '../models.dart';
import '../services/spotify_api.dart';

/// Plays the game's songs. Spotify controls your Spotify app; the built-in
/// player plays music files and server streams inside Spotiguess itself
/// (with no notification, so nothing gives the song away).
abstract class GamePlayer {
  /// Name shown in "Couldn't play this song" messages.
  String get hint;
  Future<void> play(Track t, PlaylistInfo from);
  Future<void> pause();
  Future<void> resume();
  Future<void> restart();

  /// Loop the current song so it doesn't stop or move on by itself.
  Future<void> setLoop(bool on);
  Future<PlaybackState?> state();
  Future<void> dispose();
}

class SpotifyPlayer implements GamePlayer {
  final SpotifyApi api;
  final String? deviceId;
  final String deviceName;
  SpotifyPlayer(this.api, this.deviceId, this.deviceName);

  @override
  String get hint => 'Is Spotify open on $deviceName?';
  @override
  Future<void> play(Track t, PlaylistInfo from) => api.play(t, from, deviceId);
  @override
  Future<void> pause() => api.pause(deviceId);
  @override
  Future<void> resume() => api.resume(deviceId);
  @override
  Future<void> restart() => api.restart(deviceId);
  @override
  Future<void> setLoop(bool on) => api.setRepeat(on ? 'track' : 'off', deviceId);
  @override
  Future<PlaybackState?> state() => api.playback();
  @override
  Future<void> dispose() async {}
}

class BuiltInPlayer implements GamePlayer {
  final _p = AudioPlayer();
  String? _uri;
  int _seq = 0;

  @override
  String get hint => 'Check that the file or server is still reachable.';

  @override
  Future<void> play(Track t, PlaylistInfo from) async {
    final src = t.mediaUrl;
    if (src == null) throw Exception('This song has no file or stream address.');
    final online = src.startsWith('http://') || src.startsWith('https://');
    // A newer song (or the end of the game) can overtake one still loading.
    final seq = ++_seq;
    _uri = t.uri;
    await _p.stop();
    if (!online && !await File(src).exists()) throw Exception('The music file is missing.');
    if (seq != _seq) return;
    await _p.setReleaseMode(ReleaseMode.loop);
    await _p.setSource(online ? UrlSource(src) : DeviceFileSource(src));
    if (seq != _seq) return;
    await _p.resume();
  }

  @override
  Future<void> pause() => _p.pause();
  @override
  Future<void> resume() => _p.resume();
  @override
  Future<void> restart() => _p.seek(Duration.zero);
  @override
  Future<void> setLoop(bool on) => _p.setReleaseMode(on ? ReleaseMode.loop : ReleaseMode.stop);

  @override
  Future<PlaybackState?> state() async {
    final pos = await _p.getCurrentPosition();
    final dur = await _p.getDuration();
    return PlaybackState(
      isPlaying: _p.state == PlayerState.playing,
      progressMs: pos?.inMilliseconds ?? 0,
      durationMs: dur?.inMilliseconds,
      uri: _uri,
    );
  }

  @override
  Future<void> dispose() async {
    _seq++;
    await _p.stop();
    await _p.dispose();
  }
}
