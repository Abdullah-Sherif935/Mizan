import 'package:flutter_test/flutter_test.dart';
import 'package:mizan/core/update/app_update_service.dart';

void main() {
  group('AppVersion semantic comparison', () {
    test('normalizes leading v and build numbers', () {
      expect(AppVersion.normalize('v1.0.11'), '1.0.11');
      expect(AppVersion.normalize('V1.2.3+15'), '1.2.3');
      expect(AppVersion.normalize('1.0.10-beta'), '1.0.10');
    });

    test('compares major, minor, and patch versions numerically', () {
      expect(AppVersion.isNewer('v1.0.11', '1.0.10'), isTrue);
      expect(AppVersion.isNewer('v1.0.10', '1.0.9'), isTrue);
      expect(AppVersion.isNewer('v1.1.0', '1.0.99'), isTrue);
      expect(AppVersion.isNewer('v2.0.0', '1.9.9'), isTrue);
      expect(AppVersion.isNewer('v1.0.10', '1.0.10'), isFalse);
      expect(AppVersion.isNewer('v1.0.9', '1.0.10'), isFalse);
    });
  });

  group('GitHubReleaseInfo JSON parsing', () {
    test('extracts tag, APK asset URL, byte size, and clean notes', () {
      final info = GitHubReleaseInfo.fromJson({
        'tag_name': 'v1.0.11',
        'name': 'Mizan v1.0.11 (Android APK)',
        'html_url': 'https://github.com/Abdullah-Sherif935/Mizan/releases/tag/v1.0.11',
        'body': '## What is New\n- **Auto Updater**: Direct APK updates\n- `PDF` downloads',
        'published_at': '2026-12-21T10:00:00Z',
        'assets': [
          {
            'name': 'checksums.txt',
            'size': 256,
            'browser_download_url': 'https://example.com/checksums.txt',
          },
          {
            'name': 'Mizan.apk',
            'size': 41943040,
            'browser_download_url':
                'https://github.com/Abdullah-Sherif935/Mizan/releases/download/v1.0.11/Mizan.apk',
          },
        ],
      });

      expect(info.version, '1.0.11');
      expect(info.apkSizeBytes, 41943040);
      expect(info.formattedSize, '40.0 MB');
      expect(info.apkDownloadUrl, endsWith('/Mizan.apk'));
      expect(info.cleanNotes, contains('Auto Updater: Direct APK updates'));
      expect(info.cleanNotes, isNot(contains('**')));
    });

    test('falls back to latest Mizan.apk URL when assets list is empty', () {
      final info = GitHubReleaseInfo.fromJson({
        'tag_name': 'v1.0.12',
        'assets': [],
      });

      expect(info.version, '1.0.12');
      expect(info.apkDownloadUrl, AppUpdateService.fallbackApkUrl);
    });
  });

  group('AppUpdateState flags', () {
    test('hasUpdate and shouldShowHomeBanner respect dismissedVersion', () {
      final newer = GitHubReleaseInfo.fromJson({'tag_name': 'v1.0.11', 'assets': []});
      final same = GitHubReleaseInfo.fromJson({'tag_name': 'v1.0.10', 'assets': []});

      final withUpdate = AppUpdateState(installedVersion: '1.0.10', latestRelease: newer);
      expect(withUpdate.hasUpdate, isTrue);
      expect(withUpdate.shouldShowHomeBanner, isTrue);

      final dismissed = withUpdate.copyWith(dismissedVersion: '1.0.11');
      expect(dismissed.hasUpdate, isTrue);
      expect(dismissed.shouldShowHomeBanner, isFalse);

      final upToDate = AppUpdateState(installedVersion: '1.0.10', latestRelease: same);
      expect(upToDate.hasUpdate, isFalse);
      expect(upToDate.shouldShowHomeBanner, isFalse);
    });
  });
}
