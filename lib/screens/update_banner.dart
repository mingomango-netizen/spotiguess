import 'package:flutter/material.dart';

import '../updater.dart';

/// Shows "Version X is available" at the top of the home screen.
class UpdateBanner extends StatefulWidget {
  const UpdateBanner({super.key});

  @override
  State<UpdateBanner> createState() => UpdateBannerState();
}

class UpdateBannerState extends State<UpdateBanner> with AutomaticKeepAliveClientMixin {
  /// Stay alive when scrolled away, or "Later" and a download would be
  /// forgotten and the check would run again on the way back.
  @override
  bool get wantKeepAlive => true;

  UpdateInfo? _update;
  bool _hidden = false;
  double? _progress;
  String? _error;

  @override
  void initState() {
    super.initState();
    check();
  }

  /// Checks GitHub. With [tellIfNone], says so when you're already up to date.
  Future<void> check({bool tellIfNone = false}) async {
    final UpdateInfo? u;
    try {
      u = await Updater.check(orThrow: tellIfNone);
    } catch (_) {
      if (!mounted) return;
      _say('Couldn\'t check for updates. Check your connection and try again.');
      return;
    }
    if (!mounted) return;
    setState(() {
      _update = u;
      _hidden = false;
    });
    if (u == null && tellIfNone) {
      final v = await Updater.currentVersion();
      if (!mounted) return;
      _say(Updater.supported
          ? 'You have the latest version ($v).'
          : 'This copy doesn\'t update itself. Download new versions from GitHub.');
    }
  }

  void _say(String message) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _install() async {
    setState(() {
      _progress = 0;
      _error = null;
    });
    try {
      await Updater.install(_update!, onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      });
      if (mounted) setState(() => _progress = null);
    } catch (e) {
      if (mounted) {
        setState(() {
          _progress = null;
          _error = '$e'.replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final u = _update;
    if (u == null || _hidden) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final installs = u.downloadUrl != null;
    return Card(
      color: cs.primaryContainer,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.system_update, color: cs.onPrimaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text('Spotiguess ${u.version} is available',
                  style: TextStyle(color: cs.onPrimaryContainer, fontWeight: FontWeight.w600)),
            ),
          ]),
          if (_progress != null) ...[
            const SizedBox(height: 10),
            LinearProgressIndicator(value: _progress == 0 ? null : _progress),
            const SizedBox(height: 4),
            Text('Downloading...', style: TextStyle(color: cs.onPrimaryContainer)),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Update failed: $_error', style: TextStyle(color: cs.error)),
            ),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(
                onPressed: _progress != null ? null : () => setState(() => _hidden = true),
                child: const Text('Later')),
            FilledButton(
              onPressed: _progress != null ? null : _install,
              child: Text(installs ? 'Update now' : 'Get it'),
            ),
          ]),
        ]),
      ),
    );
  }
}
