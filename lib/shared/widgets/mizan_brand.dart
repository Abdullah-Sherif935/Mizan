import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../features/dashboard/data/dashboard_repository.dart';
import '../../features/settings/presentation/preferences_controller.dart';
import '../../core/l10n/app_localizations.dart';

/// Curated preset logo definition for Mizan.
class MizanLogoPreset {
  const MizanLogoPreset({
    required this.key,
    required this.nameEn,
    required this.nameAr,
    required this.icon,
    required this.gradient,
    this.iconColor = Colors.white,
  });

  final String key;
  final String nameEn;
  final String nameAr;
  final IconData icon;
  final List<Color> gradient;
  final Color iconColor;

  String localizedName(bool isArabic) => isArabic ? nameAr : nameEn;
}

/// 8 pre-designed fintech logos users can choose from in Settings.
class MizanLogoCatalog {
  const MizanLogoCatalog._();

  static const List<MizanLogoPreset> presets = [
    MizanLogoPreset(
      key: 'classic_scale',
      nameEn: 'Classic Mizan',
      nameAr: 'ميزان كلاسيك',
      icon: Icons.balance_rounded,
      gradient: [Color(0xFF0F766E), Color(0xFF14B8A6)],
    ),
    MizanLogoPreset(
      key: 'royal_gold',
      nameEn: 'Royal Gold',
      nameAr: 'الذهبي الملكي',
      icon: Icons.balance_rounded,
      gradient: [Color(0xFF1E293B), Color(0xFF0F172A)],
      iconColor: Color(0xFFFBBF24),
    ),
    MizanLogoPreset(
      key: 'emerald_vault',
      nameEn: 'Emerald Vault',
      nameAr: 'الخزنة الخضراء',
      icon: Icons.account_balance_wallet_rounded,
      gradient: [Color(0xFF047857), Color(0xFF10B981)],
    ),
    MizanLogoPreset(
      key: 'ocean_crest',
      nameEn: 'Ocean Crest',
      nameAr: 'جوهرة المحيط',
      icon: Icons.diamond_outlined,
      gradient: [Color(0xFF0369A1), Color(0xFF06B6D4)],
    ),
    MizanLogoPreset(
      key: 'crescent_wealth',
      nameEn: 'Indigo Star',
      nameAr: 'نجمة النيلي',
      icon: Icons.auto_awesome_rounded,
      gradient: [Color(0xFF4338CA), Color(0xFF8B5CF6)],
    ),
    MizanLogoPreset(
      key: 'shield_ledger',
      nameEn: 'Shield Ledger',
      nameAr: 'درع الأمان',
      icon: Icons.verified_user_rounded,
      gradient: [Color(0xFF0F766E), Color(0xFF0284C7)],
    ),
    MizanLogoPreset(
      key: 'sunset_growth',
      nameEn: 'Sunset Growth',
      nameAr: 'نمو الغروب',
      icon: Icons.trending_up_rounded,
      gradient: [Color(0xFFD97706), Color(0xFFF43F5E)],
    ),
    MizanLogoPreset(
      key: 'minimal_mono',
      nameEn: 'Minimal Mono',
      nameAr: 'عصري أحادي',
      icon: Icons.pie_chart_rounded,
      gradient: [Color(0xFF334155), Color(0xFF64748B)],
    ),
  ];

  static MizanLogoPreset byKey(String key) {
    return presets.firstWhere(
      (p) => p.key == key,
      orElse: () => presets.first,
    );
  }
}

/// Animated logo emblem reflecting the user's selected preset from [preferencesProvider].
class MizanLogoBadge extends ConsumerWidget {
  const MizanLogoBadge({
    super.key,
    this.size = 38,
    this.presetOverride,
  });

