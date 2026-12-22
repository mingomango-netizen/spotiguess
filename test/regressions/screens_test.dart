import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spotiguess/app_state.dart';
import 'package:spotiguess/models.dart';
import 'package:spotiguess/screens/home_screen.dart';
import 'package:spotiguess/screens/playlist_screen.dart';
import 'package:spotiguess/screens/server_browse_screen.dart';
import 'package:spotiguess/screens/source_panels.dart';
import 'package:spotiguess/screens/update_banner.dart';
import 'package:spotiguess/updater.dart';
Widget app(AppState s, Widget w) => ChangeNotifierProvider<AppState>.value(value: s, child: MaterialApp(home: w));
void main() {
  testWidgets('failed server login shows the error, not "Connected"', (t) async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await http.runWithClient(() async {
      await t.pumpWidget(app(s, const Scaffold(body: SingleChildScrollView(child: ServerPanel()))));
      await t.enterText(find.byType(TextField).at(0), 'http://my.server');
      await t.enterText(find.byType(TextField).at(1), 'me');
      await t.enterText(find.byType(TextField).at(2), 'wrong');
      await t.tap(find.text('Connect')); await t.pumpAndSettle();
      expect(find.textContaining('Connected to'), findsNothing);
      expect(find.text('Wrong username or password.'), findsOneWidget);
    }, () => MockClient((r) async => http.Response(jsonEncode({'subsonic-response': {'status': 'failed', 'error': {'code': 40, 'message': 'x'}}}), 200)));
  });
  testWidgets('leaving a server folder while it loads', (t) async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState(); final gate = Completer<void>(); var hold = false;
    await http.runWithClient(() async {
      await s.server.connect('http://h', 'u', 'p'); hold = true;
      await t.pumpWidget(app(s, const ServerFolderScreen())); await t.pump();
      await t.pumpWidget(app(s, const SizedBox()));
      gate.complete(); await t.pump(const Duration(seconds: 1));
      final e = t.takeException();
      expect(e, isNull);
    }, () => MockClient((r) async { if (hold) await gate.future; return http.Response(jsonEncode({'subsonic-response': {'status': 'ok'}}), 200); }));
  });
  testWidgets('update banner survives scrolling a long playlist list', (t) async {
    SharedPreferences.setMockInitialValues({'guide_seen': true});
    final s = AppState()..guideSeen = true..source = SourceKind.files..playlists = [for (var i = 0; i < 60; i++) PlaylistInfo(id: 'files:$i', name: 'P$i')];
    s.files.folders = ['/a'];
    await t.pumpWidget(app(s, const HomeScreen())); await t.pump();
    final a = t.state(find.byType(UpdateBanner, skipOffstage: false));
    await t.drag(find.byType(ListView).first, const Offset(0, -2500)); await t.pumpAndSettle();
    await t.drag(find.byType(ListView).first, const Offset(0, 5000)); await t.pumpAndSettle();
    final b = t.state(find.byType(UpdateBanner, skipOffstage: false));
    expect(identical(a, b), true);
  });
  for (final c in [(320.0, 568.0, 1.0), (360.0, 640.0, 2.0), (640.0, 320.0, 1.0)]) {
    testWidgets('home+playlist layout $c', (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.physicalSize = Size(c.$1, c.$2); t.view.devicePixelRatio = 1; addTearDown(t.view.reset);
      t.platformDispatcher.textScaleFactorTestValue = c.$3; addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final tr = [Track(uri: 'u', name: 'Long ' * 50, artists: const ['A'], album: 'B', year: '2000', coverUrl: null, isLocal: false, durationMs: 1, position: 0)];
      final errs = [];
      for (final k in SourceKind.values) {
        final s = AppState()..guideSeen = true..source = k..tracks = tr..library = GuessLibrary.fromTracks(tr)..hardcore = true..selectedPlaylist = PlaylistInfo(id: 'x', name: 'Name ' * 30);
        for (final w in [const HomeScreen(), const PlaylistScreen()]) {
          await t.pumpWidget(app(s, w)); await t.pump(const Duration(seconds: 1)); Object? e;
          while ((e = t.takeException()) != null) { errs.add('$k $w ${'$e'.split('\n').first}'); }
        }
      }
      expect(errs, isEmpty);
    });
  }
  testWidgets('checking for updates offline says so', (t) async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(appName: '', packageName: '', version: '1.0.0', buildNumber: '1', buildSignature: '');
    Updater.supportedForTest = true;
    addTearDown(() => Updater.supportedForTest = null);
    var online = false;
    await http.runWithClient(() async {
      final key = GlobalKey<UpdateBannerState>();
      await t.pumpWidget(MaterialApp(home: Scaffold(body: ListView(children: [UpdateBanner(key: key)]))));
      key.currentState!.check(tellIfNone: true); await t.pump(); await t.pump();
      expect(find.textContaining('Couldn\'t check for updates'), findsOneWidget);
      await t.pump(const Duration(seconds: 5)); await t.pumpAndSettle();
      online = true;
      key.currentState!.check(tellIfNone: true); for (var i = 0; i < 10; i++) { await t.pump(const Duration(milliseconds: 100)); }
      expect(find.textContaining('You have the latest version (1.0.0)'), findsOneWidget);
    }, () => MockClient((r) async => online ? http.Response('[]', 200) : throw http.ClientException('offline')));
  });
}
