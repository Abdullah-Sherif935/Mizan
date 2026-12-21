import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/update/app_update_service.dart';
import '../../../shared/widgets/common_widgets.dart';

String _formatBytes(int bytes) {
  if (bytes <= 0) return '0 MB';
  final mb = bytes / (1024 * 1024);
  return '${mb.toStringAsFixed(1)} MB';
}

/// Compact banner shown at the top of the Home Dashboard whenever a newer GitHub release is found.
class HomeUpdateBanner extends ConsumerWidget {
  const HomeUpdateBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final update = ref.watch(appUpdateControllerProvider);
    if (!update.shouldShowHomeBanner || update.latestRelease == null) {
      return const SizedBox.shrink();
    }

    final isAr = AppLocalizations.of(context).isArabic;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final release = update.latestRelease!;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => showAppUpdateSheet(context),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isDark
                    ? [
                        AppColors.primary.withValues(alpha: 0.24),
                        const Color(0xFF0284C7).withValues(alpha: 0.16),
                      ]
                    : [
                        AppColors.primary.withValues(alpha: 0.12),
                        const Color(0xFF0284C7).withValues(alpha: 0.08),
                      ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: isDark ? 0.40 : 0.28),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.system_update_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isAr
                            ? 'تحديث جديد متاح (v${release.version})'
                            : 'Update Available (v${release.version})',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: isDark ? Colors.white : AppColors.primaryDark,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isAr
                            ? 'اضغط للتنزيل والتثبيت التلقائي بدون حذف بياناتك'
                            : 'Tap to download & install in-place without losing data',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => showAppUpdateSheet(context),
                  child: Text(isAr ? 'تحديث' : 'Update'),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: isAr ? 'لاحقاً' : 'Later',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => ref
                      .read(appUpdateControllerProvider.notifier)
                      .dismissBannerForCurrentRelease(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Dedicated "App Updates" card inside SettingsScreen showing Installed vs GitHub version
/// with automatic in-app APK download & native PackageInstaller launch.
class AppUpdateSettingsCard extends ConsumerWidget {
  const AppUpdateSettingsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final update = ref.watch(appUpdateControllerProvider);
    final isAr = AppLocalizations.of(context).isArabic;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final release = update.latestRelease;

    final statusColor = update.hasUpdate
        ? AppColors.warning
        : (release != null ? AppColors.income : theme.colorScheme.onSurfaceVariant);

    final statusLabel = update.isChecking
        ? (isAr ? 'جاري الفحص...' : 'Checking...')
        : update.hasUpdate
            ? (isAr ? 'تحديث جديد متاح' : 'Update Available')
            : (release != null
                ? (isAr ? 'محدّث لآخر إصدار' : 'Up to Date')
                : (isAr ? 'اضغط للفحص' : 'Tap to check'));

    return MizanCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.system_update_rounded, color: AppColors.primary, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isAr ? 'تحديثات التطبيق' : 'App Updates',
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      isAr
                          ? 'تحديث مباشر وتلقائي من GitHub بدون حذف بياناتك'
                          : 'Automatic direct updates from GitHub without losing data',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: isDark ? 0.22 : 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Current vs Latest GitHub Version Comparison
          Row(
            children: [
              Expanded(
                child: _VersionPill(
                  label: isAr ? 'الإصدار المثبّت' : 'Installed Version',
                  value: 'v${update.installedVersion}',
                  accent: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _VersionPill(
                  label: isAr ? 'أحدث إصدار (GitHub)' : 'Latest on GitHub',
                  value: release != null ? 'v${release.version}' : '—',
                  accent: update.hasUpdate ? AppColors.primary : AppColors.income,
                ),
              ),
            ],
          ),

          // Release Notes preview when update is available
          if (update.hasUpdate && release != null && release.cleanNotes.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest
                    .withValues(alpha: isDark ? 0.35 : 0.55),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isAr ? 'ما الجديد في الإصدار v${release.version}:' : 'What\'s New in v${release.version}:',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    release.cleanNotes,
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
                  ),
                ],
              ),
            ),
          ],

          // Permission Guidance Banner (Android 8+ first-time only)
          if (update.needsInstallPermission) ...[
            const SizedBox(height: 12),
            _InstallPermissionBanner(
              isAr: isAr,
              onOpenSettings: () =>
                  ref.read(appUpdateControllerProvider.notifier).openInstallPermissionSettings(),
            ),
          ],

          // Live Download Progress Bar
          if (update.isDownloading) ...[
            const SizedBox(height: 12),
            _DownloadProgressView(
              isAr: isAr,
              progress: update.downloadProgress,
              downloadedBytes: update.downloadedBytes,
              totalBytes: update.totalBytes,
              onCancel: () => ref.read(appUpdateControllerProvider.notifier).cancelDownload(),
            ),
          ],

          // Error message if check/download failed
          if (update.error != null) ...[
            const SizedBox(height: 10),
            Text(
              isAr
                  ? 'تعذّر الاتصال بخادم التحديثات. تأكد من اتصالك بالإنترنت وحاول مجدداً.'
                  : 'Could not reach update server. Check your internet connection and retry.',
              style: theme.textTheme.bodySmall?.copyWith(color: AppColors.expense),
            ),
          ],

          const SizedBox(height: 14),

          // Action Buttons
          Row(
            children: [
              if (update.hasUpdate && !update.isDownloading) ...[
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => ref
                        .read(appUpdateControllerProvider.notifier)
                        .downloadAndInstallUpdate(),
                    icon: Icon(
                      update.downloadedApkPath != null
                          ? Icons.install_mobile_rounded
                          : Icons.download_rounded,
                      size: 18,
                    ),
                    label: Text(
                      update.downloadedApkPath != null
                          ? (isAr ? 'تثبيت التحديث الآن' : 'Install Update Now')
                          : (isAr
                              ? 'تحديث تلقائي${release!.formattedSize.isNotEmpty ? ' (${release.formattedSize})' : ''}'
                              : 'Update Now${release!.formattedSize.isNotEmpty ? ' (${release.formattedSize})' : ''}'),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.outlined(
                  tooltip: isAr ? 'إعادة الفحص' : 'Re-check',
                  onPressed: update.isChecking
                      ? null
                      : () => ref
                          .read(appUpdateControllerProvider.notifier)
                          .checkForUpdates(silent: false),
                  icon: update.isChecking
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded, size: 20),
                ),
              ] else if (!update.isDownloading) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: update.isChecking
                        ? null
                        : () async {
                            await ref
                                .read(appUpdateControllerProvider.notifier)
                                .checkForUpdates(silent: false);
                            if (!context.mounted) return;
                            final next = ref.read(appUpdateControllerProvider);
                            if (next.error == null && !next.hasUpdate) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    isAr
                                        ? 'أنت تستخدم أحدث إصدار من ميزان (v${next.installedVersion})'
                                        : 'You are already on the latest version (v${next.installedVersion})',
                                  ),
                                ),
                              );
                            }
                          },
                    icon: update.isChecking
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(
                      update.isChecking
                          ? (isAr ? 'جاري البحث عن تحديثات...' : 'Checking for updates...')
                          : (isAr ? 'فحص التحديثات الآن' : 'Check for Updates'),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Interactive bottom sheet triggered from the Home Update Banner to inspect release notes
/// and download/install the new APK seamlessly.
Future<void> showAppUpdateSheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetCtx) => const _AppUpdateBottomSheet(),
  );
}

