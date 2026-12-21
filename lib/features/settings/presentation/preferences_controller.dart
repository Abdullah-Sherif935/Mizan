import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/config/supabase_client.dart';
import '../../auth/data/auth_repository.dart';

class UserPreferences {
  /// Increment this number on major feature releases to show the updated Welcome Tour
  /// automatically once after app updates (as well as on every first-time install).
  static const int currentOnboardingVersion = 1;

  const UserPreferences({
    this.themeMode = ThemeMode.system,
    this.localeCode = 'en',
    this.defaultCurrency = 'EGP',
    this.hideBalances = false,
    this.biometricLockEnabled = false,
    this.budgetAlertThresholdPct = 80,
    this.logoKey = 'official_mizan',
    this.notificationsEnabled = true,
    this.dailyReminderEnabled = true,
    this.dailyReminderHour = 21,
    this.dailyReminderMinute = 0,
    this.debtRemindersEnabled = true,
    this.recurringRemindersEnabled = true,
    this.budgetAlertsEnabled = true,
    this.seenOnboardingVersion = 0,
    this.isLoaded = false,
  });

  final ThemeMode themeMode;
  final String localeCode;
  final String defaultCurrency;
  final bool hideBalances;
  final bool biometricLockEnabled;
  final int budgetAlertThresholdPct;
  final String logoKey;
  final bool notificationsEnabled;
  final bool dailyReminderEnabled;
  final int dailyReminderHour;
  final int dailyReminderMinute;
  final bool debtRemindersEnabled;
  final bool recurringRemindersEnabled;
  final bool budgetAlertsEnabled;
  final int seenOnboardingVersion;
  final bool isLoaded;

  Locale get locale => Locale(localeCode);
  bool get shouldShowOnboarding =>
      isLoaded && seenOnboardingVersion < currentOnboardingVersion;

  UserPreferences copyWith({
    ThemeMode? themeMode,
    String? localeCode,
    String? defaultCurrency,
    bool? hideBalances,
    bool? biometricLockEnabled,
    int? budgetAlertThresholdPct,
    String? logoKey,
    bool? notificationsEnabled,
    bool? dailyReminderEnabled,
    int? dailyReminderHour,
    int? dailyReminderMinute,
    bool? debtRemindersEnabled,
    bool? recurringRemindersEnabled,
    bool? budgetAlertsEnabled,
    int? seenOnboardingVersion,
    bool? isLoaded,
  }) {
    return UserPreferences(
      themeMode: themeMode ?? this.themeMode,
      localeCode: localeCode ?? this.localeCode,
      defaultCurrency: defaultCurrency ?? this.defaultCurrency,
      hideBalances: hideBalances ?? this.hideBalances,
      biometricLockEnabled: biometricLockEnabled ?? this.biometricLockEnabled,
      budgetAlertThresholdPct: budgetAlertThresholdPct ?? this.budgetAlertThresholdPct,
      logoKey: logoKey ?? this.logoKey,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      dailyReminderEnabled: dailyReminderEnabled ?? this.dailyReminderEnabled,
      dailyReminderHour: dailyReminderHour ?? this.dailyReminderHour,
      dailyReminderMinute: dailyReminderMinute ?? this.dailyReminderMinute,
      debtRemindersEnabled: debtRemindersEnabled ?? this.debtRemindersEnabled,
      recurringRemindersEnabled: recurringRemindersEnabled ?? this.recurringRemindersEnabled,
      budgetAlertsEnabled: budgetAlertsEnabled ?? this.budgetAlertsEnabled,
      seenOnboardingVersion: seenOnboardingVersion ?? this.seenOnboardingVersion,
      isLoaded: isLoaded ?? this.isLoaded,
    );
  }

