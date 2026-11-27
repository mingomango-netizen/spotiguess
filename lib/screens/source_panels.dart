import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../sources/files_source.dart';
import 'server_browse_screen.dart';

/// Music files: the folders you've added, and a button to add more.
class FilesPanel extends StatefulWidget {
  const FilesPanel({super.key});

  @override
  State<FilesPanel> createState() => _FilesPanelState();
}

class _FilesPanelState extends State<FilesPanel> {
  String? _error;

  Future<void> _add() async {
    setState(() => _error = null);
    try {
      await context.read<AppState>().addFolder();
    } catch (e) {
      setState(() => _error = '$e'.replaceFirst('Exception: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final folders = s.files.folders;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Music files on this device', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text('Add folders with your music (MP3, FLAC, M4A, OGG...). '
              'Each folder becomes a playlist, and song names, artists, albums, years '
              'and covers come from the files\' tags. Music plays inside Spotiguess, '
              'so no notification shows the song.'),
          const SizedBox(height: 8),
          for (final f in folders)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.folder),
              title: Text(FilesSource.folderName(f)),
              subtitle: Text(f, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                tooltip: 'Remove',
                icon: const Icon(Icons.close),
                onPressed: () => s.removeFolder(f),
              ),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Fill in missing info from the internet'),
            subtitle: const Text('Songs with no artist, album or year are looked up on '
                'MusicBrainz (free music database). Anything still missing is grayed out '
                'in the game and not scored.'),
            value: s.files.lookupOnline,
            onChanged: s.setLookupOnline,
          ),
          const SizedBox(height: 4),
          OutlinedButton.icon(
            onPressed: _add,
            icon: const Icon(Icons.create_new_folder_outlined),
            label: Text(folders.isEmpty ? 'Pick a music folder' : 'Add another folder'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ]),
      ),
    );
  }
}

/// Nextcloud Music / Navidrome / any Subsonic-compatible server.
class ServerPanel extends StatefulWidget {
  const ServerPanel({super.key});

  @override
  State<ServerPanel> createState() => _ServerPanelState();
}

class _ServerPanelState extends State<ServerPanel> {
  final _url = TextEditingController();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<AppState>().connectServer(_url.text, _user.text, _pass.text);
    } catch (e) {
      if (mounted) setState(() => _error = '$e'.replaceFirst('Exception: ', ''));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    if (s.server.isConfigured) {
      return Card(
        child: Column(children: [
          ListTile(
            leading: const Icon(Icons.cloud_done_outlined),
            title: Text('Connected to ${s.server.serverName}'),
            subtitle: Text('as ${s.server.user}. Music plays inside Spotiguess.'),
            trailing: TextButton(onPressed: s.disconnectServer, child: const Text('Change')),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Browse folders'),
                  onPressed: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const ServerFolderScreen())),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.person_search),
                  label: const Text('Artists'),
                  onPressed: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const ServerArtistsScreen())),
                ),
              ),
            ]),
          ),
        ]),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Connect a music server', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text('Works with Nextcloud Music, Navidrome, Airsonic, Gonic and other '
              'Subsonic-compatible servers.\n\n'
              'Nextcloud Music: open the Music app in Nextcloud, go to Settings, and create an '
              'API password. Use the address shown there (it ends in /apps/music/subsonic), '
              'your Nextcloud username and that API password.'),
          const SizedBox(height: 12),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Server address',
              hintText: 'https://cloud.example.com/apps/music/subsonic',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _user,
            decoration: const InputDecoration(labelText: 'Username', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _pass,
            obscureText: true,
            decoration: const InputDecoration(
                labelText: 'Password (API password for Nextcloud)', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _connect,
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.link),
            label: const Text('Connect'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ]),
      ),
    );
  }
}
