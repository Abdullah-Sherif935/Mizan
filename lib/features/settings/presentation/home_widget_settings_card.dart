import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widget/home_widget_service.dart';
import '../../../shared/widgets/common_widgets.dart';

/// Settings card allowing Android users to pin the Mizan Home Screen Widget in 1 tap
/// and pick its default period mode (`Monthly / Yearly / All Time`).
class HomeWidgetSettingsCard extends ConsumerStatefulWidget {
  const HomeWidgetSettingsCard({super.key});

  @override
  ConsumerState<HomeWidgetSettingsCard> createState() => _HomeWidgetSettingsCardState();
}

class _HomeWidgetSettingsCardState extends ConsumerState<HomeWidgetSettingsCard> {
  HomeWidgetPeriod _period = HomeWidgetPeriod.monthly;
  bool _pinning = false;

  @override
  void initState() {
    super.initState();
    _loadPeriod();
  }

  Future<void> _loadPeriod() async {
    final p = await HomeWidgetService.instance.getCurrentPeriod();
    if (mounted) setState(() => _period = p);
  }

  Future<void> _changePeriod(HomeWidgetPeriod next) async {
    setState(() => _period = next);
    await HomeWidgetService.instance.setPeriod(next);
    await syncHomeWidgetData(ref);
  }

  Future<void> _pinWidget(bool isAr) async {
    if (_pinning) return;
    setState(() => _pinning = true);
    try {
      await syncHomeWidgetData(ref);
      final ok = await HomeWidgetService.instance.requestPinWidget();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? (isAr
                    ? 'تم إرسال طلب إضافة الويدجت إلى الشاشة الرئيسية.'
                    : 'Widget pin request sent to your home screen.')
                : (isAr
                    ? 'اضغط مطوّلاً على الشاشة الرئيسية للهاتف ← التطبيقات المصغّرة (Widgets) ← اختر «ميزان».'
                    : 'Long-press your Home Screen → Widgets → Select "Mizan Finance Summary".'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _pinning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = AppLocalizations.of(context).isArabic;
    final theme = Theme.of(context);
    final isAndroid = HomeWidgetService.instance.isAndroidNative;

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
                child: const Icon(Icons.widgets_outlined, color: AppColors.primary, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isAr ? 'ويدجت الشاشة الرئيسية' : 'Home Screen Widget',
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      isAr
                          ? 'اعرض رصيدك ودخلك ومصروفاتك وسجّل معاملاتك مباشرة من شاشة الهاتف'
                          : 'Track accounts, income & expenses and log transactions right from your home screen',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Period filter selector synced with the Home Screen Widget
          Text(
            isAr ? 'الفترة المعروضة على الويدجت (قابلة للتبديل مباشرة من الشاشة):' : 'Widget Period Filter (also switchable directly on widget):',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          SegmentedButton<HomeWidgetPeriod>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: HomeWidgetPeriod.monthly,
                label: Text(isAr ? 'شهري' : 'Monthly', maxLines: 1, softWrap: false),
              ),
              ButtonSegment(
                value: HomeWidgetPeriod.yearly,
                label: Text(isAr ? 'سنوي' : 'Yearly', maxLines: 1, softWrap: false),
              ),
              ButtonSegment(
                value: HomeWidgetPeriod.all,
                label: Text(isAr ? 'الكل' : 'All Time', maxLines: 1, softWrap: false),
              ),
            ],
            selected: {_period},
            onSelectionChanged: (s) => _changePeriod(s.first),
          ),
          const SizedBox(height: 12),

          if (isAndroid)
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: _pinning ? null : () => _pinWidget(isAr),
                icon: const Icon(Icons.add_to_home_screen_rounded, size: 18),
                label: Text(
                  isAr ? 'إضافة الويدجت للشاشة الرئيسية' : 'Add Widget to Home Screen',
                ),
              ),
            )
          else
            Text(
              kIsWeb
                  ? (isAr
                      ? 'متاح على تطبيق أندرويد — أضفه من قائمة التطبيقات المصغّرة (Widgets) على هاتفك.'
                      : 'Available on Android app — add it from your phone’s Widgets menu.')
                  : (isAr
                      ? 'أضف الويدجت من قائمة التطبيقات المصغّرة على شاشة هاتفك.'
                      : 'Add the widget from your phone’s Home Screen Widgets picker.'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}
