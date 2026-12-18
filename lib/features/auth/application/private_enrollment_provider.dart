import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:evolua_frontend/core/config/app_config.dart';
import 'package:evolua_frontend/core/private_core/private_account_verifier.dart';
import 'auth_controller.dart';
import 'private_identity_provider.dart';

/// Explicit enrollment action; no credential retained in provider state.
final privateEnrollmentProvider = Provider<Future<void> Function(String)>((ref) {
  if (!privateIdentityEnabled) {
    throw UnsupportedError('Private enrollment unavailable');
  }
  final access = ref.watch(privateOfflineAccessProvider);
  final dio = Dio(BaseOptions(baseUrl: AppConfig.authBaseUrl,
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 8),
      sendTimeout: const Duration(seconds: 8)));
  ref.onDispose(() => dio.close(force: true));
  final verifier = PrivateAccountVerifier(dio, authority: AppConfig.authBaseUrl);
  return (String credential) async {
    final state = ref.read(authControllerProvider);
    final session = state.asData?.value;
    if (state.isLoading || state.hasError || session == null ||
        session.isExpired || session.accessToken.isEmpty) {
      throw StateError('Online account verification required');
    }
    try {
      await access.enroll(verifier: verifier, accessToken: session.accessToken,
          expectedSubject: session.userId, credential: credential);
    } on DioException {
      // Never expose request headers or token-bearing Dio exceptions to UI.
      throw StateError('Private account verification failed');
    }
  };
});

final privateUnlockProvider = Provider<Future<void> Function(String)>((ref) {
  if (!privateIdentityEnabled) {
    throw UnsupportedError('Private unlock unavailable');
  }
  return ref.watch(privateOfflineAccessProvider).unlock;
});
