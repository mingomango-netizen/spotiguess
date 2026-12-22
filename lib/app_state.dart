import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game.dart';
import 'language.dart';
import 'models.dart';
import 'services/spotify_api.dart';
import 'sources/files_source.dart';
import 'sources/players.dart';
import 'sources/subsonic_source.dart';
import 'services/spotify_auth.dart';

/// Everything the screens share: login, playlists, songs and the chosen device.
enum SourceKind { spotify, files, server }

class AppState extends ChangeNotifier {
  final auth = SpotifyAuth();
  late final api = SpotifyApi(auth);
  final files = FilesSource();
  final server = SubsonicSource();

  /// Where the music comes from right now.
  SourceKind source = SourceKind.spotify;

  /// Whether the current source is ready to list playlists.
  bool get sourceReady => switch (source) {
        SourceKind.spotify => isLoggedIn,
        SourceKind.files => files.folders.isNotEmpty,
        SourceKind.server => server.isConfigured,
      };

  Future<void> setSource(SourceKind k) async {
    if (k == source) return;
    source = k;
    playlists = [];
    playlistsError = null;
    loadingPlaylists = false; // whatever was loading belongs to the old source
    notifyListeners();
    (await SharedPreferences.getInstance()).setString('source', k.name);
    if (sourceReady) await loadPlaylists();
  }

  /// A player for a new game, matching the current source.
  GamePlayer newPlayer() => source == SourceKind.spotify
      ? SpotifyPlayer(api, selectedDeviceId, selectedDevice?.name ?? 'your device')
      : BuiltInPlayer();

  Future<void> addFolder() async {
    final d = await files.addFolder();
    if (d != null) await loadPlaylists();
  }

  Future<void> setLookupOnline(bool v) async {
    await files.setLookupOnline(v);
    notifyListeners();
  }

  Future<void> removeFolder(String d) async {
    await files.removeFolder(d);
    await loadPlaylists();
  }

  Future<void> connectServer(String url, String user, String pass) async {
    await server.connect(url, user, pass);
    notifyListeners();
    await loadPlaylists();
  }

  Future<void> disconnectServer() async {
    await server.disconnect();
    if (source == SourceKind.server) {
      playlists = [];
      playlistsError = null;
    }
    notifyListeners();
  }

  bool ready = false;
  String? userName;

  List<PlaylistInfo> playlists = [];
  bool loadingPlaylists = false;
  String? playlistsError;

  PlaylistInfo? selectedPlaylist;
  List<Track> tracks = [];
  GuessLibrary? library;
  bool loadingTracks = false;
  String? tracksError;

  /// Something to know about the loaded songs, e.g. albums that failed.
  String? tracksNote;

  List<SpotifyDevice> devices = [];
  String? selectedDeviceId;
  bool loadingDevices = false;
  String? devicesError;

  static const _kDevice = 'device_id';
  static const _kAdvanced = 'advanced_year';
  static const _kGuideSeen = 'guide_seen';

  /// Advanced mode: also guess the album year.
  bool advanced = false;
  bool guideSeen = false;

  /// Languages not scored, and whether those songs are skipped entirely.
  Set<Script> excludedScripts = {};
  bool skipExcluded = false;

  Future<void> setLanguages(Set<Script> scripts, bool skip) async {
    excludedScripts = scripts;
    skipExcluded = skip;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setStringList('excluded_scripts', scripts.map((e) => e.name).toList());
    await p.setBool('skip_excluded', skip);
  }

  GameSession newGame() => GameSession(
        playlist: selectedPlaylist!,
        tracks: tracks,
        advanced: advanced,
        hardcore: hardcoreRules,
        excludedScripts: excludedScripts,
        skipExcluded: skipExcluded,
      );

  /// Hardcore mode settings.
  bool hardcore = false;
  int hardcoreGuesses = 3;
  int hardcoreCapMinutes = 5;
  bool superHard = false;
  bool hardcoreWholeSong = false;

