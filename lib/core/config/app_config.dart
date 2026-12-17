/// Runtime environment configuration supplied via `--dart-define` or `--dart-define-from-file`.
///
/// SECURITY: Never place a Supabase `service_role` key or OAuth client secret here.
/// Only the public Supabase project URL and publishable/anon key (protected by PostgreSQL RLS)
/// are permitted in client builds.
class AppConfig {
  const AppConfig._();

  static const String environment = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'development',
  );

  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://wfnpqxywslryoyxpniwa.supabase.co',
  );

  /// Modern Supabase publishable key (protected by Row Level Security).
  static const String supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_P1ki-Ho0CjaHjuH-KS2u-A_tJ5JiuxO',
  );

  static const String oauthRedirectUrl = String.fromEnvironment(
    'OAUTH_REDIRECT_URL',
    defaultValue: 'com.mizan.app://login-callback',
  );

  /// Public Google OAuth Web Client ID (non-secret; required for native Android/iOS ID token exchange with Supabase).
  static const String googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '669319293277-ml09c42u87ki380jmcofrq0fbl2j7ult.apps.googleusercontent.com',
  );

  /// Google OAuth iOS Client ID (required for native iOS Google Sign-In).
  static const String googleIosClientId = String.fromEnvironment(
    'GOOGLE_IOS_CLIENT_ID',
    defaultValue: '',
  );

  static bool get isProduction => environment == 'production';
  static bool get hasNativeGoogleConfig => googleWebClientId.isNotEmpty;
}
