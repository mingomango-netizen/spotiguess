import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../game.dart';
import 'cover_view.dart';
import 'game_screen.dart';

/// Final score plus an overview of every song you played.
class EndGameScreen extends StatelessWidget {
  final GameSession session;
  final bool newBest;
  const EndGameScreen({super.key, required this.session, this.newBest = false});

  @override
  Widget build(BuildContext context) {
    final g = session;
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Game over'), automaticallyImplyLeading: false),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: Column(children: [
              Text('${g.totalPoints}', style: tt.displayLarge?.copyWith(color: cs.primary)),
              Text('points out of ${g.maxPoints}', style: tt.titleMedium),
              if (newBest)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Chip(
                    avatar: const Icon(Icons.emoji_events, size: 18),
                    label: Text('New best for ${g.playlist.name}!'),
                    backgroundColor: cs.tertiaryContainer,
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              _Stat(Icons.queue_music, '${g.rounds.length}', g.rounds.length == 1 ? 'song played' : 'songs played'),
              _Stat(Icons.emoji_events, '${g.perfectSongs}', 'fully right'),
              _Stat(Icons.lightbulb_outline, '${g.hintsUsed}', g.hintsUsed == 1 ? 'hint' : 'hints'),
              _Stat(Icons.flag_outlined, '${g.giveUps}', 'gave up'),
              if (g.unscored > 0) _Stat(Icons.translate, '${g.unscored}', 'not scored'),
              if (g.hardcore != null)
                _Stat(Icons.headphones, '${g.penalties}', g.penalties == 1 ? 'forced listen' : 'forced listens'),
            ],
          ),
          const SizedBox(height: 24),
          Text('Your songs', style: tt.titleMedium),
          const SizedBox(height: 8),
          for (final r in g.rounds) _RoundTile(r),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Done'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                icon: const Icon(Icons.replay),
                label: const Text('Play again'),
                onPressed: () {
                  final s = context.read<AppState>();
                  final next = GameSession(
                      playlist: g.playlist, tracks: s.tracks, advanced: g.advanced,
                      hardcore: g.hardcore, excludedScripts: g.excludedScripts,
                      skipExcluded: g.skipExcluded);
                  Navigator.of(context).pushReplacement(
                      MaterialPageRoute(builder: (_) => GameScreen(session: next)));
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  const _Stat(this.icon, this.value, this.label);

  @override
  Widget build(BuildContext context) => Chip(
        avatar: Icon(icon, size: 18),
        label: Text('$value $label'),
      );
}

class _RoundTile extends StatelessWidget {
  final GameRound r;
  const _RoundTile(this.r);

  @override
  Widget build(BuildContext context) {
    final t = r.track;
    final tt = Theme.of(context).textTheme;
    Widget mark(String label, bool ok) => Padding(
          padding: const EdgeInsets.only(right: 10),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(ok ? Icons.check : Icons.close,
                size: 14, color: ok ? Colors.greenAccent : Colors.redAccent),
            const SizedBox(width: 2),
            Text(label, style: tt.bodySmall),
          ]),
        );
    final details = [if (t.hasArtist) t.artistText, if (t.album.isNotEmpty) t.album, if (t.year != null) t.year!]
        .join(' · ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CoverThumb(t),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.name, style: tt.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
              Text(details, style: tt.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 6),
              Wrap(runSpacing: 4, children: [
                if (r.askSong) mark('Song', r.songOk),
                if (r.askArtist) mark('Artist', r.artistOk),
                if (r.askAlbum) mark('Album', r.albumOk),
                if (r.askYear) mark('Year${r.yearPoints > 0 ? ' +${r.yearPoints}' : ''}', r.yearPoints > 0),
                if (r.hintUsed) _Tag('hint'),
                if (r.excluded) _Tag('not scored'),
                if (r.gaveUp && !r.excluded) _Tag('gave up'),
                if (r.penalty) _Tag('had to listen'),
              ]),
            ]),
          ),
          const SizedBox(width: 8),
          Text('${r.points}/${r.maxPoints}', style: tt.titleMedium),
        ]),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  final String text;
  const _Tag(this.text);

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          color: Theme.of(context).colorScheme.secondaryContainer,
        ),
        child: Text(text, style: Theme.of(context).textTheme.labelSmall),
      );
}
