import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

/// A newer release found on GitHub.
class UpdateInfo {
  final String version;
  final String pageUrl;
  final String? downloadUrl; // installer / APK for this platform, if any
  const UpdateInfo(this.version, this.pageUrl, this.downloadUrl);
}

/// Compares "1.10.0" style versions. Returns >0 if [a] is newer than [b].
int compareVersions(String a, String b) {
  List<int> parts(String v) => v
      .replaceFirst(RegExp(r'^v'), '')
      .split('+')
      .first
      .split('.')
      .map((p) => int.tryParse(p) ?? 0)
      .toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

/// The release file this platform installs from, or null to just open the page.
String? assetNameForPlatform() {
  if (kIsWeb) return null;
  if (Platform.isAndroid) return 'Spotiguess-Android.apk';
  if (Platform.isWindows) return 'Spotiguess-Setup.exe';
  return null; // iPhone: sideloaded apps can't install updates themselves
}

/// The release file this platform's copy comes from. A release without it
/// (e.g. the iPhone build didn't finish) is not offered, since there would be
/// nothing new to install and the prompt would never go away.
String? requiredAssetForPlatform() {
  if (kIsWeb) return null;
  if (Platform.isIOS) return 'Spotiguess-unsigned.ipa';
  return assetNameForPlatform();
}

/// Picks the update out of one GitHub release, if it's newer than [current]
/// and (when [requiredAsset] is given) has that file to install.
UpdateInfo? parseRelease(Map<String, dynamic> j, String current, String? assetName,
    {String? requiredAsset}) {
  final tag = j['tag_name'] as String? ?? '';
  if (tag.isEmpty || j['draft'] == true || j['prerelease'] == true) return null;
  if (compareVersions(tag, current) <= 0) return null;
  final assets = (j['assets'] as List? ?? const []).cast<Map>();
  if (requiredAsset != null && !assets.any((a) => a['name'] == requiredAsset)) return null;
  String? url;
  for (final a in assets) {
    if (a['name'] == assetName) url = a['browser_download_url'] as String?;
  }
  return UpdateInfo(tag.replaceFirst(RegExp(r'^v'), ''), j['html_url'] as String? ?? Updater.releasesPage, url);
}

/// The newest release in GitHub's release list that this device can update
/// to, or null if it's up to date.
UpdateInfo? pickUpdate(List releases, String current, String? assetName, {String? requiredAsset}) {
  UpdateInfo? best;
  for (final r in releases) {
    final u = parseRelease((r as Map).cast<String, dynamic>(), current, assetName,
        requiredAsset: requiredAsset);
    if (u != null && (best == null || compareVersions(u.version, best.version) > 0)) best = u;
  }
  return best;
}

class Updater {
  @visibleForTesting
  static bool? supportedForTest;

  static const repo = 'mingomango-netizen/spotiguess';
  static const releasesPage = 'https://github.com/$repo/releases/latest';

  /// The portable Windows zip ships a "portable.txt" next to the exe; that
  /// copy never checks for updates.
  static bool get supported {
    if (supportedForTest != null) return supportedForTest!;
    if (kIsWeb) return false;
    if (Platform.isWindows) {
      final dir = File(Platform.resolvedExecutable).parent.path;
      return !File('$dir${Platform.pathSeparator}portable.txt').existsSync();
    }
    return Platform.isAndroid || Platform.isIOS;
  }

  static Future<String> currentVersion() async => (await PackageInfo.fromPlatform()).version;

  /// Asks GitHub for the latest release. Returns null if up to date. When
  /// GitHub can't be asked, also returns null, or throws if [orThrow] is set.
  static Future<UpdateInfo?> check({http.Client? client, bool orThrow = false}) async {
    if (!supported) return null;
    final c = client ?? http.Client();
    try {
      final res = await c
          .get(Uri.parse('https://api.github.com/repos/$repo/releases?per_page=10'),
              headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) {
        debugPrint('Spotiguess update check: GitHub answered ${res.statusCode}');
        if (orThrow) throw Exception('GitHub answered ${res.statusCode}');
        return null;
      }
      final current = await currentVersion();
      final u = pickUpdate(jsonDecode(res.body) as List, current, assetNameForPlatform(),
          requiredAsset: requiredAssetForPlatform());
      // The release check on CI reads this line from the emulator's log.
      // ignore: avoid_print
      print('Spotiguess update check: current=$current update=${u?.version ?? 'none'}');
      return u;
    } catch (e) {
      debugPrint('Spotiguess update check failed: $e');
      if (orThrow) rethrow;
      return null;
    } finally {
      if (client == null) c.close();
    }
  }

  /// Downloads and starts the installer (Windows / Android), or opens the
  /// release page (iPhone). [onProgress] gets 0..1.
  static Future<void> install(UpdateInfo u, {void Function(double)? onProgress}) async {
    if (u.downloadUrl == null) {
      await launchUrl(Uri.parse(u.pageUrl), mode: LaunchMode.externalApplication);
      return;
    }
    final dir = await getTemporaryDirectory();
    final name = Platform.isWindows ? 'Spotiguess-Setup-${u.version}.exe' : 'Spotiguess-${u.version}.apk';
    final file = File('${dir.path}${Platform.pathSeparator}$name');
    final c = http.Client();
    try {
      final res = await c.send(http.Request('GET', Uri.parse(u.downloadUrl!)));
      if (res.statusCode != 200) throw Exception('Download failed (${res.statusCode})');
      final total = res.contentLength ?? 0;
      var got = 0;
      final sink = file.openWrite();
      await for (final chunk in res.stream) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) onProgress?.call(got / total);
      }
      await sink.close();
    } finally {
      c.close();
    }
    if (Platform.isWindows) {
      // The installer replaces the app files, then starts the new version.
      await Process.start(file.path, ['/SILENT', '/SP-', '/NOCANCEL'],
          mode: ProcessStartMode.detached);
      exit(0);
    } else {
      final r = await OpenFilex.open(file.path, type: 'application/vnd.android.package-archive');
      if (r.type != ResultType.done) throw Exception(r.message);
    }
  }
}
