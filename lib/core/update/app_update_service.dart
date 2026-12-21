import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, File, Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../features/settings/presentation/preferences_controller.dart';
import '../notifications/notification_service.dart';

/// Semantic version parsing & comparison helper (supports `v1.0.11`, `1.0.10+11`, etc.).
class AppVersion {
  const AppVersion._();

  /// Fallback version kept in sync with pubspec.yaml (used on Web/desktop/tests;
  /// Android always reads the true installed APK version via PackageManager).
  static const String fallbackVersion = '1.0.10';
  static const int fallbackBuildNumber = 11;

  static String normalize(String raw) {
    var v = raw.trim();
    if (v.startsWith('v') || v.startsWith('V')) {
      v = v.substring(1);
    }
    final plusIdx = v.indexOf('+');
    if (plusIdx != -1) v = v.substring(0, plusIdx);
    final dashIdx = v.indexOf('-');
    if (dashIdx != -1) v = v.substring(0, dashIdx);
    return v.trim();
  }

  static List<int> _parts(String raw) {
    final clean = normalize(raw);
    if (clean.isEmpty) return const [0, 0, 0];
    final segs = clean.split('.');
    return List<int>.generate(
      3,
      (i) => i < segs.length ? (int.tryParse(segs[i].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0) : 0,
    );
  }

  /// Returns > 0 if [a] > [b], 0 if equal, < 0 if [a] < [b].
  static int compare(String a, String b) {
    final pa = _parts(a);
    final pb = _parts(b);
    for (var i = 0; i < 3; i++) {
      if (pa[i] != pb[i]) return pa[i].compareTo(pb[i]);
    }
    return 0;
  }

  static bool isNewer(String remoteVersion, String installedVersion) =>
      compare(remoteVersion, installedVersion) > 0;
}

class GitHubReleaseInfo {
  const GitHubReleaseInfo({
    required this.tagName,
    required this.version,
    required this.name,
    required this.releaseNotes,
    required this.apkDownloadUrl,
    required this.htmlUrl,
    this.apkSizeBytes = 0,
    this.publishedAt,
  });

  final String tagName;
  final String version;
  final String name;
  final String releaseNotes;
  final String apkDownloadUrl;
  final String htmlUrl;
  final int apkSizeBytes;
  final DateTime? publishedAt;

  String get formattedSize {
    if (apkSizeBytes <= 0) return '';
    final mb = apkSizeBytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  /// Strips noisy Markdown markers so release notes look crisp inside mobile cards.
  String get cleanNotes {
    final lines = releaseNotes
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .map((l) {
          if (l.startsWith('### ')) return l.substring(4);
          if (l.startsWith('## ')) return l.substring(3);
          if (l.startsWith('# ')) return l.substring(2);
          return l.replaceAll('**', '').replaceAll('`', '');
        })
        .toList();
    return lines.join('\n');
  }

  factory GitHubReleaseInfo.fromJson(Map<String, dynamic> json) {
    final tag = (json['tag_name'] as String?) ?? '';
    final version = AppVersion.normalize(tag);
    final assets = (json['assets'] as List<dynamic>?) ?? const [];

    String apkUrl = AppUpdateService.fallbackApkUrl;
    int apkSize = 0;

    for (final raw in assets) {
      if (raw is! Map) continue;
      final assetName = (raw['name'] as String?) ?? '';
      if (assetName.toLowerCase().endsWith('.apk')) {
        final dl = raw['browser_download_url'] as String?;
        if (dl != null && dl.isNotEmpty) {
          apkUrl = dl;
          apkSize = (raw['size'] as num?)?.toInt() ?? 0;
          break;
        }
      }
    }

    return GitHubReleaseInfo(
      tagName: tag.isNotEmpty ? tag : 'v$version',
      version: version,
      name: (json['name'] as String?) ?? (tag.isNotEmpty ? 'Mizan $tag' : 'Mizan'),
      releaseNotes: (json['body'] as String?) ?? '',
      apkDownloadUrl: apkUrl,
      htmlUrl: (json['html_url'] as String?) ?? AppUpdateService.releasesPageUrl,
      apkSizeBytes: apkSize,
      publishedAt: json['published_at'] != null
          ? DateTime.tryParse(json['published_at'] as String)
          : null,
    );
  }
}

class AppUpdateState {
  const AppUpdateState({
    this.installedVersion = AppVersion.fallbackVersion,
    this.installedBuildNumber = AppVersion.fallbackBuildNumber,
    this.latestRelease,
    this.isChecking = false,
    this.isDownloading = false,
    this.downloadProgress = 0.0,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.downloadedApkPath,
    this.needsInstallPermission = false,
    this.lastCheckedAt,
    this.dismissedVersion,
    this.error,
  });

