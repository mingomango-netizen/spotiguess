import 'package:flutter/material.dart';

import '../history.dart';

String formatDate(DateTime d) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  return '${d.day} ${months[d.month - 1]} ${d.year}, $hh:$mm';
}

/// Past games and best scores per playlist.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<GameRecord>? _all;

  @override
  void initState() {
    super.initState();
    GameHistory.load().then((v) {
      if (mounted) setState(() => _all = v);
    });
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Clear history?'),
        content: const Text('This deletes all your saved games and best scores.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Clear')),
        ],
      ),
    );
    if (ok != true) return;
    await GameHistory.clear();
    if (mounted) setState(() => _all = []);
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Score history'),
        actions: [
          if (all != null && all.isNotEmpty)
            IconButton(tooltip: 'Clear history', onPressed: _clear, icon: const Icon(Icons.delete_outline)),
        ],
      ),
      body: all == null
          ? const Center(child: CircularProgressIndicator())
          : all.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text('No games yet. Finish a game and it shows up here.',
                        textAlign: TextAlign.center),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _Totals(all),
                    const SizedBox(height: 24),
                    Text('Best per playlist', style: tt.titleMedium),
                    const SizedBox(height: 8),
                    for (final b in _bests(all))
                      Card(
                        child: ListTile(
                          leading: Icon(Icons.emoji_events, color: cs.primary),
                          title: Text(b.playlistName),
                          subtitle: Text(
                              '${formatDate(b.date)}${b.modeLabel.isEmpty ? '' : ' · ${b.modeLabel}'}'),
                          trailing: Text('${b.points}', style: tt.titleLarge),
                        ),
                      ),
                    const SizedBox(height: 24),
                    Text('Recent games', style: tt.titleMedium),
                    const SizedBox(height: 8),
                    for (final r in all) _GameTile(r),
                  ],
                ),
    );
  }

  List<GameRecord> _bests(List<GameRecord> all) {
    final ids = <String>{};
    final out = <GameRecord>[];
    for (final r in all) {
      if (ids.add(r.playlistId)) out.add(GameHistory.bestFor(all, r.playlistId)!);
    }
    out.sort((a, b) => b.points.compareTo(a.points));
    return out;
  }
}

class _Totals extends StatelessWidget {
  final List<GameRecord> all;
  const _Totals(this.all);

  @override
  Widget build(BuildContext context) {
    final songs = all.fold(0, (s, r) => s + r.songs);
    final points = all.fold(0, (s, r) => s + r.points);
    final max = all.fold(0, (s, r) => s + r.maxPoints);
    final pct = max == 0 ? 0 : (points * 100 / max).round();
    Widget stat(String v, String l) => Expanded(
          child: Column(children: [
            Text(v, style: Theme.of(context).textTheme.headlineMedium),
            Text(l, style: Theme.of(context).textTheme.bodySmall, textAlign: TextAlign.center),
          ]),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: Row(children: [
          stat('${all.length}', 'games'),
          stat('$songs', 'songs'),
          stat('$points', 'points'),
          stat('$pct%', 'of possible\npoints'),
        ]),
      ),
    );
  }
}

class _GameTile extends StatelessWidget {
  final GameRecord r;
  const _GameTile(this.r);

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final extras = [
      '${r.songs} songs',
      if (r.perfect > 0) '${r.perfect} fully right',
      if (r.hints > 0) '${r.hints} hints',
      if (r.giveUps > 0) '${r.giveUps} gave up',
      if (r.penalties > 0) '${r.penalties} forced listens',
    ].join(' · ');
    return Card(
      child: ListTile(
        title: Text(r.playlistName, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
            '${formatDate(r.date)}${r.modeLabel.isEmpty ? '' : ' · ${r.modeLabel}'}\n$extras'),
        isThreeLine: true,
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('${r.points}', style: tt.titleLarge),
          Text('of ${r.maxPoints}', style: tt.bodySmall),
        ]),
      ),
    );
  }
}
