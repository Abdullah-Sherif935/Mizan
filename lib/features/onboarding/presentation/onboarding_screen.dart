import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/mizan_brand.dart';
import '../../settings/presentation/preferences_controller.dart';

class _OnboardingSlideData {
  const _OnboardingSlideData({
    required this.icon,
    required this.accent,
    required this.badgeAr,
    required this.badgeEn,
    required this.titleAr,
    required this.titleEn,
    required this.subtitleAr,
    required this.subtitleEn,
    required this.bulletsAr,
    required this.bulletsEn,
  });

  final IconData icon;
  final Color accent;
  final String badgeAr;
  final String badgeEn;
  final String titleAr;
  final String titleEn;
  final String subtitleAr;
  final String subtitleEn;
  final List<String> bulletsAr;
  final List<String> bulletsEn;
}

const _kSlides = <_OnboardingSlideData>[
  _OnboardingSlideData(
    icon: Icons.account_balance_wallet_rounded,
    accent: Color(0xFF0F766E),
    badgeAr: 'لماذا ميزان مختلف؟',
    badgeEn: 'Why Mizan is Different',
    titleAr: 'نظام محاسبي حقيقي لكل حساباتك',
    titleEn: 'True Double-Entry Personal Accounting',
    subtitleAr:
        'ميزان ليس مجرد دفتر مصروفات عادي — كل حساب مالي (بنك، كاش، محفظة، كارت ائتمان) له رصيد مستقل وقيد مزدوج دقيق.',
    subtitleEn:
        'More than a simple expense tracker — every account (Bank, Cash, Wallet, Credit Card) has its own double-entry balance.',
    bulletsAr: [
      'إجمالي أموالك المتاحة حالياً أمامك فور فتح التطبيق.',
      'التحويل بين حساباتك لا يُحسب أبداً كدخل أو مصروف.',
      'حاسبة مالية مدمجة (+ − × ÷ وأزرار 00 و 000) في كل خانة مبلغ.',
    ],
    bulletsEn: [
      'See your exact available balance across all accounts at a glance.',
      'Transfers between accounts never distort income or expenses.',
      'Built-in Decimal calculator (+ − × ÷, 00 & 000) in every amount field.',
    ],
  ),
  _OnboardingSlideData(
    icon: Icons.architecture_rounded,
    accent: Color(0xFF0284C7),
    badgeAr: 'تتبّع التكاليف والأرباح',
    badgeEn: 'Project Cost & P&L Tracking',
    titleAr: 'إدارة المشاريع بشكل منفصل واحترافي',
    titleEn: 'Dedicated Projects & Cost Tracking',
    subtitleAr:
        'اربط مصروفاتك أو دخلك بمشاريع محددة (مثل تشطيب الشقة، السيارة، أو مشروع تجاري) مع خصم المبلغ من حسابك الفعلي.',
    subtitleEn:
        'Tag expenses or income to projects (Home Renovation, Car, Side Business) while money moves from your real accounts.',
    bulletsAr: [
      'يدعم مشاريع «مصاريف فقط» ومشاريع «دخل ومصاريف» لحساب صافي الربح.',
      'ميزانية اختيارية لكل مشروع مع تنبيه تلقائي عند 80% و 100%.',
      'رسم بياني للإنفاق حسب المشاريع واكتشاف «مصاريف أخرى» بضغطة واحدة.',
    ],
    bulletsEn: [
      'Supports Expense-Only and Income & Expense projects with live Net Profit.',
      'Optional project budget with automatic 80% & 100% alerts.',
      'Home donut chart by project with 1-tap filter for unassigned expenses.',
    ],
  ),
  _OnboardingSlideData(
    icon: Icons.groups_rounded,
    accent: Color(0xFFDB2777),
    badgeAr: 'ميزة حصرية في ميزان',
    badgeEn: 'Exclusive Mizan Feature',
    titleAr: 'نظام الجمعيات الذكي (الجمعيات)',
    titleEn: 'Smart Savings Circles (Gam’eya)',
    subtitleAr:
        'أقساط الجمعية ليست مصروفاً وقبض الدور ليس دخلاً! ميزان يحسب صافي موقفك تلقائياً دون إفساد تقاريرك.',
    subtitleEn:
        'Installments are never counted as expenses and payouts are never income — Mizan tracks your exact net position.',
    bulletsAr: [
      'اشترك في أكثر من جمعية مع دعم أدوار قبض متعددة في نفس الجمعية.',
      'يُضاف صافي موقفك تلقائياً ضمن «أموال لي عند الآخرين» أو «ديون عليّ».',
      'جدول شهور تفاعلي، عداد الشهور المتبقية، وتنبيهات قبل وفي يوم السداد.',
    ],
    bulletsEn: [
      'Run multiple simultaneous circles with one or more payout turns.',
      'Auto-classified under Money Owed to Me or Money I Owe.',
      'Interactive monthly schedule, remaining months badge, and payment alerts.',
    ],
  ),
  _OnboardingSlideData(
    icon: Icons.handshake_rounded,
    accent: Color(0xFFD97706),
    badgeAr: 'الديون والقروض',
    badgeEn: 'Debts & Multi-Account Loans',
    titleAr: 'تحكّم كامل في «لك» و «عليك»',
    titleEn: 'Complete Debt & Loan Management',
    subtitleAr:
        'سجّل الديون الشخصية والقروض الموزعة على أكثر من حساب، وتابع السداد الجزئي ومواعيد الاستحقاق بدقة.',
    subtitleEn:
        'Track personal debts, receive one loan split across Bank & Cash, and manage partial repayments accurately.',
    bulletsAr: [
      'إضافة مبلغ جديد على دين قائم لنفس الشخص بدون تكرار السجلات.',
      'استلام أو سداد مقسّم على أكثر من حساب في قيد واحد متوازن.',
      'جدولة مواعيد سداد متعددة وتنبيهات باليوم والساعة والمبلغ المخطط.',
    ],
    bulletsEn: [
      'Top up an existing person’s debt without creating duplicate records.',
      'Split loan receipts or repayments across multiple accounts atomically.',
      'Schedule installment reminders with exact date, time, and planned amount.',
    ],
  ),
  _OnboardingSlideData(
    icon: Icons.cloud_done_rounded,
    accent: Color(0xFF7C3AED),
    badgeAr: 'بدون انقطاع',
    badgeEn: 'Always Available',
    titleAr: 'يعمل 100% بدون إنترنت (Offline-First)',
    titleEn: 'Works 100% Offline Anywhere',
    subtitleAr:
        'حتى لو الواي فاي وبيانات الهاتف مغلقة، تصفّح بياناتك وسجّل معاملاتك وأقساطك بحرية تامة.',
    subtitleEn:
        'Even with Wi-Fi and mobile data off, browse your finances and record transactions, projects, and installments seamlessly.',
    bulletsAr: [
      'حفظ فوري على الجهاز وتحديث مباشر للأرصدة والمشاريع والجمعيات.',
      'مزامنة خلفية صامتة وتلقائية فور عودة الإنترنت بدون أي تدخل منك.',
      'حماية كاملة من تكرار القيود أو فقدان البيانات بفضل مفاتيح Idempotency.',
    ],
    bulletsEn: [
      'Saved locally in milliseconds with instant balance & report updates.',
      'Silent background auto-sync the moment connectivity returns.',
      'Idempotent FIFO sync prevents duplicate entries or silent overwrites.',
    ],
  ),
  _OnboardingSlideData(
    icon: Icons.verified_user_rounded,
    accent: Color(0xFF16A34A),
    badgeAr: 'خصوصية وتقارير احترافية',
    badgeEn: 'Bank-Grade Privacy & Reports',
    titleAr: 'أمان كامل، تقارير PDF، وتنبيهات ذكية',
    titleEn: 'Security, PDF Exports & Audible Alerts',
    subtitleAr:
        'كل بياناتك محمية ومعزولة تماماً، مع إمكانية تصدير تقاريرك كملف PDF منسّق ومشاركته في أي وقت.',
    subtitleEn:
        'Your financial records are strictly isolated with RLS, biometric lock protection, and formatted PDF statements.',
    bulletsAr: [
      'قفل بالبصمة ورمز الهاتف مع إخفاء تام للبيانات في الخلفية.',
      'وضع الخصوصية لإخفاء جميع الأرصدة بضغطة واحدة من الشريط العلوي.',
      'تصدير تقارير PDF عربية وإنجليزية منسّقة + تنبيهات خلفية بالصوت والاهتزاز.',
    ],
    bulletsEn: [
      'Opaque biometric app lock with privacy shield in Android Recents.',
      'One-tap Privacy Mode hides all balances immediately.',
      'Formatted Arabic & English PDF exports plus audible background reminders.',
    ],
  ),
];