  final String installedVersion;
  final int installedBuildNumber;
  final GitHubReleaseInfo? latestRelease;
  final bool isChecking;
  final bool isDownloading;
  final double downloadProgress;
  final int downloadedBytes;
  final int totalBytes;
  final String? downloadedApkPath;
  final bool needsInstallPermission;
  final DateTime? lastCheckedAt;
  final String? dismissedVersion;
  final String? error;

  bool get hasUpdate =>
      latestRelease != null &&
      latestRelease!.version.isNotEmpty &&
      AppVersion.isNewer(latestRelease!.version, installedVersion);

  bool get shouldShowHomeBanner =>
      hasUpdate && dismissedVersion != latestRelease!.version;

  bool get isAndroid => !kIsWeb && Platform.isAndroid;

  AppUpdateState copyWith({
    String? installedVersion,
    int? installedBuildNumber,
    GitHubReleaseInfo? latestRelease,
    bool clearRelease = false,
    bool? isChecking,
    bool? isDownloading,
    double? downloadProgress,
    int? downloadedBytes,
    int? totalBytes,
    String? downloadedApkPath,
    bool clearDownloadedApkPath = false,
    bool? needsInstallPermission,
    DateTime? lastCheckedAt,
    String? dismissedVersion,
    String? error,
    bool clearError = false,
  }) {
    return AppUpdateState(
      installedVersion: installedVersion ?? this.installedVersion,
      installedBuildNumber: installedBuildNumber ?? this.installedBuildNumber,
      latestRelease: clearRelease ? null : (latestRelease ?? this.latestRelease),
      isChecking: isChecking ?? this.isChecking,
      isDownloading: isDownloading ?? this.isDownloading,
      downloadProgress: downloadProgress ?? this.downloadProgress,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      downloadedApkPath:
          clearDownloadedApkPath ? null : (downloadedApkPath ?? this.downloadedApkPath),
      needsInstallPermission: needsInstallPermission ?? this.needsInstallPermission,
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
      dismissedVersion: dismissedVersion ?? this.dismissedVersion,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// Native Android PackageInstaller + GitHub Releases OTA update service.
class AppUpdateService {
  AppUpdateService({http.Client? httpClient}) : _http = httpClient;

  static const String repoOwner = 'Abdullah-Sherif935';
  static const String repoName = 'Mizan';
  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/$repoOwner/$repoName/releases/latest';
  static const String releasesPageUrl =
      'https://github.com/$repoOwner/$repoName/releases/latest';
  static const String fallbackApkUrl =
      'https://github.com/$repoOwner/$repoName/releases/latest/download/Mizan.apk';

  static const MethodChannel _channel = MethodChannel('com.mizan.app/updater');

  final http.Client? _http;

  Future<({String versionName, int versionCode})> getInstalledVersion() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final map = await _channel.invokeMapMethod<String, dynamic>('getAppVersion');
        if (map != null) {
          final vName = AppVersion.normalize((map['versionName'] as String?) ?? '');
          final vCode = (map['versionCode'] as num?)?.toInt() ?? AppVersion.fallbackBuildNumber;
          if (vName.isNotEmpty) {
            return (versionName: vName, versionCode: vCode);
          }
        }
      } catch (_) {}
    }
    return (
      versionName: AppVersion.fallbackVersion,
      versionCode: AppVersion.fallbackBuildNumber,
    );
  }

  Future<GitHubReleaseInfo> fetchLatestRelease() async {
    final client = _http ?? http.Client();
    final ownsClient = _http == null;
    try {
      final response = await client
          .get(
            Uri.parse(latestReleaseApiUrl),
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'Mizan-Personal-Finance-App',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (response.statusCode != 200) {
        throw Exception('GitHub API returned HTTP ${response.statusCode}');
      }

      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      return GitHubReleaseInfo.fromJson(decoded);
    } finally {
      if (ownsClient) client.close();
    }
  }

  Future<bool> canRequestPackageInstalls() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('canRequestPackageInstalls');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openInstallPermissionSettings() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('openInstallPermissionSettings');
    } catch (_) {}
  }

  Future<bool> launchApkInstaller(String filePath) async {
    if (kIsWeb || !Platform.isAndroid) return false;
    final ok = await _channel.invokeMethod<bool>('installApk', {'filePath': filePath});
    return ok ?? false;
  }

  Future<Directory> _updatesDir() async {
    final temp = await getTemporaryDirectory();
    final dir = Directory('${temp.path}/updates');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Checks if the APK for [version] is already completely downloaded in cache.
  Future<String?> findCachedApk(String version, {int expectedBytes = 0}) async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final dir = await _updatesDir();
      final file = File('${dir.path}/Mizan-${AppVersion.normalize(version)}.apk');
      if (await file.exists()) {
        final len = await file.length();
        if (len > 1000000 && (expectedBytes <= 0 || len == expectedBytes)) {
          return file.path;
        }
      }
    } catch (_) {}
    return null;
  }

