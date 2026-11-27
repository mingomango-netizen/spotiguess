import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Explains how to stop Spotify showing the song name on your phone.
class HideSongGuide extends StatelessWidget {
  const HideSongGuide({super.key});

  static Future<void> openSpotifyNotificationSettings(
    BuildContext context,
  ) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await const AndroidIntent(
        action: 'android.settings.APP_NOTIFICATION_SETTINGS',
        arguments: {'android.provider.extra.APP_PACKAGE': 'com.spotify.music'},
      ).launch();
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Couldn\'t open it. Go to Settings > Apps > Spotify > Notifications.',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    Widget section(String title, List<String> steps) => Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: tt.titleMedium),
          const SizedBox(height: 8),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 24, child: Text('${i + 1}.')),
                  Expanded(child: Text(steps[i])),
                ],
              ),
            ),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Hide the song name')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Spotify shows what\'s playing in a few places outside the game. '
            'Spotiguess can\'t hide those for you, but here\'s how to avoid seeing them. '
            'While a game is open, Spotiguess keeps your screen on.',
          ),
          const SizedBox(height: 20),
          if (defaultTargetPlatform == TargetPlatform.android) ...[
            const SizedBox(height: 20),
            section('1. Turn off Spotify\'s playback notification', [
              'Tap the button below (or go to Settings > Apps > Spotify > Notifications).',
              'Turn off the playback or "Media" notification category. If you don\'t see categories, turn off all Spotify notifications.',
            ]),
            FilledButton.icon(
              onPressed: () => openSpotifyNotificationSettings(context),
              icon: const Icon(Icons.notifications_off_outlined),
              label: const Text('Open Spotify\'s notification settings'),
            ),
            const SizedBox(height: 24),
            section('2. Hide the media player in quick settings', [
              'Some phones still show a music player when you swipe down.',
              'Pixel and most phones: Settings > Sound & vibration > Media, then turn off "Show media on lock screen" and "Pin media player" (names vary a little).',
              'Samsung: swipe down, tap the three dots > Edit > turn off the media player, or Settings > Notifications > hide media controls.',
            ]),
            section('3. Or play the music somewhere else', [
              'On the start screen, tap "Choose where the music plays".',
              'Pick your computer, a speaker or your TV. The song info stays on that device and you guess on your phone.',
            ]),
          ] else if (defaultTargetPlatform == TargetPlatform.iOS) ...[
            section('1. Notifications and lock screen', [
              'iPhone always shows what\'s playing on the lock screen and in Control Center, and apps can\'t turn that off.',
              'Spotiguess keeps your screen on during a game, so the lock screen won\'t appear while you play.',
              'Just don\'t swipe down to Control Center during a song.',
            ]),
            section('2. Turn off Spotify\'s other notifications (optional)', [
              'Settings > Notifications > Spotify, then turn off Allow Notifications.',
            ]),
            section('3. Best option: play the music somewhere else', [
              'On the start screen, tap "Choose where the music plays".',
              'Pick your computer, a speaker or your TV. The song info stays on that device and you guess on your phone.',
            ]),
          ] else ...[
            section('1. Keep the Spotify window out of sight', [
              'Minimize the Spotify app, or play on another device (see 3).',
              'Hover-previews of Spotify in the taskbar show the song, so don\'t hover over it.',
            ]),
            section('2. Turn off pop-ups that show the song', [
              'In Spotify: Settings > Display, turn off "Show desktop overlay when using media keys" and "Show announcements about new releases".',
              'In Windows: avoid the volume pop-up and the media controls in Quick Settings (bottom-right) while playing.',
            ]),
            section('3. Or play the music somewhere else', [
              'On the start screen, choose "Choose where the music plays".',
              'Pick your phone, a speaker or your TV, and guess here on your PC.',
            ]),
          ],
          const Text(
            'When you\'re done playing, you can switch the notifications back on the same way.',
          ),
        ],
      ),
    );
  }
}
