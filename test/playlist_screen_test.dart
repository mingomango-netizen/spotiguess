import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spotiguess/app_state.dart';
import 'package:spotiguess/models.dart';
import 'package:spotiguess/screens/playlist_screen.dart';

void main() {
  testWidgets('Start button stays reachable on a small screen with hardcore on', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(360, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final s = AppState()
      ..source = SourceKind.files
      ..selectedPlaylist = PlaylistInfo(id: 'files:x', name: 'Mix')
      ..tracks = [
        for (var i = 0; i < 30; i++)
          Track(
              uri: 'u$i', name: 'Song $i', artists: ['A$i'], album: 'Al$i', year: '2000',
              coverUrl: null, isLocal: false, durationMs: 1000, position: i),
      ]
      ..hardcore = true
      ..superHard = true;
    s.library = GuessLibrary.fromTracks(s.tracks);

    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: s, child: const MaterialApp(home: PlaylistScreen())));
    await tester.pump();

    expect(tester.takeException(), isNull);
    final start = find.text('Start game');
    expect(start, findsOneWidget);
    expect(tester.getRect(start).bottom, lessThanOrEqualTo(560));
    expect(start.hitTestable(), findsOneWidget);
  });
}