  final double size;
  final MizanLogoPreset? presetOverride;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final logoKey = presetOverride?.key ?? ref.watch(preferencesProvider).logoKey;
    final preset = presetOverride ?? MizanLogoCatalog.byKey(logoKey);

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 280),
      transitionBuilder: (child, anim) => ScaleTransition(
        scale: Tween<double>(begin: 0.85, end: 1.0).animate(
          CurvedAnimation(parent: anim, curve: Curves.easeOutBack),
        ),
        child: FadeTransition(opacity: anim, child: child),
      ),
      child: Container(
        key: ValueKey(preset.key),
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: preset.gradient,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(size * 0.3),
          boxShadow: [
            BoxShadow(
              color: preset.gradient.first.withValues(alpha: 0.34),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Icon(
          preset.icon,
          color: preset.iconColor,
          size: size * 0.56,
        ),
      ),
    );
  }
}

/// Subtle fintech ambient background for Light and Dark modes with soft radial glow orbs.
class MizanAmbientBackground extends StatelessWidget {
  const MizanAmbientBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Stack(
      children: [
        Positioned.fill(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 350),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isDark
                    ? const [Color(0xFF070D19), Color(0xFF0C1526), Color(0xFF09111F)]
                    : const [Color(0xFFF3F7FA), Color(0xFFF8FAFC), Color(0xFFEDF5F4)],
              ),
            ),
          ),
        ),
        // Subtle top-end Emerald glow
        Positioned(
          top: -90,
          right: -70,
          child: IgnorePointer(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 400),
              width: 280,
              height: 280,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    (isDark ? const Color(0xFF14B8A6) : const Color(0xFF0F766E))
                        .withValues(alpha: isDark ? 0.14 : 0.08),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ),
        // Subtle bottom-start Ocean Blue glow
        Positioned(
          bottom: -110,
          left: -80,
          child: IgnorePointer(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 400),
              width: 300,
              height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    (isDark ? const Color(0xFF0284C7) : const Color(0xFF38BDF8))
                        .withValues(alpha: isDark ? 0.12 : 0.07),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// Lightweight, 60fps subtle entrance animation (fade + gentle slide).
class MizanFadeSlide extends StatelessWidget {
  const MizanFadeSlide({
    super.key,
    required this.child,
    this.delayMs = 0,
    this.offsetY = 12,
  });

  final Widget child;
  final int delayMs;
  final double offsetY;

  @override
  Widget build(BuildContext context) {
    final totalMs = 260 + delayMs.clamp(0, 240);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: totalMs),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, (1 - value) * offsetY),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// Unified Monthly / Yearly quick period switcher bar used on both Home Dashboard & Transactions.
class MizanPeriodSwitcherBar extends StatelessWidget {
  const MizanPeriodSwitcherBar({
    super.key,
    required this.mode,
    required this.periodLabel,
    required this.onModeChanged,
    required this.onPrevious,
    required this.onNext,
  });

  final DashboardPeriodMode mode;
  final String periodLabel;
  final ValueChanged<DashboardPeriodMode> onModeChanged;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Row(
      children: [
        SegmentedButton<DashboardPeriodMode>(
          segments: [
            ButtonSegment(
              value: DashboardPeriodMode.monthly,
              label: Text(l10n.t('period_monthly'), maxLines: 1, softWrap: false),
            ),
            ButtonSegment(
              value: DashboardPeriodMode.yearly,
              label: Text(l10n.t('period_yearly'), maxLines: 1, softWrap: false),
            ),
          ],
          selected: {mode},
          showSelectedIcon: false,
          onSelectionChanged: (s) => onModeChanged(s.first),
        ),
        const Spacer(),
        IconButton(
          onPressed: onPrevious,
          icon: const Icon(Icons.chevron_left),
          visualDensity: VisualDensity.compact,
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.2),
                end: Offset.zero,
              ).animate(anim),
              child: child,
            ),
          ),
          child: Text(
            periodLabel,
            key: ValueKey(periodLabel),
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        IconButton(
          onPressed: onNext,
          icon: const Icon(Icons.chevron_right),
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }
}
