import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'app_state.dart';
import 'screens/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // On Android, hide the status bar (where Spotify's song notification shows)
  // and the navigation bar. A swipe from the edge brings them back briefly,
  // then they hide again on their own.
  if (!kIsWeb && Platform.isAndroid) {
    _hideSystemBars();
    // Android can bring the bars back after switching apps (e.g. to Spotify),
    // so hide them again whenever we come back to the foreground.
    AppLifecycleListener(onResume: _hideSystemBars);
  }
  runApp(ChangeNotifierProvider(
    create: (_) => AppState()..init(),
    child: const SpotiguessApp(),
  ));
}

void _hideSystemBars() =>
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

class SpotiguessApp extends StatelessWidget {
  const SpotiguessApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Spotiguess',
      debugShowCheckedModeBanner: false,
      // On a wide PC window, keep the phone-style layout centered.
      builder: (context, child) => ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: child,
          ),
        ),
      ),
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF7C4DFF),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: Consumer<AppState>(builder: (context, s, _) {
        if (!s.ready) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        return const HomeScreen();
      }),
    );
  }
}
