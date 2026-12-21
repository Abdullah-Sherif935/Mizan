import 'dart:async';
import 'dart:io' show Platform;
import 'package:decimal/decimal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../domain/financial_engine/money.dart';
import '../../features/auth/data/auth_repository.dart';
import '../../features/dashboard/data/dashboard_repository.dart';
import '../../features/settings/presentation/preferences_controller.dart';

/// Period modes supported by the Android Home Screen Widget (`monthly` / `yearly` / `all`).
enum HomeWidgetPeriod {
  monthly('monthly'),
  yearly('yearly'),
  all('all');

  const HomeWidgetPeriod(this.key);
  final String key;

  static HomeWidgetPeriod fromKey(String? raw) {
    return switch (raw) {
      'yearly' => HomeWidgetPeriod.yearly,
      'all' => HomeWidgetPeriod.all,
      _ => HomeWidgetPeriod.monthly,
    };
  }
}

/// Snapshot pushed to the native Android AppWidget so toggling Monthly / Yearly / All-Time
/// directly on the Home Screen is instantaneous (0ms) and works 100% offline.
class HomeWidgetPayload {
  const HomeWidgetPayload({
    required this.isAr,
    required this.hideBalances,
    required this.totalBalance,
    required this.monthlyLabel,
    required this.monthlyIncome,
    required this.monthlyExpenses,
    required this.yearlyLabel,
    required this.yearlyIncome,
    required this.yearlyExpenses,
    required this.allLabel,
    required this.allIncome,
    required this.allExpenses,
  });

  final bool isAr;
  final bool hideBalances;
  final String totalBalance;
  final String monthlyLabel;
  final String monthlyIncome;
  final String monthlyExpenses;
  final String yearlyLabel;
  final String yearlyIncome;
  final String yearlyExpenses;
  final String allLabel;
  final String allIncome;
  final String allExpenses;

  Map<String, dynamic> toChannelMap() => {
        'isAr': isAr,
        'hideBalances': hideBalances,
        'totalBalance': totalBalance,
        'monthlyLabel': monthlyLabel,
        'monthlyIncome': monthlyIncome,
        'monthlyExpenses': monthlyExpenses,
        'yearlyLabel': yearlyLabel,
        'yearlyIncome': yearlyIncome,
        'yearlyExpenses': yearlyExpenses,
        'allLabel': allLabel,
        'allIncome': allIncome,
        'allExpenses': allExpenses,
      };
}

/// Formats a [Money] amount crisply for a 3-column Home Screen Widget without clipping:
/// whole numbers render cleanly without `.00` (e.g. `12,454`), fractional numbers keep 2 decimals.
String formatWidgetAmount(Money money) {
  final val = money.amount;
  final isNeg = val < Decimal.zero;
  final abs = isNeg ? -val : val;
  final fixed = abs.toStringAsFixed(2);
  final parts = fixed.split('.');
  final intPart = int.tryParse(parts[0]) ?? 0;
  final fracPart = parts.length > 1 ? parts[1] : '00';

  final formattedInt = NumberFormat('#,##0', 'en_US').format(intPart);
  final sign = isNeg ? '-' : '';
  if (fracPart == '00') {
    return '$sign$formattedInt';
  }
  return '$sign$formattedInt.$fracPart';
}

/// Builds localized period labels for all 3 widget filter modes (`monthly`, `yearly`, `all`).
({String monthly, String yearly, String all}) buildWidgetPeriodLabels({
  required DateTime now,
  required bool isAr,
}) {
  const arMonths = [
    'يناير',
    'فبراير',
    'مارس',
    'أبريل',
    'مايو',
    'يونيو',
    'يوليو',
    'أغسطس',
    'سبتمبر',
    'أكتوبر',
    'نوفمبر',
    'ديسمبر',
  ];
  const enMonths = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  final mIdx = (now.month - 1).clamp(0, 11);
  if (isAr) {
    return (
      monthly: '${arMonths[mIdx]} ${now.year} • شهري',
      yearly: '${now.year} • سنوي',
      all: 'كل الأوقات • الكل',
    );
  }
  return (
    monthly: '${enMonths[mIdx]} ${now.year} • Monthly',
    yearly: '${now.year} • Yearly',
    all: 'All Time • All',
  );
}

/// Maps widget quick-action strings to `AddTransactionSheet` tab index (`0` = Expense, `1` = Income).
int? widgetActionToTransactionTab(String? action) {
  return switch (action) {
    'add_expense' => 0,
    'add_income' => 1,
    _ => null,
  };
}

/// Platform channel bridge to Android's native `MizanHomeWidgetProvider`.
class HomeWidgetService {
  HomeWidgetService._();
  static final HomeWidgetService instance = HomeWidgetService._();

  static const MethodChannel _channel = MethodChannel('com.mizan.app/widget');
  bool _handlerRegistered = false;

  bool get isAndroidNative => !kIsWeb && Platform.isAndroid;

