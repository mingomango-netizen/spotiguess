import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../game.dart';
import 'device_picker.dart';
import 'game_screen.dart';

/// Shows what was loaded from the playlist and starts a game.
class PlaylistScreen extends StatefulWidget {
  const PlaylistScreen({super.key});

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  Future<void> _start() async {
    final s = context.read<AppState>();
    if (s.tracks.isEmpty) return;
    if (s.source == SourceKind.spotify && s.selectedDeviceId == null) {
      await showDevicePicker(context);
      if (s.selectedDeviceId == null || !mounted) return;
    }
    final session = GameSession(
        playlist: s.selectedPlaylist!, tracks: s.tracks, advanced: s.advanced,
        hardcore: s.hardcoreRules);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => GameScreen(session: session)));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final p = s.selectedPlaylist;
    final lib = s.library;
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(p?.name ?? ''),
          bottom: lib == null
              ? null
              : TabBar(isScrollable: true, tabs: [
                  Tab(text: 'Songs ${lib.songs.length}'),
                  Tab(text: 'Artists ${lib.artists.length}'),
                  Tab(text: 'Albums ${lib.albums.length}'),
                  Tab(text: 'Years ${lib.years.length}'),
                ]),
        ),
        body: s.loadingTracks
            ? const Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  _LoadingText(),
                ]),
              )
            : s.tracksError != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text('Couldn\'t load this playlist:\n${s.tracksError}',
                            textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(
                            onPressed: () => s.selectPlaylist(p!), child: const Text('Retry')),
                      ]),
                    ),
                  )
                : Column(children: [
                    _Summary(tracks: s.tracks),
                    SwitchListTile(
                      title: const Text('Advanced: guess the album year'),
                      subtitle: const Text('2 points for the exact year, 1 if within 2 years'),
                      value: s.advanced,
                      onChanged: s.setAdvanced,
                    ),
                    SwitchListTile(
                      title: const Text('Hardcore mode'),
                      subtitle: Text(s.hardcore
                          ? 'Miss ${s.hardcoreGuesses} times without getting ${s.superHard ? 'all 3' : 'at least 1'} right (or give up) and you listen to the song, up to ${s.hardcoreCapMinutes} min'
                          : 'Run out of guesses and you have to listen to the song'),
                      value: s.hardcore,
                      onChanged: (v) => s.setHardcore(on: v),
                    ),
                    if (s.hardcore) const _HardcoreSettings(),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: s.tracks.isEmpty ? null : _start,
                          icon: const Icon(Icons.play_arrow),
                          label: Text(s.source == SourceKind.spotify
                              ? 'Start game on ${s.selectedDevice?.name ?? 'a device'}'
                              : 'Start game'),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Divider(height: 1),
                    Expanded(
                      child: lib == null
                          ? const SizedBox()
                          : TabBarView(children: [
                              _NameList(lib.songs),
                              _NameList(lib.artists),
                              _NameList(lib.albums),
                              _NameList(lib.years),
                            ]),
                    ),
                  ]),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  final List<Track> tracks;
  const _Summary({required this.tracks});

  @override
  Widget build(BuildContext context) {
    final local = tracks.where((t) => t.isLocal).length;
    final noYear = tracks.where((t) => t.year == null).length;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Text(
        '${tracks.length} songs loaded'
        '${local > 0 ? ', including $local of your own (local) files' : ''}.'
        '${noYear > 0 ? ' $noYear have no year, so they\'ll skip the year question.' : ''}\n'
        'Below are the answers the dropdowns will offer.',
      ),
    );
  }
}

class _NameList extends StatelessWidget {
  final List<String> items;
  const _NameList(this.items);

  @override
  Widget build(BuildContext context) => ListView.builder(
        itemCount: items.length,
        itemBuilder: (_, i) => ListTile(dense: true, title: Text(items[i])),
      );
}

class _LoadingText extends StatelessWidget {
  const _LoadingText();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final label = s.loadPhase ?? 'Loading songs';
    return Text(s.loadTotal > 0 ? '$label... ${s.loadDone} of ${s.loadTotal}' : '$label...',
        textAlign: TextAlign.center);
  }
}

class _HardcoreSettings extends StatelessWidget {
  const _HardcoreSettings();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    Widget stepper(String label, String value, VoidCallback? minus, VoidCallback? plus) => Row(
          children: [
            Expanded(child: Text(label)),
            IconButton(onPressed: minus, icon: const Icon(Icons.remove_circle_outline)),
            SizedBox(width: 64, child: Text(value, textAlign: TextAlign.center)),
            IconButton(onPressed: plus, icon: const Icon(Icons.add_circle_outline)),
          ],
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 0, 16, 8),
      child: Column(children: [
        stepper(
          'Wrong guesses allowed',
          '${s.hardcoreGuesses}',
          s.hardcoreGuesses > 1 ? () => s.setHardcore(guesses: s.hardcoreGuesses - 1) : null,
          s.hardcoreGuesses < 10 ? () => s.setHardcore(guesses: s.hardcoreGuesses + 1) : null,
        ),
        stepper(
          'Listen for at most',
          '${s.hardcoreCapMinutes} min',
          s.hardcoreCapMinutes > 1 ? () => s.setHardcore(capMinutes: s.hardcoreCapMinutes - 1) : null,
          s.hardcoreCapMinutes < 20 ? () => s.setHardcore(capMinutes: s.hardcoreCapMinutes + 1) : null,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Super hard mode'),
          subtitle: const Text('You need song, artist AND album to escape. Otherwise 1 right answer is enough.'),
          value: s.superHard,
          onChanged: (v) => s.setHardcore(superHardOn: v),
        ),
      ]),
    );
  }
}
