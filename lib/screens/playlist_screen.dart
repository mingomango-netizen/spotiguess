import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../language.dart';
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
    final session = s.newGame();
    if (session.order.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No songs left to play. Check your language settings.')));
      return;
    }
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
                // The settings scroll away with the song lists, so they never
                // push anything off a short screen (hardcore adds several rows).
                : NestedScrollView(
                    headerSliverBuilder: (context, _) => [
                      SliverToBoxAdapter(
                        child: Column(children: [
                          _Summary(tracks: s.tracks, note: s.tracksNote),
                          SwitchListTile(
                            title: const Text('Advanced: guess the album year'),
                            subtitle: const Text('2 points for the exact year, 1 if within 2 years'),
                            value: s.advanced,
                            onChanged: s.setAdvanced,
                          ),
                          SwitchListTile(
                            title: const Text('Hardcore mode'),
                            subtitle: Text(s.hardcore
                                ? 'Miss ${s.hardcoreGuesses} times without getting ${s.superHard ? 'all 3' : 'at least 1'} right (or give up) and you listen to ${s.hardcoreWholeSong ? 'the whole song' : 'the song, up to ${s.hardcoreCapMinutes} min'}'
                                : 'Run out of guesses and you have to listen to the song'),
                            value: s.hardcore,
                            onChanged: (v) => s.setHardcore(on: v),
                          ),
                          if (s.hardcore) const _HardcoreSettings(),
                          ListTile(
                            leading: const Icon(Icons.translate),
                            title: const Text('Languages not scored'),
                            subtitle: Text(s.excludedScripts.isEmpty
                                ? 'None. Tap to leave out songs you can\'t read'
                                : '${s.excludedScripts.map((e) => e.short).join(', ')}'
                                    ' · ${s.skipExcluded ? 'skipped' : 'played, not scored'}'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => showDialog(context: context, builder: (_) => const _LanguageDialog()),
                          ),
                          const Divider(height: 1),
                        ]),
                      ),
                    ],
                    body: lib == null
                        ? const SizedBox()
                        : TabBarView(children: [
                            _NameList(lib.songs),
                            _NameList(lib.artists),
                            _NameList(lib.albums),
                            _NameList(lib.years),
                          ]),
                  ),
        // Pinned to the bottom so it is always reachable, whatever is open above.
        bottomNavigationBar: s.loadingTracks || s.tracksError != null
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: FilledButton.icon(
                    onPressed: s.tracks.isEmpty ? null : _start,
                    icon: const Icon(Icons.play_arrow),
                    label: Text(s.source == SourceKind.spotify
                        ? 'Start game on ${s.selectedDevice?.name ?? 'a device'}'
                        : 'Start game'),
                  ),
                ),
              ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  final List<Track> tracks;
  final String? note;
  const _Summary({required this.tracks, this.note});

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
        '${note == null ? '' : '$note\n'}'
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
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Listen to the whole song'),
          subtitle: const Text('No time limit, however long the song is'),
          value: s.hardcoreWholeSong,
          onChanged: (v) => s.setHardcore(wholeSong: v),
        ),
        if (!s.hardcoreWholeSong)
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

class _LanguageDialog extends StatefulWidget {
  const _LanguageDialog();

  @override
  State<_LanguageDialog> createState() => _LanguageDialogState();
}

class _LanguageDialogState extends State<_LanguageDialog> {
  late Set<Script> _picked;
  late bool _skip;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    _picked = Set.of(s.excludedScripts);
    _skip = s.skipExcluded;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    // How many songs in this playlist use each writing system.
    final counts = <Script, int>{};
    for (final t in s.tracks) {
      for (final sc in t.scripts) {
        counts[sc] = (counts[sc] ?? 0) + 1;
      }
    }
    final order = [...Script.values]..sort((a, b) => (counts[b] ?? 0).compareTo(counts[a] ?? 0));
    return AlertDialog(
      title: const Text('Languages not scored'),
      content: SizedBox(
        width: 400,
        child: ListView(shrinkWrap: true, children: [
          const Text('Songs whose title, artist or album is written in these languages '
              'won\'t be scored and never cause a hardcore penalty. Tip: for Japanese, '
              'tick both Japanese and Chinese/Japanese characters. Romanised titles '
              '(like "Sakura") can\'t be detected.'),
          const SizedBox(height: 8),
          for (final sc in order)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _picked.contains(sc),
              title: Text(sc.label),
              subtitle: Text('${counts[sc] ?? 0} songs in this playlist'),
              onChanged: (v) => setState(() => v == true ? _picked.add(sc) : _picked.remove(sc)),
            ),
          const Divider(),
          RadioGroup<bool>(
            groupValue: _skip,
            onChanged: (v) => setState(() => _skip = v ?? false),
            child: const Column(children: [
              RadioListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: false,
                title: Text('Play them, but don\'t score them'),
                subtitle: Text('Listen along and tap "Reveal" to learn them'),
              ),
              RadioListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: true,
                title: Text('Skip them completely'),
              ),
            ]),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            s.setLanguages(_picked, _skip);
            Navigator.pop(context);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
