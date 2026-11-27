import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../updater.dart';
import 'device_picker.dart';
import 'hide_song_guide.dart';
import 'history_screen.dart';
import 'playlist_screen.dart';
import 'setup_screen.dart';
import 'source_panels.dart';
import 'update_banner.dart';

/// Pick where the music plays and which playlist to play.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    // Offer the "hide the song name" guide once, on first launch.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final s = context.read<AppState>();
      if (s.guideSeen || !mounted) return;
      await s.markGuideSeen();
      if (!mounted) return;
      final open = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Don\'t spoil the answer'),
          content: const Text(
              'Spotify shows the song name in your notifications. Want a quick guide to hide it while you play?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not now')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Show me')),
          ],
        ),
      );
      if (open == true && mounted) {
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HideSongGuide()));
      }
    });
  }

  final _updates = GlobalKey<UpdateBannerState>();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Spotiguess'),
        actions: [
          IconButton(
            tooltip: 'Score history',
            icon: const Icon(Icons.leaderboard_outlined),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const HistoryScreen())),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'logout') s.logout();
              if (v == 'server_off') s.disconnectServer();
              if (v == 'history') {
                Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const HistoryScreen()));
              }
              if (v == 'update') _updates.currentState?.check(tellIfNone: true);
              if (v == 'guide') {
                Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const HideSongGuide()));
              }
            },
            itemBuilder: (_) => [
              if (s.isLoggedIn)
                PopupMenuItem(
                  enabled: false,
                  child: Text('Spotify: ${s.userName ?? '...'}'),
                ),
              const PopupMenuItem(value: 'history', child: Text('Score history')),
              const PopupMenuItem(value: 'guide', child: Text('Hide the song name')),
              if (Updater.supported)
                const PopupMenuItem(value: 'update', child: Text('Check for updates')),
              if (s.isLoggedIn)
                const PopupMenuItem(value: 'logout', child: Text('Log out of Spotify')),
              if (s.server.isConfigured)
                const PopupMenuItem(value: 'server_off', child: Text('Disconnect music server')),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => Future.wait([
          s.loadPlaylists(),
          if (s.source == SourceKind.spotify && s.isLoggedIn) s.loadDevices(),
        ]),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            UpdateBanner(key: _updates),
            SegmentedButton<SourceKind>(
              segments: const [
                ButtonSegment(value: SourceKind.spotify, icon: Icon(Icons.graphic_eq), label: Text('Spotify')),
                ButtonSegment(value: SourceKind.files, icon: Icon(Icons.folder_open), label: Text('Files')),
                ButtonSegment(value: SourceKind.server, icon: Icon(Icons.cloud_outlined), label: Text('Server')),
              ],
              selected: {s.source},
              showSelectedIcon: false,
              onSelectionChanged: (v) => s.setSource(v.first),
            ),
            const SizedBox(height: 16),
            if (s.source == SourceKind.spotify && !s.isLoggedIn)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.login),
                  title: const Text('Connect your Spotify'),
                  subtitle: const Text('Plays through the Spotify app. Needs Premium.'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const SetupScreen())),
                ),
              ),
            if (s.source == SourceKind.spotify && s.isLoggedIn) const DevicePickerCard(),
            if (s.source == SourceKind.files) const FilesPanel(),
            if (s.source == SourceKind.server) const ServerPanel(),
            if (s.sourceReady) ...[
              const SizedBox(height: 20),
              Text('Pick a playlist', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              if (s.source == SourceKind.spotify) _PlaylistTile(PlaylistInfo.liked),
              if (s.loadingPlaylists)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (s.playlistsError != null)
                ListTile(
                  leading: const Icon(Icons.error_outline),
                  title: const Text('Couldn\'t load your playlists'),
                  subtitle: Text(s.playlistsError!),
                  trailing: TextButton(onPressed: s.loadPlaylists, child: const Text('Retry')),
                ),
              for (final p in s.playlists) _PlaylistTile(p),
            ],
          ],
        ),
      ),
    );
  }
}

class _PlaylistTile extends StatelessWidget {
  final PlaylistInfo p;
  const _PlaylistTile(this.p);

  @override
  Widget build(BuildContext context) {
    final Widget leading = p.isLiked
        ? Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              gradient: const LinearGradient(colors: [Color(0xFF4527A0), Color(0xFF9FA8DA)]),
            ),
            child: const Icon(Icons.favorite, color: Colors.white),
          )
        : ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: p.imageUrl != null
                ? Image.network(p.imageUrl!, width: 48, height: 48, fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const _NoCover())
                : _NoCover(icon: p.id.startsWith('files:') ? Icons.folder : Icons.queue_music),
          );
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: leading,
      title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: p.trackCount != null ? Text('${p.trackCount} songs') : null,
      trailing: const Icon(Icons.chevron_right),
      onTap: () {
        context.read<AppState>().selectPlaylist(p);
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PlaylistScreen()));
      },
    );
  }
}

class _NoCover extends StatelessWidget {
  final IconData icon;
  const _NoCover({this.icon = Icons.queue_music});
  @override
  Widget build(BuildContext context) => Container(
        width: 48,
        height: 48,
        color: Colors.white10,
        child: Icon(icon),
      );
}
