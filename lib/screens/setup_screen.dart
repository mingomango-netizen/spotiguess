import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../services/spotify_auth.dart';

/// First run: paste your Spotify Client ID and log in.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller.text = context.read<AppState>().auth.clientId ?? '';
  }

  Future<void> _login() async {
    final s = context.read<AppState>();
    final id = _controller.text.trim();
    if (id.length < 20) {
      setState(() => _error = 'That doesn\'t look like a Client ID. It\'s a long string of letters and numbers.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await s.setClientId(id);
      await s.login();
      if (mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = '$e'.replaceFirst('Exception: ', ''));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Spotiguess')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('Connect to Spotify', style: t.headlineSmall),
          const SizedBox(height: 12),
          const Text('Spotiguess needs its own free Spotify developer app. You only do this once:'),
          const SizedBox(height: 12),
          const _Step(1, 'On a computer or your phone, go to developer.spotify.com/dashboard and log in.'),
          const _Step(2, 'Tap "Create app". Any name and description is fine.'),
          const _Step(3, 'Under Redirect URIs, add exactly this, then tap Add:'),
          Padding(
            padding: const EdgeInsets.only(left: 36, bottom: 8),
            child: Row(children: [
              const SelectableText(SpotifyAuth.redirectUri,
                  style: TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.bold)),
              IconButton(
                icon: const Icon(Icons.copy, size: 18),
                tooltip: 'Copy',
                onPressed: () {
                  Clipboard.setData(const ClipboardData(text: SpotifyAuth.redirectUri));
                  ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('Copied')));
                },
              ),
            ]),
          ),
          const _Step(4, 'Tick "Web API", agree to the terms and save.'),
          const _Step(5, 'Open the app\'s Settings, copy the Client ID and paste it below.'),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            decoration: const InputDecoration(
              labelText: 'Client ID',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _busy ? null : _login,
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.login),
            label: const Text('Log in with Spotify'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  final int n;
  final String text;
  const _Step(this.n, this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(radius: 12, child: Text('$n', style: const TextStyle(fontSize: 12))),
          const SizedBox(width: 12),
          Expanded(child: Text(text)),
        ]),
      );
}