  void registerActionListener(void Function(String action) onAction) {
    if (!isAndroidNative || _handlerRegistered) return;
    _handlerRegistered = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onWidgetAction') {
        final action = call.arguments as String?;
        if (action == 'add_expense' || action == 'add_income') {
          onAction(action!);
        }
      }
    });
  }

  Future<String?> consumePendingAction() async {
    if (!isAndroidNative) return null;
    try {
      final action = await _channel.invokeMethod<String>('consumePendingAction');
      if (action == 'add_expense' || action == 'add_income') return action;
    } catch (_) {}
    return null;
  }

  Future<void> pushPayload(HomeWidgetPayload payload) async {
    if (!isAndroidNative) return;
    try {
      await _channel.invokeMethod<bool>('updateWidgetData', payload.toChannelMap());
    } catch (_) {}
  }

  Future<HomeWidgetPeriod> getCurrentPeriod() async {
    if (!isAndroidNative) return HomeWidgetPeriod.monthly;
    try {
      final raw = await _channel.invokeMethod<String>('getWidgetPeriod');
      return HomeWidgetPeriod.fromKey(raw);
    } catch (_) {
      return HomeWidgetPeriod.monthly;
    }
  }

  Future<void> setPeriod(HomeWidgetPeriod period) async {
    if (!isAndroidNative) return;
    try {
      await _channel.invokeMethod<bool>('setWidgetPeriod', {'period': period.key});
    } catch (_) {}
  }

  Future<bool> canPinWidget() async {
    if (!isAndroidNative) return false;
    try {
      return (await _channel.invokeMethod<bool>('canPinWidget')) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestPinWidget() async {
    if (!isAndroidNative) return false;
    try {
      return (await _channel.invokeMethod<bool>('requestPinWidget')) ?? false;
    } catch (_) {
      return false;
    }
  }
}

/// Holds a pending Home Screen Widget action (`add_expense` or `add_income`) until the shell opens it.
class PendingWidgetActionNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void setAction(String? action) {
    if (action == 'add_expense' || action == 'add_income' || action == null) {
      state = action;
    }
  }

  void clear() => state = null;
}

final pendingWidgetActionProvider =
    NotifierProvider<PendingWidgetActionNotifier, String?>(PendingWidgetActionNotifier.new);

/// True while biometric lock, privacy shield, or onboarding is covering the app so widget quick actions wait safely.
class WidgetOverlayLockNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setBlocked(bool blocked) {
    if (state != blocked) state = blocked;
  }
}

final widgetActionBlockedProvider =
    NotifierProvider<WidgetOverlayLockNotifier, bool>(WidgetOverlayLockNotifier.new);

/// Computes all 3 period summaries (`monthly`, `yearly`, `all`) from the double-entry repository
/// (online or offline!) and pushes them to the Android Home Screen Widget immediately.
Future<void> syncHomeWidgetData(WidgetRef ref) async {
  if (!HomeWidgetService.instance.isAndroidNative) return;
  final user = ref.read(currentUserProvider);
  if (user == null) return;

  final prefs = ref.read(preferencesProvider);
  final repo = ref.read(dashboardRepositoryProvider);
  final now = DateTime.now();

  try {
    final results = await Future.wait<DashboardSummary>([
      repo.fetchSummary(
        currencyCode: prefs.defaultCurrency,
        period: DashboardPeriod(
          mode: DashboardPeriodMode.monthly,
          year: now.year,
          month: now.month,
        ),
      ),
      repo.fetchSummary(
        currencyCode: prefs.defaultCurrency,
        period: DashboardPeriod(
          mode: DashboardPeriodMode.yearly,
          year: now.year,
          month: 1,
        ),
      ),
      repo.fetchSummary(
        currencyCode: prefs.defaultCurrency,
        period: DashboardPeriod.allTime,
      ),
    ]);

    final monthly = results[0];
    final yearly = results[1];
    final all = results[2];
    final totalAccounts = all.accountAssets - all.accountLiabilities;
    final isAr = prefs.localeCode == 'ar';
    final labels = buildWidgetPeriodLabels(now: now, isAr: isAr);

    await HomeWidgetService.instance.pushPayload(
      HomeWidgetPayload(
        isAr: isAr,
        hideBalances: prefs.hideBalances,
        totalBalance: formatWidgetAmount(totalAccounts),
        monthlyLabel: labels.monthly,
        monthlyIncome: formatWidgetAmount(monthly.periodIncome),
        monthlyExpenses: formatWidgetAmount(monthly.periodExpenses),
        yearlyLabel: labels.yearly,
        yearlyIncome: formatWidgetAmount(yearly.periodIncome),
        yearlyExpenses: formatWidgetAmount(yearly.periodExpenses),
        allLabel: labels.all,
        allIncome: formatWidgetAmount(all.periodIncome),
        allExpenses: formatWidgetAmount(all.periodExpenses),
      ),
    );
  } catch (_) {
    // Non-fatal: widget retains last valid snapshot
  }
}