  /// Deletes older cached update APKs so device cache stays clean.
  Future<void> cleanupOldApks({String? keepVersion}) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final dir = await _updatesDir();
      final keepName = keepVersion == null
          ? null
          : 'Mizan-${AppVersion.normalize(keepVersion)}.apk';
      await for (final entity in dir.list()) {
        if (entity is File) {
          final base = entity.uri.pathSegments.isNotEmpty ? entity.uri.pathSegments.last : '';
          if (keepName != null && base == keepName) continue;
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }
}

class AppUpdateNotifier extends Notifier<AppUpdateState> {
  static const _kNotifiedVersion = 'mizan_notified_update_ver';
  static const _kDismissedVersion = 'mizan_dismissed_update_ver';
  static const _kAutoCheckCooldown = Duration(minutes: 30);

  http.Client? _activeDownloadClient;
  bool _downloadCancelled = false;

  AppUpdateService get _service => ref.read(appUpdateServiceProvider);

  @override
  AppUpdateState build() {
    Future.microtask(_bootstrapVersion);
    return const AppUpdateState();
  }

  Future<void> _bootstrapVersion() async {
    final info = await _service.getInstalledVersion();
    final prefs = await SharedPreferences.getInstance();
    final dismissed = prefs.getString(_kDismissedVersion);
    state = state.copyWith(
      installedVersion: info.versionName,
      installedBuildNumber: info.versionCode,
      dismissedVersion: dismissed,
    );
    // Clean up old cached APKs from previous versions on startup
    unawaited(_service.cleanupOldApks());
  }

  /// Checks GitHub Releases for a newer version.
  /// When [silent] is true, respects a 30-minute cooldown and swallows network errors gracefully.
  Future<void> checkForUpdates({bool silent = false}) async {
    if (state.isChecking || state.isDownloading) return;

    if (silent && state.lastCheckedAt != null) {
      if (DateTime.now().difference(state.lastCheckedAt!) < _kAutoCheckCooldown) {
        return;
      }
    }

    // Ensure installed version is loaded first
    final installed = await _service.getInstalledVersion();
    state = state.copyWith(
      installedVersion: installed.versionName,
      installedBuildNumber: installed.versionCode,
      isChecking: true,
      clearError: true,
    );

    try {
      final release = await _service.fetchLatestRelease();
      final cachedPath = await _service.findCachedApk(
        release.version,
        expectedBytes: release.apkSizeBytes,
      );

      state = state.copyWith(
        latestRelease: release,
        isChecking: false,
        lastCheckedAt: DateTime.now(),
        downloadedApkPath: cachedPath,
        clearDownloadedApkPath: cachedPath == null,
        clearError: true,
      );

      // Fire one-time audible notification when a brand-new release is detected on mobile
      if (AppVersion.isNewer(release.version, installed.versionName)) {
        await _notifyOnceIfNew(release);
      }
    } catch (e) {
      state = state.copyWith(
        isChecking: false,
        lastCheckedAt: silent ? state.lastCheckedAt : DateTime.now(),
        error: silent ? null : e.toString(),
      );
    }
  }

  Future<void> _notifyOnceIfNew(GitHubReleaseInfo release) async {
    if (!NotificationService.instance.isMobileNative) return;
    final prefs = await SharedPreferences.getInstance();
    final lastNotified = prefs.getString(_kNotifiedVersion);
    if (lastNotified == release.version) return;

    final userPrefs = ref.read(preferencesProvider);
    if (!userPrefs.notificationsEnabled) return;

    await prefs.setString(_kNotifiedVersion, release.version);
    await NotificationService.instance.showUpdateAvailableNotification(
      version: release.version,
      isArabic: userPrefs.localeCode == 'ar',
    );
  }

  Future<void> dismissBannerForCurrentRelease() async {
    final ver = state.latestRelease?.version;
    if (ver == null) return;
    state = state.copyWith(dismissedVersion: ver);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kDismissedVersion, ver);
  }