  Future<void> setHardcore({bool? on, int? guesses, int? capMinutes, bool? superHardOn, bool? wholeSong}) async {
    if (wholeSong != null) hardcoreWholeSong = wholeSong;
    if (on != null) hardcore = on;
    if (superHardOn != null) superHard = superHardOn;
    if (guesses != null) hardcoreGuesses = guesses;
    if (capMinutes != null) hardcoreCapMinutes = capMinutes;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setBool('hardcore', hardcore);
    await p.setInt('hardcore_guesses', hardcoreGuesses);
    await p.setInt('hardcore_cap', hardcoreCapMinutes);
    await p.setBool('super_hard', superHard);
    await p.setBool('hardcore_whole', hardcoreWholeSong);
  }

  HardcoreRules? get hardcoreRules => hardcore
      ? HardcoreRules(
          maxWrongGuesses: hardcoreGuesses,
          // "Whole song": no real cap, just a safety net for endless streams.
          listenCap: hardcoreWholeSong ? const Duration(hours: 3) : Duration(minutes: hardcoreCapMinutes),
          superHard: superHard)
      : null;

  Future<void> setAdvanced(bool v) async {
    advanced = v;
    notifyListeners();
    (await SharedPreferences.getInstance()).setBool(_kAdvanced, v);
  }

  Future<void> markGuideSeen() async {
    guideSeen = true;
    (await SharedPreferences.getInstance()).setBool(_kGuideSeen, true);
  }

  bool get hasClientId => (auth.clientId ?? '').isNotEmpty;
  bool get isLoggedIn => auth.isLoggedIn;

  SpotifyDevice? get selectedDevice {
    for (final d in devices) {
      if (d.id == selectedDeviceId) return d;
    }
    return null;
  }

  Future<void> init() async {
    await auth.load();
    await files.load();
    await server.load();
    final p = await SharedPreferences.getInstance();
    source = SourceKind.values.firstWhere((k) => k.name == p.getString('source'),
        orElse: () => SourceKind.spotify);
    selectedDeviceId = p.getString(_kDevice);
    advanced = p.getBool(_kAdvanced) ?? false;
    guideSeen = p.getBool(_kGuideSeen) ?? false;
    hardcore = p.getBool('hardcore') ?? false;
    hardcoreGuesses = p.getInt('hardcore_guesses') ?? 3;
    hardcoreCapMinutes = p.getInt('hardcore_cap') ?? 5;
    superHard = p.getBool('super_hard') ?? false;
    hardcoreWholeSong = p.getBool('hardcore_whole') ?? false;
    excludedScripts = (p.getStringList('excluded_scripts') ?? [])
        .map((n) => Script.values.where((s) => s.name == n))
        .expand((e) => e)
        .toSet();
    skipExcluded = p.getBool('skip_excluded') ?? false;
    ready = true;
    notifyListeners();
    if (isLoggedIn) {
      await afterLogin();
    } else if (sourceReady) {
      await loadPlaylists();
    }
  }

  Future<void> setClientId(String id) async {
    await auth.setClientId(id);
    notifyListeners();
  }

  Future<void> login() async {
    await auth.login();
    notifyListeners();
    await afterLogin();
  }

  Future<void> afterLogin() async {
    await Future.wait([_loadUserName(), if (sourceReady) loadPlaylists(), loadDevices()]);
  }

  Future<void> _loadUserName() async {
    try {
      userName = await api.displayName();
    } catch (_) {}
    notifyListeners();
  }

  Future<void> logout() async {
    await auth.logout();
    userName = null;
    if (source == SourceKind.spotify) playlists = [];
    tracks = [];
    library = null;
    selectedPlaylist = null;
    devices = [];
    notifyListeners();
  }

