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
}
