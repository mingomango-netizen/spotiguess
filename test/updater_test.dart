import 'package:flutter_test/flutter_test.dart';
import 'package:spotiguess/updater.dart';

void main() {
  test('compares versions numerically', () {
    expect(compareVersions('v1.10.0', '1.9.0') > 0, true);
    expect(compareVersions('1.9.0', '1.9.0+10'), 0);
    expect(compareVersions('v1.8.2', '1.9.0') < 0, true);
  });

  test('finds a newer release and the right download', () {
    final j = {
      'tag_name': 'v1.10.0',
      'html_url': 'https://example.com/r',
      'assets': [
        {'name': 'Spotiguess-Android.apk', 'browser_download_url': 'https://example.com/a.apk'},
        {'name': 'Spotiguess-Setup.exe', 'browser_download_url': 'https://example.com/s.exe'},
      ],
    };
    final u = parseRelease(j, '1.9.0', 'Spotiguess-Setup.exe')!;
    expect(u.version, '1.10.0');
    expect(u.downloadUrl, 'https://example.com/s.exe');
    expect(parseRelease(j, '1.9.0', null)!.downloadUrl, isNull);
    expect(parseRelease(j, '1.10.0', 'Spotiguess-Setup.exe'), isNull);
  });

  group('after installing a release, it is not offered again', () {
    Map<String, dynamic> rel(String tag, List<String> files) => {
          'tag_name': tag,
          'html_url': 'https://example.com/$tag',
          'assets': [for (final f in files) {'name': f, 'browser_download_url': 'https://example.com/$f'}],
        };
    final all = ['Spotiguess-Android.apk', 'Spotiguess-Setup.exe', 'Spotiguess-unsigned.ipa'];

    test('the installed version (with or without build number) is up to date', () {
      final list = [rel('v1.13.0', all), rel('v1.12.0', all)];
      for (final current in ['1.13.0', '1.13.0+11300']) {
        expect(pickUpdate(list, current, 'Spotiguess-Android.apk', requiredAsset: 'Spotiguess-Android.apk'), isNull);
      }
      expect(pickUpdate(list, '1.12.0', 'Spotiguess-Android.apk', requiredAsset: 'Spotiguess-Android.apk')!.version,
          '1.13.0');
    });

    test('a release missing this device\'s file is skipped', () {
      // 1.13.0 had no iPhone file: an iPhone on 1.12.0 has nothing to install.
      final list = [
        rel('v1.13.0', ['Spotiguess-Android.apk', 'Spotiguess-Setup.exe']),
        rel('v1.12.0', all),
      ];
      expect(pickUpdate(list, '1.12.0', null, requiredAsset: 'Spotiguess-unsigned.ipa'), isNull);
      expect(pickUpdate(list, '1.11.0', null, requiredAsset: 'Spotiguess-unsigned.ipa')!.version, '1.12.0');
      expect(pickUpdate(list, '1.12.0', 'Spotiguess-Setup.exe', requiredAsset: 'Spotiguess-Setup.exe')!.version,
          '1.13.0');
    });

    test('drafts and pre-releases are never offered', () {
      final list = [
        {...rel('v1.14.0', all), 'draft': true},
        {...rel('v1.13.1', all), 'prerelease': true},
        rel('v1.13.0', all),
      ];
      expect(pickUpdate(list, '1.13.0', 'Spotiguess-Android.apk'), isNull);
    });

    // The release workflow runs this with the version it is publishing and
    // the version the built app reports (RELEASE_VERSION / BUILT_VERSION).
    test('the release being published', () {
      const release = String.fromEnvironment('RELEASE_VERSION');
      const built = String.fromEnvironment('BUILT_VERSION');
      if (release.isEmpty || built.isEmpty) return;
      expect(pickUpdate([rel('v$release', all)], built, 'Spotiguess-Android.apk'), isNull,
          reason: 'An app reporting $built would keep offering release $release');
    });
  });
}