  static ThemeMode _parseTheme(String? value) {
    switch (value) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  String get themeDbValue {
    switch (themeMode) {
      case ThemeMode.light:
        return 'light';
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.system:
        return 'system';
    }
  }

  factory UserPreferences.fromMap(Map<String, dynamic> map) {
    return UserPreferences(
      themeMode: _parseTheme(map['theme_mode'] as String?),
      localeCode: (map['locale'] as String?) ?? 'en',
      defaultCurrency: (map['default_currency'] as String?) ?? 'EGP',
      hideBalances: (map['hide_balances'] as bool?) ?? false,
      biometricLockEnabled: (map['biometric_lock_enabled'] as bool?) ?? false,
      budgetAlertThresholdPct: (num.tryParse('${map['budget_alert_threshold_pct']}') ?? 80).round(),
      logoKey: (map['logo_key'] as String?) ?? 'official_mizan',
      notificationsEnabled: (map['notifications_enabled'] as bool?) ?? true,
      dailyReminderEnabled: (map['daily_reminder_enabled'] as bool?) ?? true,
      dailyReminderHour: (num.tryParse('${map['daily_reminder_hour']}') ?? 21).round().clamp(0, 23),
      dailyReminderMinute:
          (num.tryParse('${map['daily_reminder_minute']}') ?? 0).round().clamp(0, 59),
      debtRemindersEnabled: (map['debt_reminders_enabled'] as bool?) ?? true,
      recurringRemindersEnabled: (map['recurring_reminders_enabled'] as bool?) ?? true,
      budgetAlertsEnabled: (map['budget_alerts_enabled'] as bool?) ?? true,
      isLoaded: true,
    );
  }
}

class PreferencesNotifier extends Notifier<UserPreferences> {
  static const _kTheme = 'mizan_theme';
  static const _kLocale = 'mizan_locale';
  static const _kCurrency = 'mizan_currency';
  static const _kHide = 'mizan_hide_balances';
  static const _kBio = 'mizan_biometric';
  static const _kLogo = 'mizan_logo_key';
  static const _kNotifEnabled = 'mizan_notif_enabled';
  static const _kDailyEnabled = 'mizan_daily_enabled';
  static const _kDailyHour = 'mizan_daily_hour';
  static const _kDailyMinute = 'mizan_daily_minute';
  static const _kDebtNotif = 'mizan_debt_notif';
  static const _kRecurringNotif = 'mizan_recurring_notif';
  static const _kBudgetNotif = 'mizan_budget_notif';
  static const _kOnboardingVer = 'mizan_seen_onboarding_v';

  @override
  UserPreferences build() {
    Future.microtask(_loadInitial);
    return const UserPreferences();
  }

  SupabaseClient get _client => ref.read(supabaseClientProvider);

  Future<void> _loadInitial() async {
    final prefs = await SharedPreferences.getInstance();
    final systemIsAr =
        WidgetsBinding.instance.platformDispatcher.locale.languageCode.toLowerCase() == 'ar';
    final savedLocale = prefs.getString(_kLocale);
    final seenOnboarding = prefs.getInt(_kOnboardingVer) ?? 0;

    final local = UserPreferences(
      themeMode: UserPreferences._parseTheme(prefs.getString(_kTheme)),
      localeCode: savedLocale ?? (systemIsAr ? 'ar' : 'en'),
      defaultCurrency: prefs.getString(_kCurrency) ?? 'EGP',
      hideBalances: prefs.getBool(_kHide) ?? false,
      biometricLockEnabled: prefs.getBool(_kBio) ?? false,
      logoKey: prefs.getString(_kLogo) ?? 'official_mizan',
      notificationsEnabled: prefs.getBool(_kNotifEnabled) ?? true,
      dailyReminderEnabled: prefs.getBool(_kDailyEnabled) ?? true,
      dailyReminderHour: prefs.getInt(_kDailyHour) ?? 21,
      dailyReminderMinute: prefs.getInt(_kDailyMinute) ?? 0,
      debtRemindersEnabled: prefs.getBool(_kDebtNotif) ?? true,
      recurringRemindersEnabled: prefs.getBool(_kRecurringNotif) ?? true,
      budgetAlertsEnabled: prefs.getBool(_kBudgetNotif) ?? true,
      seenOnboardingVersion: seenOnboarding,
      isLoaded: true,
    );
    state = local;

    final user = ref.read(currentUserProvider);
    if (user != null) {
      try {
        final row = await _client
            .from('user_preferences')
            .select()
            .eq('user_id', user.id)
            .maybeSingle();
        if (row != null) {
          final remote = UserPreferences.fromMap(row).copyWith(
            seenOnboardingVersion: state.seenOnboardingVersion,
          );
          state = remote;
          await _saveLocal(remote);
        }
      } catch (_) {
        // Offline — keep local preferences
      }
    }
  }