  /// Downloads the latest APK directly inside Mizan with live progress, then triggers
  /// Android's native in-place Package Installer (preserving all user data).
  Future<void> downloadAndInstallUpdate() async {
    final release = state.latestRelease;
    if (release == null || state.isDownloading) return;

    // On Web / non-Android, open the direct APK download URL cleanly
    if (!state.isAndroid) {
      final uri = Uri.parse(release.apkDownloadUrl);
      await launchUrl(uri, mode: LaunchMode.externalApplication);
      return;
    }

    // If APK is already downloaded & verified in cache, jump straight to install
    final existing = state.downloadedApkPath ??
        await _service.findCachedApk(release.version, expectedBytes: release.apkSizeBytes);
    if (existing != null) {
      state = state.copyWith(downloadedApkPath: existing, clearError: true);
      await _installWithPermissionCheck(existing);
      return;
    }

    _downloadCancelled = false;
    state = state.copyWith(
      isDownloading: true,
      downloadProgress: 0.0,
      downloadedBytes: 0,
      totalBytes: release.apkSizeBytes,
      needsInstallPermission: false,
      clearError: true,
    );

    final client = http.Client();
    _activeDownloadClient = client;
    File? partFile;

    try {
      final dir = await _service._updatesDir();
      await _service.cleanupOldApks(keepVersion: release.version);

      final finalFile = File('${dir.path}/Mizan-${AppVersion.normalize(release.version)}.apk');
      partFile = File('${finalFile.path}.part');
      if (await partFile.exists()) await partFile.delete();

      final request = http.Request('GET', Uri.parse(release.apkDownloadUrl))
        ..headers['User-Agent'] = 'Mizan-Personal-Finance-App';
      final streamed = await client.send(request).timeout(const Duration(seconds: 25));

      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        throw Exception('Download failed (HTTP ${streamed.statusCode})');
      }

      final total = streamed.contentLength ?? release.apkSizeBytes;
      state = state.copyWith(totalBytes: total);

      final sink = partFile.openWrite();
      var received = 0;
      var lastEmitMs = 0;

      try {
        await for (final chunk in streamed.stream) {
          if (_downloadCancelled) {
            throw const _DownloadCancelledException();
          }
          sink.add(chunk);
          received += chunk.length;

          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (nowMs - lastEmitMs >= 120 || (total > 0 && received >= total)) {
            lastEmitMs = nowMs;
            final progress = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
            state = state.copyWith(
              downloadedBytes: received,
              totalBytes: total > 0 ? total : received,
              downloadProgress: progress,
            );
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      if (_downloadCancelled) {
        throw const _DownloadCancelledException();
      }

      final actualSize = await partFile.length();
      if (actualSize < 1000000) {
        throw Exception('Downloaded APK appears incomplete ($actualSize bytes)');
      }

      if (await finalFile.exists()) await finalFile.delete();
      await partFile.rename(finalFile.path);

      state = state.copyWith(
        isDownloading: false,
        downloadProgress: 1.0,
        downloadedBytes: actualSize,
        totalBytes: actualSize,
        downloadedApkPath: finalFile.path,
        clearError: true,
      );

      await _installWithPermissionCheck(finalFile.path);
    } on _DownloadCancelledException {
      if (partFile != null && await partFile.exists()) {
        try {
          await partFile.delete();
        } catch (_) {}
      }
      state = state.copyWith(
        isDownloading: false,
        downloadProgress: 0.0,
        downloadedBytes: 0,
        clearError: true,
      );
    } catch (e) {
      if (partFile != null && await partFile.exists()) {
        try {
          await partFile.delete();
        } catch (_) {}
      }
      state = state.copyWith(
        isDownloading: false,
        downloadProgress: 0.0,
        error: e.toString(),
      );
    } finally {
      _activeDownloadClient = null;
      client.close();
    }
  }

  void cancelDownload() {
    if (!state.isDownloading) return;
    _downloadCancelled = true;
    try {
      _activeDownloadClient?.close();
    } catch (_) {}
  }

  Future<void> _installWithPermissionCheck(String apkPath) async {
    final allowed = await _service.canRequestPackageInstalls();
    if (!allowed) {
      state = state.copyWith(needsInstallPermission: true, clearError: true);
      return;
    }
    state = state.copyWith(needsInstallPermission: false, clearError: true);
    try {
      await _service.launchApkInstaller(apkPath);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> openInstallPermissionSettings() async {
    await _service.openInstallPermissionSettings();
  }

  /// Called when app resumes from Android Settings after granting "Install unknown apps".
  Future<void> retryInstallAfterPermissionReturn() async {
    if (!state.needsInstallPermission || state.downloadedApkPath == null) return;
    final allowed = await _service.canRequestPackageInstalls();
    if (allowed) {
      state = state.copyWith(needsInstallPermission: false, clearError: true);
      await _service.launchApkInstaller(state.downloadedApkPath!);
    }
  }
}

class _DownloadCancelledException implements Exception {
  const _DownloadCancelledException();
}

final appUpdateServiceProvider = Provider<AppUpdateService>((ref) => AppUpdateService());

final appUpdateControllerProvider =
    NotifierProvider<AppUpdateNotifier, AppUpdateState>(AppUpdateNotifier.new);