class _AppUpdateBottomSheet extends ConsumerWidget {
  const _AppUpdateBottomSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final update = ref.watch(appUpdateControllerProvider);
    final release = update.latestRelease;
    final isAr = AppLocalizations.of(context).isArabic;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    if (release == null) {
      return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0F766E), Color(0xFF0284C7)],
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.rocket_launch_rounded, color: Colors.white, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isAr
                            ? 'تحديث جديد متاح — ميزان v${release.version}'
                            : 'New Update Ready — Mizan v${release.version}',
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isAr
                            ? 'إصدارك الحالي: v${update.installedVersion}${release.formattedSize.isNotEmpty ? ' • الحجم: ${release.formattedSize}' : ''}'
                            : 'Current: v${update.installedVersion}${release.formattedSize.isNotEmpty ? ' • Size: ${release.formattedSize}' : ''}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Reassurance pill: In-place upgrade, zero data loss
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.income.withValues(alpha: isDark ? 0.16 : 0.10),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.income.withValues(alpha: 0.30)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.verified_user_outlined, color: AppColors.income, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isAr
                          ? 'سيتم التحديث مباشرة فوق نسختك الحالية بدون حذف التطبيق أو فقدان أي معاملات أو حسابات.'
                          : 'Installs directly over your current app — no uninstall needed and zero data loss.',
                      style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),

            if (release.cleanNotes.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                isAr ? 'ما الجديد في هذا الإصدار:' : 'Release Notes:',
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Container(
                constraints: const BoxConstraints(maxHeight: 200),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest
                      .withValues(alpha: isDark ? 0.35 : 0.55),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    release.cleanNotes,
                    style: theme.textTheme.bodySmall?.copyWith(height: 1.5),
                  ),
                ),
              ),
            ],

            if (update.needsInstallPermission) ...[
              const SizedBox(height: 14),
              _InstallPermissionBanner(
                isAr: isAr,
                onOpenSettings: () =>
                    ref.read(appUpdateControllerProvider.notifier).openInstallPermissionSettings(),
              ),
            ],

            if (update.isDownloading) ...[
              const SizedBox(height: 14),
              _DownloadProgressView(
                isAr: isAr,
                progress: update.downloadProgress,
                downloadedBytes: update.downloadedBytes,
                totalBytes: update.totalBytes,
                onCancel: () => ref.read(appUpdateControllerProvider.notifier).cancelDownload(),
              ),
            ],

            if (update.error != null) ...[
              const SizedBox(height: 10),
              Text(
                isAr
                    ? 'حدث خطأ أثناء التحميل. تأكد من الاتصال بالإنترنت وحاول مرة أخرى.'
                    : 'Download failed. Please verify your connection and retry.',
                style: theme.textTheme.bodySmall?.copyWith(color: AppColors.expense),
              ),
            ],

            const SizedBox(height: 18),

            if (!update.isDownloading)
              Row(
                children: [
                  OutlinedButton(
                    onPressed: () {
                      ref.read(appUpdateControllerProvider.notifier).dismissBannerForCurrentRelease();
                      Navigator.of(context).pop();
                    },
                    child: Text(isAr ? 'لاحقاً' : 'Later'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 48),
                      ),
                      onPressed: () => ref
                          .read(appUpdateControllerProvider.notifier)
                          .downloadAndInstallUpdate(),
                      icon: Icon(
                        update.downloadedApkPath != null
                            ? Icons.install_mobile_rounded
                            : Icons.download_rounded,
                      ),
                      label: Text(
                        update.downloadedApkPath != null
                            ? (isAr ? 'تثبيت التحديث الآن' : 'Install Update Now')
                            : (isAr ? 'تحميل وتثبيت تلقائي' : 'Download & Install'),
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _VersionPill extends StatelessWidget {
  const _VersionPill({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest
            .withValues(alpha: isDark ? 0.30 : 0.50),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }
}

class _DownloadProgressView extends StatelessWidget {
  const _DownloadProgressView({
    required this.isAr,
    required this.progress,
    required this.downloadedBytes,
    required this.totalBytes,
    required this.onCancel,
  });

  final bool isAr;
  final double progress;
  final int downloadedBytes;
  final int totalBytes;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pct = (progress * 100).round();
    final sizeText = totalBytes > 0
        ? '${_formatBytes(downloadedBytes)} / ${_formatBytes(totalBytes)}'
        : _formatBytes(downloadedBytes);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  isAr ? 'جاري تحميل التحديث... $pct%' : 'Downloading update... $pct%',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
              ),
              Text(
                sizeText,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  foregroundColor: AppColors.expense,
                ),
                onPressed: onCancel,
                child: Text(isAr ? 'إلغاء' : 'Cancel'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: totalBytes > 0 ? progress : null,
              minHeight: 7,
            ),
          ),
        ],
      ),
    );
  }
}

class _InstallPermissionBanner extends StatelessWidget {
  const _InstallPermissionBanner({
    required this.isAr,
    required this.onOpenSettings,
  });

  final bool isAr;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.40)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.admin_panel_settings_outlined, color: AppColors.warning, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isAr
                      ? 'مطلوب إذن التثبيت (لمرة واحدة فقط)'
                      : 'Install Permission Needed (One-Time)',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.warning,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            isAr
                ? 'اضغط الزر بالأسفل وفعّل «السماح من هذا المصدر» لتطبيق ميزان، ثم ارجع للتطبيق ليبدأ التثبيت تلقائياً.'
                : 'Tap below to enable "Allow from this source" for Mizan, then return to start installation automatically.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 10),
          FilledButton.tonalIcon(
            onPressed: onOpenSettings,
            icon: const Icon(Icons.settings_rounded, size: 18),
            label: Text(isAr ? 'فتح إذن التثبيت' : 'Allow App Updates'),
          ),
        ],
      ),
    );
  }
}