  Future<void> markOnboardingSeen() async {
    state = state.copyWith(seenOnboardingVersion: UserPreferences.currentOnboardingVersion);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kOnboardingVer, UserPreferences.currentOnboardingVersion);
  }

  Future<void> _saveLocal(UserPreferences p) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kTheme, p.themeDbValue);
    await prefs.setString(_kLocale, p.localeCode);
    await prefs.setString(_kCurrency, p.defaultCurrency);
    await prefs.setBool(_kHide, p.hideBalances);
    await prefs.setBool(_kBio, p.biometricLockEnabled);
    await prefs.setString(_kLogo, p.logoKey);
    await prefs.setBool(_kNotifEnabled, p.notificationsEnabled);
    await prefs.setBool(_kDailyEnabled, p.dailyReminderEnabled);
    await prefs.setInt(_kDailyHour, p.dailyReminderHour);
    await prefs.setInt(_kDailyMinute, p.dailyReminderMinute);
    await prefs.setBool(_kDebtNotif, p.debtRemindersEnabled);
    await prefs.setBool(_kRecurringNotif, p.recurringRemindersEnabled);
    await prefs.setBool(_kBudgetNotif, p.budgetAlertsEnabled);
  }

  Future<void> _persist(UserPreferences updated) async {
    state = updated;
    await _saveLocal(updated);
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    try {
      await _client.from('user_preferences').upsert({
        'user_id': user.id,
        'theme_mode': updated.themeDbValue,
        'locale': updated.localeCode,
        'default_currency': updated.defaultCurrency,
        'hide_balances': updated.hideBalances,
        'biometric_lock_enabled': updated.biometricLockEnabled,
        'budget_alert_threshold_pct': updated.budgetAlertThresholdPct,
        'logo_key': updated.logoKey,
        'notifications_enabled': updated.notificationsEnabled,
        'daily_reminder_enabled': updated.dailyReminderEnabled,
        'daily_reminder_hour': updated.dailyReminderHour,
        'daily_reminder_minute': updated.dailyReminderMinute,
        'debt_reminders_enabled': updated.debtRemindersEnabled,
        'recurring_reminders_enabled': updated.recurringRemindersEnabled,
        'budget_alerts_enabled': updated.budgetAlertsEnabled,
      });
    } catch (_) {
      // Offline resilient
    }
  }

  Future<void> setThemeMode(ThemeMode mode) => _persist(state.copyWith(themeMode: mode));
  Future<void> setLocale(String code) => _persist(state.copyWith(localeCode: code));
  Future<void> setCurrency(String currency) => _persist(state.copyWith(defaultCurrency: currency));
  Future<void> setHideBalances(bool hide) => _persist(state.copyWith(hideBalances: hide));
  Future<void> setBiometricLock(bool enabled) =>
      _persist(state.copyWith(biometricLockEnabled: enabled));
  Future<void> setLogoKey(String key) => _persist(state.copyWith(logoKey: key));
  Future<void> setNotificationsEnabled(bool enabled) =>
      _persist(state.copyWith(notificationsEnabled: enabled));
  Future<void> setDailyReminder({bool? enabled, int? hour, int? minute}) => _persist(
        state.copyWith(
          dailyReminderEnabled: enabled,
          dailyReminderHour: hour,
          dailyReminderMinute: minute,
        ),
      );
  Future<void> setDebtRemindersEnabled(bool enabled) =>
      _persist(state.copyWith(debtRemindersEnabled: enabled));
  Future<void> setRecurringRemindersEnabled(bool enabled) =>
      _persist(state.copyWith(recurringRemindersEnabled: enabled));
  Future<void> setBudgetAlertsEnabled(bool enabled) =>
      _persist(state.copyWith(budgetAlertsEnabled: enabled));
}

final preferencesProvider = NotifierProvider<PreferencesNotifier, UserPreferences>(
  PreferencesNotifier.new,
);
