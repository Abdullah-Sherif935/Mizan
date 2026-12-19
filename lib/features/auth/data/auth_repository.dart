import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/config/app_config.dart';
import '../../../core/config/supabase_client.dart';
import '../../../core/notifications/notification_service.dart';
import '../../../core/security/security_services.dart';
import '../../sync/data/local_database.dart';
import '../../sync/data/sync_engine.dart';

class AuthRepository {
  AuthRepository(this._client, this._secureStorage, this._localDb);

  final SupabaseClient _client;
  final SecureStorageService _secureStorage;
  final LocalDatabase _localDb;
  bool _googleInitialized = false;

  User? get currentUser => _client.auth.currentUser;
  Session? get currentSession => _client.auth.currentSession;
  Stream<AuthState> get authStateChanges => _client.auth.onAuthStateChange;

  /// Ensures profile, user_preferences, system ledger accounts, and default categories exist.
  Future<void> bootstrapUserProfile({String? fullName}) async {
    final user = _client.auth.currentUser;
    if (user == null) return;

    await _client.rpc('ensure_user_bootstrap');

    final resolvedName = (fullName != null && fullName.trim().isNotEmpty)
        ? fullName.trim()
        : (user.userMetadata?['full_name'] as String? ??
            user.userMetadata?['name'] as String? ??
            '');
    final avatarUrl = user.userMetadata?['avatar_url'] as String? ??
        user.userMetadata?['picture'] as String?;

    await _client.from('profiles').upsert({
      'id': user.id,
      'email': user.email,
      if (resolvedName.isNotEmpty) 'full_name': resolvedName,
      'avatar_url': ?avatarUrl,
    });
  }

  /// Signs in with Google across Web, Android, and iOS.
  ///
  /// - Web: uses Supabase OAuth redirect flow.
  /// - Android/iOS: uses native `google_sign_in` v7 ID Token flow when
  ///   `GOOGLE_WEB_CLIENT_ID` is configured; otherwise falls back to Supabase PKCE OAuth.
  Future<void> signInWithGoogle() async {
    if (kIsWeb) {
      await _client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: Uri.base.origin,
        queryParams: const {
          'access_type': 'offline',
          'prompt': 'select_account',
        },
      );
      return;
    }

    if (AppConfig.hasNativeGoogleConfig && (Platform.isAndroid || Platform.isIOS)) {
      try {
        if (!_googleInitialized) {
          await GoogleSignIn.instance.initialize(
            clientId: Platform.isIOS && AppConfig.googleIosClientId.isNotEmpty
                ? AppConfig.googleIosClientId
                : null,
            serverClientId: AppConfig.googleWebClientId,
          );
          _googleInitialized = true;
        }

        final googleAccount = await GoogleSignIn.instance.authenticate();
        final idToken = googleAccount.authentication.idToken;
        if (idToken == null || idToken.isEmpty) {
          throw const AuthException(
            'Google Sign-In did not return an ID token. Verify GOOGLE_WEB_CLIENT_ID configuration.',
          );
        }

        await _client.auth.signInWithIdToken(
          provider: OAuthProvider.google,
          idToken: idToken,
        );
        await bootstrapUserProfile(fullName: googleAccount.displayName);
        return;
      } on GoogleSignInException catch (e) {
        if (e.code == GoogleSignInExceptionCode.canceled) {
          // User closed the native account chooser — do not show an error banner.
          return;
        }
        // If native Google Play Services / Credential Manager is unavailable on this device,
        // fall back cleanly to an in-app browser tab instead of failing completely.
        if (e.code == GoogleSignInExceptionCode.providerConfigurationError ||
            e.code == GoogleSignInExceptionCode.clientConfigurationError) {
          await _client.auth.signInWithOAuth(
            OAuthProvider.google,
            redirectTo: AppConfig.oauthRedirectUrl,
            authScreenLaunchMode: LaunchMode.inAppBrowserView,
            queryParams: const {'prompt': 'select_account'},
          );
          return;
        }
        rethrow;
      }
    }

    // Fallback: PKCE in-app browser OAuth via Supabase (works on Android/iOS with deep link redirect)
    await _client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: AppConfig.oauthRedirectUrl,
      authScreenLaunchMode: LaunchMode.inAppBrowserView,
      queryParams: const {
        'prompt': 'select_account',
      },
    );
  }

  Future<void> signInWithEmail({
    required String email,
    required String password,
  }) async {
    await _client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
    await bootstrapUserProfile();
  }

  Future<AuthResponse> signUpWithEmail({
    required String email,
    required String password,
    required String fullName,
  }) async {
    final response = await _client.auth.signUp(
      email: email.trim(),
      password: password,
      data: {'full_name': fullName.trim()},
    );
    if (response.session != null) {
      await bootstrapUserProfile(fullName: fullName);
    }
    return response;
  }

  Future<void> sendPasswordReset(String email) async {
    final redirect = kIsWeb ? Uri.base.origin : AppConfig.oauthRedirectUrl;
    await _client.auth.resetPasswordForEmail(
      email.trim(),
      redirectTo: redirect,
    );
  }

  /// Converts raw Supabase/network exceptions into safe user-facing messages
  /// without leaking internal stack traces, tokens, or sensitive credentials.
  static String formatAuthError(Object error) {
    if (error is AuthException) {
      final msg = error.message.toLowerCase();
      if (msg.contains('invalid login credentials')) {
        return 'Incorrect email or password. Please check your credentials and try again.';
      }
      if (msg.contains('email not confirmed')) {
        return 'Please verify your email address using the link sent to your inbox before signing in.';
      }
      if (msg.contains('user already registered')) {
        return 'An account with this email already exists. Please sign in instead.';
      }
      if (msg.contains('rate limit') || msg.contains('too many')) {
        return 'Too many attempts. Please wait a moment and try again.';
      }
      if (msg.contains('provider is not enabled') || msg.contains('unsupported provider')) {
        return 'Google Sign-In is not yet enabled on Supabase Auth. Enable the Google provider in Supabase Dashboard first.';
      }
      return error.message;
    }
    return 'Authentication failed. Please check your internet connection and try again.';
  }

  Future<void> signOut() async {
    if (!kIsWeb && _googleInitialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
    await NotificationService.instance.unregisterOnSignOut(_client);
    await _secureStorage.deleteAll();
    await _localDb.clearCache();
    await _client.auth.signOut();
  }

  /// Invokes the verified `delete-account` Edge Function to remove storage files
  /// and permanently delete the authenticated user and all cascaded financial records.
  Future<void> deleteAccount() async {
    final response = await _client.functions.invoke('delete-account');
    if (response.status >= 400) {
      throw AuthException('Account deletion failed: ${response.data}');
    }
    await signOut();
  }
}

final secureStorageProvider = Provider<SecureStorageService>((ref) => SecureStorageService());
final biometricServiceProvider = Provider<BiometricService>((ref) => BiometricService());

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    ref.watch(supabaseClientProvider),
    ref.watch(secureStorageProvider),
    ref.watch(localDatabaseProvider),
  );
});

final authStateStreamProvider = StreamProvider<AuthState>((ref) {
  return ref.watch(authRepositoryProvider).authStateChanges;
});

final currentUserProvider = Provider<User?>((ref) {
  final authStream = ref.watch(authStateStreamProvider);
  return authStream.asData?.value.session?.user ??
      ref.watch(authRepositoryProvider).currentUser;
});
