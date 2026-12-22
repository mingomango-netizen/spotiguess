import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../sources/subsonic_source.dart';
import 'playlist_screen.dart';

void _playFrom(BuildContext context, PlaylistInfo p) {
  context.read<AppState>().selectPlaylist(p);
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PlaylistScreen()));
}

/// Browse the server's folders. Tap to open a folder, or "Play" to make a
/// game out of everything inside it (sub-folders included).
class ServerFolderScreen extends StatefulWidget {
  /// null = top level.
  final BrowseEntry? folder;
  const ServerFolderScreen({super.key, this.folder});

  @override
  State<ServerFolderScreen> createState() => _ServerFolderScreenState();
}

class _ServerFolderScreenState extends State<ServerFolderScreen> {
  List<BrowseEntry>? _items;
  int _songsHere = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final server = context.read<AppState>().server;
    try {
      if (widget.folder == null) {
        final r = await server.rootFolders();
        if (!mounted) return;
        setState(() => _items = r);
      } else {
        final r = await server.listFolder(widget.folder!.id);
        if (!mounted) return;
        setState(() {
          _items = r.folders;
          _songsHere = r.songs;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  PlaylistInfo _asPlaylist(BrowseEntry e) => PlaylistInfo(id: 'sub:dir:${e.id}', name: e.name);

  @override
  Widget build(BuildContext context) {
    final f = widget.folder;
    return Scaffold(
      appBar: AppBar(title: Text(f?.name ?? 'Folders')),
      floatingActionButton: f == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _playFrom(context, _asPlaylist(f)),
              icon: const Icon(Icons.play_arrow),
              label: const Text('Play this folder'),
            ),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
          : _items == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.only(bottom: 88),
                  children: [
                    if (f != null && _songsHere > 0)
                      ListTile(
                        leading: const Icon(Icons.music_note),
                        title: Text('$_songsHere songs directly in this folder'),
                      ),
                    if (_items!.isEmpty && _songsHere == 0)
                      const ListTile(title: Text('This folder is empty.')),
                    for (final e in _items!)
                      ListTile(
                        leading: const Icon(Icons.folder),
                        title: Text(e.name),
                        trailing: IconButton(
                          tooltip: 'Play everything in this folder',
                          icon: const Icon(Icons.play_circle_outline),
                          onPressed: () => _playFrom(context, _asPlaylist(e)),
                        ),
                        onTap: () => Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => ServerFolderScreen(folder: e))),
                      ),
                  ],
                ),
    );
  }
}

/// Pick an artist to play all their songs.
class ServerArtistsScreen extends StatefulWidget {
  const ServerArtistsScreen({super.key});

  @override
  State<ServerArtistsScreen> createState() => _ServerArtistsScreenState();
}

class _ServerArtistsScreenState extends State<ServerArtistsScreen> {
  List<BrowseEntry>? _all;
  String _filter = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    context.read<AppState>().server.artists().then(
          (v) {
            if (mounted) setState(() => _all = v);
          },
          onError: (e) {
            if (mounted) setState(() => _error = '$e');
          },
        );
  }

  @override
  Widget build(BuildContext context) {
    final list = (_all ?? const <BrowseEntry>[])
        .where((a) => a.name.toLowerCase().contains(_filter.toLowerCase()))
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Artists')),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
          : _all == null
              ? const Center(child: CircularProgressIndicator())
              : Column(children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search), hintText: 'Search artists',
                          border: OutlineInputBorder(), isDense: true),
                      onChanged: (v) => setState(() => _filter = v),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final a = list[i];
                        return ListTile(
                          leading: const Icon(Icons.person),
                          title: Text(a.name),
                          subtitle: a.count != null ? Text('${a.count} albums') : null,
                          trailing: const Icon(Icons.play_circle_outline),
                          onTap: () => _playFrom(
                              context, PlaylistInfo(id: 'sub:artist:${a.id}', name: a.name)),
                        );
                      },
                    ),
                  ),
                ]),
    );
  }
}
