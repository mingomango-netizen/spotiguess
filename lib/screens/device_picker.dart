import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';

/// Choose which Spotify device plays the music: this phone, a computer,
/// a speaker or a TV. You guess on the phone either way.
class DevicePickerCard extends StatelessWidget {
  const DevicePickerCard({super.key});

  static IconData iconFor(String type) => switch (type.toLowerCase()) {
        'smartphone' => Icons.smartphone,
        'computer' => Icons.computer,
        'speaker' => Icons.speaker,
        'tv' => Icons.tv,
        'castvideo' || 'castaudio' => Icons.cast,
        'tablet' => Icons.tablet,
        _ => Icons.devices_other,
      };

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final d = s.selectedDevice;
    return Card(
      child: ListTile(
        leading: Icon(d == null ? Icons.speaker_group_outlined : iconFor(d.type)),
        title: Text(d == null ? 'Choose where the music plays' : 'Playing on ${d.name}'),
        subtitle: Text(s.loadingDevices
            ? 'Looking for your devices...'
            : d == null
                ? 'No device yet. Open Spotify on your phone or another device, then tap here.'
                : 'Tap to change'),
        trailing: const Icon(Icons.expand_more),
        onTap: () => showDevicePicker(context),
      ),
    );
  }
}

Future<void> showDevicePicker(BuildContext context) async {
  final s = context.read<AppState>();
  s.loadDevices();
  await showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (_) => ChangeNotifierProvider.value(
      value: s,
      child: Consumer<AppState>(builder: (context, s, _) {
        return SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              title: const Text('Where should the music play?'),
              subtitle: const Text(
                  'Spotify must be open on a device for it to show up here. '
                  'Your custom (local) songs only play on a device that has those files.'),
              trailing: IconButton(
                icon: s.loadingDevices
                    ? const SizedBox(
                        width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh),
                onPressed: s.loadingDevices ? null : s.loadDevices,
              ),
            ),
            if (s.devicesError != null)
              ListTile(
                leading: const Icon(Icons.error_outline),
                title: Text(s.devicesError!),
              ),
            if (!s.loadingDevices && s.devices.isEmpty && s.devicesError == null)
              const ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('No devices found'),
                subtitle: Text('Open the Spotify app on this phone (or your PC, speaker...), '
                    'then tap refresh.'),
              ),
            for (final SpotifyDevice d in s.devices)
              ListTile(
                enabled: !d.isRestricted,
                leading: Icon(DevicePickerCard.iconFor(d.type)),
                title: Text(d.name),
                subtitle: Text(d.isRestricted
                    ? 'This device can\'t be controlled by apps'
                    : d.isActive
                        ? '${d.type} · playing now'
                        : d.type),
                trailing: d.id == s.selectedDeviceId ? const Icon(Icons.check_circle) : null,
                onTap: () {
                  s.selectDevice(d.id);
                  Navigator.of(context).pop();
                },
              ),
            const SizedBox(height: 8),
          ]),
        );
      }),
    ),
  );
}