  Future<void> loadPlaylists() async {
    loadingPlaylists = true;
    playlistsError = null;
    notifyListeners();
    final forSource = source;
    try {
      final list = switch (forSource) {
        SourceKind.spotify => await api.playlists(),
        SourceKind.files => files.playlists(),
        SourceKind.server => await server.playlists(),
      };
      if (forSource != source) return;
      playlists = list;
    } catch (e) {
      if (forSource != source) return;
      playlistsError = '$e'.replaceFirst('Exception: ', '');
    }
    loadingPlaylists = false;
    notifyListeners();
  }

  /// Loading progress (songs downloaded so far / total), for the loading screen.
  int loadDone = 0;
  int loadTotal = 0;
  String? loadPhase;

  Future<void> selectPlaylist(PlaylistInfo p) async {
    selectedPlaylist = p;
    tracks = [];
    library = null;
    loadingTracks = true;
    tracksError = null;
    tracksNote = null;
    loadDone = 0;
    loadTotal = p.trackCount ?? 0;
    loadPhase = null;
    notifyListeners();
    void progress(int d, int t) {
      if (selectedPlaylist != p) return;
      loadDone = d;
      loadTotal = t;
      notifyListeners();
    }

    if (source != SourceKind.spotify) {
      try {
        final loaded = source == SourceKind.files
            ? await files.tracks(p, onProgress: progress, onPhase: (ph) {
                if (selectedPlaylist != p) return;
                loadPhase = ph;
                loadDone = 0;
                notifyListeners();
              })
            : await server.tracks(p, onProgress: progress);
        if (selectedPlaylist != p) return;
        tracks = loaded;
        final missed = source == SourceKind.server ? server.lastFailed : 0;
        if (missed > 0) {
          tracksNote = '$missed ${missed == 1 ? 'album or folder' : 'albums or folders'} couldn\'t be loaded from the server.';
        }
        library = GuessLibrary.fromTracks(tracks);
      } catch (e) {
        if (selectedPlaylist != p) return;
        tracksError = '$e'.replaceFirst('Exception: ', '');
      }
      loadingTracks = false;
      notifyListeners();
      return;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'tracks_${p.id}';
      // Reuse the saved copy if the playlist hasn't changed since last time.
      final version = p.isLiked ? await api.likedFingerprint() : p.snapshotId;
      final cached = prefs.getString(key);
      List<Track>? loaded;
      if (cached != null && version != null) {
        try {
          final j = jsonDecode(cached) as Map<String, dynamic>;
          if (j['v'] == version) {
            loaded = (j['t'] as List)
                .map((e) => Track.fromCache(e as Map<String, dynamic>))
                .toList();
          }
        } catch (_) {}
      }
      if (loaded == null) {
        loaded = await api.tracks(p, onProgress: progress);
        if (version != null) {
          await prefs.setString(
              key, jsonEncode({'v': version, 't': loaded.map((t) => t.toCache()).toList()}));
        }
      }
      if (selectedPlaylist != p) return; // user picked another playlist meanwhile
      tracks = loaded;
      library = GuessLibrary.fromTracks(tracks);
    } catch (e) {
      if (selectedPlaylist != p) return;
      tracksError = '$e'.replaceFirst('Exception: ', '');
    }
    loadingTracks = false;
    notifyListeners();
  }

  Future<void> loadDevices() async {
    loadingDevices = true;
    devicesError = null;
    notifyListeners();
    try {
      devices = await api.devices();
      // Keep the saved choice if it's still there, otherwise use the active one.
      // Restricted devices can't be controlled by apps, so never pick those.
      final usable = devices.where((d) => !d.isRestricted);
      if (selectedDevice == null && usable.isNotEmpty) {
        selectedDeviceId = usable.firstWhere((d) => d.isActive, orElse: () => usable.first).id;
      }
    } catch (e) {
      devicesError = '$e'.replaceFirst('Exception: ', '');
    }
    loadingDevices = false;
    notifyListeners();
  }

  Future<void> selectDevice(String id) async {
    selectedDeviceId = id;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kDevice, id);
    notifyListeners();
  }
}