/// Interactive multi-page Welcome & Feature Tour shown on first install,
/// after major app updates, or on-demand from Settings.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.onComplete,
    this.isUpdateTour = false,
  });

  final VoidCallback onComplete;
  final bool isUpdateTour;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _pageCtrl = PageController();
  int _index = 0;

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  void _next() {
    if (_index >= _kSlides.length - 1) {
      widget.onComplete();
      return;
    }
    _pageCtrl.nextPage(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  void _previous() {
    if (_index <= 0) return;
    _pageCtrl.previousPage(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(preferencesProvider);
    final isAr = prefs.localeCode == 'ar';
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final slide = _kSlides[_index];
    final isLast = _index == _kSlides.length - 1;
    final opaqueBg = isDark ? const Color(0xFF070F1C) : const Color(0xFFF3F8F7);

    return Material(
      color: opaqueBg,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 350),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isDark
                ? [
                    Color.alphaBlend(slide.accent.withValues(alpha: 0.16), const Color(0xFF070F1C)),
                    const Color(0xFF0B1526),
                    const Color(0xFF070F1C),
                  ]
                : [
                    Color.alphaBlend(slide.accent.withValues(alpha: 0.10), Colors.white),
                    const Color(0xFFF6FAF9),
                    Colors.white,
                  ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                children: [
                  // Top Bar: Brand + Language Switch + Skip
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 12, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const MizanLogoBadge(size: 34),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  isAr ? 'ميزان' : 'Mizan',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ),
                              if (widget.isUpdateTour) ...[
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Container(
                                    padding:
                                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: AppColors.primary.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      isAr ? 'دليل الميزات' : 'Guide',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        // Quick AR / EN language toggle right inside Onboarding
                        InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => ref
                              .read(preferencesProvider.notifier)
                              .setLocale(isAr ? 'en' : 'ar'),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerHighest
                                  .withValues(alpha: isDark ? 0.5 : 0.7),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              isAr ? 'EN' : 'عربي',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            minimumSize: const Size(44, 36),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: widget.onComplete,
                          child: Text(
                            isAr ? 'تخطي' : 'Skip',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Swipable Feature Pages
                  Expanded(
                    child: PageView.builder(
                      controller: _pageCtrl,
                      itemCount: _kSlides.length,
                      onPageChanged: (i) => setState(() => _index = i),
                      itemBuilder: (context, i) {
                        final s = _kSlides[i];
                        final bullets = isAr ? s.bulletsAr : s.bulletsEn;
                        return SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(22, 12, 22, 12),
                          child: Column(
                            children: [
                              const SizedBox(height: 8),
                              // Animated Hero Icon Emblem
                              Container(
                                width: 108,
                                height: 108,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(
                                    colors: [
                                      s.accent.withValues(alpha: isDark ? 0.34 : 0.18),
                                      s.accent.withValues(alpha: isDark ? 0.14 : 0.06),
                                    ],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                  border: Border.all(
                                    color: s.accent.withValues(alpha: 0.35),
                                    width: 1.5,
                                  ),
                                ),
                                child: Center(
                                  child: Container(
                                    width: 72,
                                    height: 72,
                                    decoration: BoxDecoration(
                                      color: s.accent,
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: s.accent.withValues(alpha: 0.38),
                                          blurRadius: 18,
                                          offset: const Offset(0, 8),
                                        ),
                                      ],
                                    ),
                                    child: Icon(s.icon, color: Colors.white, size: 36),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 18),

                              // Differentiator Pill Badge
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                                decoration: BoxDecoration(
                                  color: s.accent.withValues(alpha: isDark ? 0.22 : 0.12),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: s.accent.withValues(alpha: 0.35)),
                                ),
                                child: Text(
                                  isAr ? s.badgeAr : s.badgeEn,
                                  style: TextStyle(
                                    color: isDark
                                        ? Color.lerp(s.accent, Colors.white, 0.35)
                                        : s.accent,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),

                              // Title
                              Text(
                                isAr ? s.titleAr : s.titleEn,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  height: 1.25,
                                ),
                              ),
                              const SizedBox(height: 10),

                              // Subtitle
                              Text(
                                isAr ? s.subtitleAr : s.subtitleEn,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  height: 1.5,
                                ),
                              ),
                              const SizedBox(height: 20),

                              // Structured Feature Highlights Card
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.045)
                                      : Colors.white.withValues(alpha: 0.92),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: s.accent.withValues(alpha: isDark ? 0.28 : 0.20),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (int b = 0; b < bullets.length; b++) ...[
                                      if (b > 0) const SizedBox(height: 12),
                                      Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            margin: const EdgeInsets.only(top: 2),
                                            padding: const EdgeInsets.all(3),
                                            decoration: BoxDecoration(
                                              color: s.accent.withValues(alpha: 0.16),
                                              shape: BoxShape.circle,
                                            ),
                                            child: Icon(
                                              Icons.check_rounded,
                                              size: 14,
                                              color: s.accent,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              bullets[b],
                                              style: theme.textTheme.bodyMedium?.copyWith(
                                                fontWeight: FontWeight.w600,
                                                height: 1.4,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),

                  // Bottom Navigation: Dots + Back / Next / Get Started
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(_kSlides.length, (i) {
                            final active = i == _index;
                            return GestureDetector(
                              onTap: () => _pageCtrl.animateToPage(
                                i,
                                duration: const Duration(milliseconds: 280),
                                curve: Curves.easeOutCubic,
                              ),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                margin: const EdgeInsets.symmetric(horizontal: 4),
                                width: active ? 26 : 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: active
                                      ? slide.accent
                                      : theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                            );
                          }),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            if (_index > 0) ...[
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(88, 50),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                                onPressed: _previous,
                                child: Text(isAr ? 'السابق' : 'Back'),
                              ),
                              const SizedBox(width: 10),
                            ],
                            Expanded(
                              child: SizedBox(
                                height: 50,
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: slide.accent,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                  ),
                                  onPressed: _next,
                                  icon: Icon(
                                    isLast
                                        ? Icons.rocket_launch_rounded
                                        : Icons.arrow_forward_rounded,
                                    size: 20,
                                  ),
                                  label: Text(
                                    isLast
                                        ? (isAr ? 'ابدأ استخدام ميزان' : 'Start Using Mizan')
                                        : (isAr ? 'التالي' : 'Next'),
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
