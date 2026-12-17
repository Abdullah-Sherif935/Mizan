import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/config/supabase_client.dart';
import '../../auth/data/auth_repository.dart';

class UserPreferences {
  const UserPreferences({
    this.themeMode = ThemeMode.system,
    this.localeCode = 'en',
    this.defaultCurrency = 'EGP',
    this.hideBalances = false,
    this.biometricLockEnabled = false,
    this.budgetAlertThresholdPct = 80,
    this.logoKey = 'official_mizan',
  });

  final ThemeMode themeMode;
  final String localeCode;
  final String defaultCurrency;
  final bool hideBalances;
  final bool biometricLockEnabled;
  final int budgetAlertThresholdPct;
  final String logoKey;

  Locale get locale => Locale(localeCode);

  UserPreferences copyWith({
    ThemeMode? themeMode,
    String? localeCode,
    String? defaultCurrency,
    bool? hideBalances,
    bool? biometricLockEnabled,
    int? budgetAlertThresholdPct,
    String? logoKey,
  }) {
    return UserPreferences(
      themeMode: themeMode ?? this.themeMode,
      localeCode: localeCode ?? this.localeCode,
      defaultCurrency: defaultCurrency ?? this.defaultCurrency,
      hideBalances: hideBalances ?? this.hideBalances,
      biometricLockEnabled: biometricLockEnabled ?? this.biometricLockEnabled,
      budgetAlertThresholdPct: budgetAlertThresholdPct ?? this.budgetAlertThresholdPct,
      logoKey: logoKey ?? this.logoKey,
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

  @override
  UserPreferences build() {
    Future.microtask(_loadInitial);
    return const UserPreferences();
  }

  SupabaseClient get _client => ref.read(supabaseClientProvider);

  Future<void> _loadInitial() async {
    final prefs = await SharedPreferences.getInstance();
    final local = UserPreferences(
      themeMode: UserPreferences._parseTheme(prefs.getString(_kTheme)),
      localeCode: prefs.getString(_kLocale) ?? 'en',
      defaultCurrency: prefs.getString(_kCurrency) ?? 'EGP',
      hideBalances: prefs.getBool(_kHide) ?? false,
      biometricLockEnabled: prefs.getBool(_kBio) ?? false,
      logoKey: prefs.getString(_kLogo) ?? 'official_mizan',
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
          final remote = UserPreferences.fromMap(row);
          state = remote;
          await _saveLocal(remote);
        }
      } catch (_) {
        // Offline — keep local preferences
      }
    }
  }

  Future<void> _saveLocal(UserPreferences p) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kTheme, p.themeDbValue);
    await prefs.setString(_kLocale, p.localeCode);
    await prefs.setString(_kCurrency, p.defaultCurrency);
    await prefs.setBool(_kHide, p.hideBalances);
    await prefs.setBool(_kBio, p.biometricLockEnabled);
    await prefs.setString(_kLogo, p.logoKey);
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
}

final preferencesProvider = NotifierProvider<PreferencesNotifier, UserPreferences>(
  PreferencesNotifier.new,
);
