import 'dart:async';
import 'dart:convert';

import 'private_identity_provider.dart';

import 'package:dio/dio.dart';
import 'package:evolua_frontend/app/startup/startup_diagnostics.dart';
import 'package:evolua_frontend/core/config/app_config.dart';
import 'package:evolua_frontend/core/network/http_instrumentation.dart';
import 'package:evolua_frontend/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:evolua_frontend/features/auth/domain/entities/auth_session.dart';
import 'package:evolua_frontend/features/auth/domain/repositories/auth_repository.dart';
import 'package:evolua_frontend/features/user/application/profile_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _sessionStorageKey = 'evolua.auth.session';

final sharedPreferencesProvider = FutureProvider<SharedPreferences>((
  ref,
) async {
  return SharedPreferences.getInstance();
});

final authSessionStorageProvider = Provider<AuthSessionStorage>((ref) {
  return DefaultAuthSessionStorage(ref);
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final dio = Dio(
    BaseOptions(
      baseUrl: AppConfig.authBaseUrl,
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 8),
      sendTimeout: const Duration(seconds: 8),
      headers: const {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      extra: const {httpInstrumentationOriginExtraKey: 'auth'},
    ),
  );

  attachHttpInstrumentation(
    dio,
    recorder: ref.read(httpInstrumentationRecorderProvider),
  );

  return AuthRepositoryImpl(dio);
});

final authControllerProvider =
    AsyncNotifierProvider<AuthController, AuthSession?>(AuthController.new);

final authSessionGenerationProvider =
    NotifierProvider<AuthSessionGenerationController, int>(
      AuthSessionGenerationController.new,
    );

class AuthSessionGenerationController extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

class AuthController extends AsyncNotifier<AuthSession?> {
  Future<AuthSession?>? _refreshInFlight;
  int _operation = 0;
  Future<void> _storageTail = Future<void>.value();

  int _beginOperation() {
    _refreshInFlight = null;
    return ++_operation;
  }

  bool _current(int operation) => ref.mounted && operation == _operation;

  Future<void> _mutateStorage(int operation, Future<void> Function() action) {
    final next = _storageTail.then((_) async {
      if (_current(operation)) await action();
    });
    _storageTail = next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }

  @override
  Future<AuthSession?> build() async {
    final operation = _beginOperation();
    final storage = ref.watch(authSessionStorageProvider);
    final session = await StartupDiagnostics.measure(
      'auth local session read',
      () => _readStoredSession(storage),
    );

    if (!_current(operation)) return null;
    if (session == null) {
      StartupDiagnostics.mark('auth local session empty');
      return null;
    }

    if (!session.isExpired) {
      StartupDiagnostics.mark('auth local session valid');
      return session;
    }

    if (session.refreshToken == null || session.refreshToken!.isEmpty) {
      await _clearSession(operation);
      StartupDiagnostics.mark('auth expired session without refresh token');
      return null;
    }

    final future = _refreshStoredSession(session, operation: operation, updateState: true);
    _refreshInFlight = future;
    future.whenComplete(() {
      if (identical(_refreshInFlight, future)) {
        _refreshInFlight = null;
      }
    });
    unawaited(future);
    StartupDiagnostics.mark('auth expired session accepted locally');
    return session;
  }

  Future<void> login({required String email, required String password}) async {
    final operation = _beginOperation();
    await lockPrivateIdentity(ref);
    final repository = ref.read(authRepositoryProvider);

    state = const AsyncLoading();
    final nextState = await AsyncValue.guard(() async {
      final session = await repository.login(email: email, password: password);
      await _saveSession(session, operation);
      return session;
    });
    if (_current(operation)) state = nextState;
  }

  Future<String?> register({
    required String displayName,
    required DateTime birthDate,
    required String gender,
    String? customGender,
    required String email,
    required String password,
  }) async {
    final operation = _beginOperation();
    await lockPrivateIdentity(ref);
    final repository = ref.read(authRepositoryProvider);
    state = const AsyncLoading();

    AuthSession session;
    try {
      if (kDebugMode) {
        debugPrint('Auth register started.');
      }
      await repository.register(
        email: email,
        password: password,
        displayName: displayName,
      );
      if (kDebugMode) {
        debugPrint('Auth register succeeded.');
        debugPrint('Auth post-register login started.');
      }
      session = await repository.login(email: email, password: password);
      await _saveSession(session, operation);
      if (!_current(operation)) return null;
      state = AsyncData(session);
      if (kDebugMode) {
        debugPrint('Auth post-register login succeeded.');
      }
    } catch (error, stackTrace) {
      if (!_current(operation)) return null;
      state = AsyncError(error, stackTrace);
      if (kDebugMode) {
        debugPrint('Auth register failed: ${error.runtimeType}.');
      }
      Error.throwWithStackTrace(error, stackTrace);
    }

    try {
      await ref
          .read(profileRepositoryProvider)
          .upsertMe(
            displayName: displayName,
            birthDate: birthDate,
            gender: gender,
            customGender: customGender,
            bio: '',
            journeyLevel: 1,
          );
      ref.invalidate(profileControllerProvider);
      return null;
    } catch (_) {
      ref.invalidate(profileControllerProvider);
      return 'Sua conta foi criada, mas nao foi possivel concluir o perfil inicial agora. Voce pode completar isso no Perfil.';
    }
  }

  Future<AuthSession?> completeGoogleLogin({required String code}) async {
    final operation = _beginOperation();
    await lockPrivateIdentity(ref);
    final repository = ref.read(authRepositoryProvider);

    state = const AsyncLoading();
    final nextState = await AsyncValue.guard(() async {
      final session = await repository.exchangeGoogleCode(code: code);
      await _saveSession(session, operation);
      return session;
    });

    if (!_current(operation)) return null;
    state = nextState;
    if (nextState.hasValue && nextState.value != null) {
      unawaited(_syncGoogleProfile(nextState.value!));
    }
    return nextState.asData?.value;
  }

  Future<void> forgotPassword({required String email}) {
    return ref.read(authRepositoryProvider).forgotPassword(email: email);
  }

  Future<void> resetPassword({
    required String token,
    required String newPassword,
  }) {
    return ref
        .read(authRepositoryProvider)
        .resetPassword(token: token, newPassword: newPassword);
  }

  Future<void> resendEmailVerification() async {
    final storage = ref.read(authSessionStorageProvider);
    final session = state.asData?.value ?? await _readStoredSession(storage);
    final accessToken = session?.accessToken;
    if (accessToken == null || accessToken.isEmpty) {
      throw StateError('Sessao invalida.');
    }
    await ref
        .read(authRepositoryProvider)
        .resendEmailVerification(accessToken: accessToken);
  }

  Future<void> _syncGoogleProfile(AuthSession session) async {
    try {
      await ref
          .read(profileRepositoryProvider)
          .upsertMe(
            displayName: session.displayName ?? session.email.split('@').first,
            birthDate: DateTime(2000, 1, 1),
            gender: 'CUSTOM',
            customGender: 'Nao informado',
            bio: '',
            journeyLevel: 1,
          );
      ref.invalidate(profileControllerProvider);
    } catch (_) {
      ref.invalidate(profileControllerProvider);
    }
  }

  Future<AuthSession?> refreshSession() {
    final inFlight = _refreshInFlight;
    if (inFlight != null) {
      return inFlight;
    }

    if (state.isLoading) return Future.value(null);
    final future = _refreshCurrentSession(_operation);
    _refreshInFlight = future;
    future.whenComplete(() {
      if (identical(_refreshInFlight, future)) {
        _refreshInFlight = null;
      }
    });
    return future;
  }

  Future<AuthSession?> _refreshCurrentSession(int operation) async {
    final current = state.asData?.value;
    if (current == null || !_current(operation)) return null;
    return _refreshStoredSession(current, operation: operation);
  }

  Future<AuthSession?> _refreshStoredSession(
    AuthSession? session, {
    required int operation,
    bool updateState = true,
  }) async {
    if (!_current(operation)) return null;
    final refreshToken = session?.refreshToken;
    if (refreshToken == null || refreshToken.isEmpty) {
      await _clearSession(operation);
      if (_current(operation) && updateState) {
        state = const AsyncData(null);
      }
      return null;
    }

    try {
      final refreshed = await ref
          .read(authRepositoryProvider)
          .refresh(refreshToken: refreshToken);
      if (!_current(operation)) {
        return null;
      }
      if (refreshed.userId != session?.userId) return null;
      await _saveSession(refreshed, operation);
      if (!_current(operation)) {
        return null;
      }
      if (updateState) {
        state = AsyncData(refreshed);
      }
      return refreshed;
    } catch (error) {
      if (_isInvalidRefreshFailure(error)) {
        if (!_current(operation)) {
          return null;
        }
        await _clearSession(operation);
        if (!_current(operation)) {
          return null;
        }
        if (updateState) {
          state = const AsyncData(null);
        }
        if (kDebugMode) {
          debugPrint('Auth refresh rejected; session cleared.');
        }
        return null;
      }

      if (!_current(operation)) {
        return null;
      }
      if (updateState && session != null) {
        state = AsyncData(session);
      }
      if (kDebugMode) {
        debugPrint(
          'Auth refresh failed transiently; keeping stored session (${error.runtimeType}).',
        );
      }
      return session;
    }
  }

  bool _isInvalidRefreshFailure(Object error) {
    if (error is DioException) {
      final status = error.response?.statusCode;
      return status == 400 || status == 401 || status == 403;
    }
    return false;
  }

  Future<AuthSession?> _readStoredSession(AuthSessionStorage storage) async {
    try {
      final rawSession = await storage.read();
      if (rawSession == null || rawSession.isEmpty) {
        return null;
      }

      final decoded = jsonDecode(rawSession) as Map<String, dynamic>;
      return AuthSession.fromJson(decoded);
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Auth local session ignored (${error.runtimeType}).');
      }
      await _clearStoredSessionBestEffort(storage);
      return null;
    }
  }

  Future<void> _clearStoredSessionBestEffort(AuthSessionStorage storage) async {
    try {
      await storage.clear();
    } catch (error) {
      if (kDebugMode) {
        debugPrint('Auth local session clear ignored (${error.runtimeType}).');
      }
    }
  }

  Future<void> _saveSession(AuthSession session, int operation) {
    return _mutateStorage(operation, () => ref.read(authSessionStorageProvider)
        .write(jsonEncode(session.toJson())));
  }

  Future<void> _clearSession(int operation) async {
    if (!_current(operation)) return;
    await lockPrivateIdentity(ref);
    await _mutateStorage(operation, () => ref.read(authSessionStorageProvider).clear());
  }

  Future<void> logout() async {
    final operation = _beginOperation();
    state = const AsyncData(null);
    await _clearSession(operation);
  }
}

abstract class AuthSessionStorage {
  Future<String?> read();

  Future<void> write(String value);

  Future<void> clear();
}

class DefaultAuthSessionStorage implements AuthSessionStorage {
  DefaultAuthSessionStorage(this._ref, {FlutterSecureStorage? secureStorage})
    : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  final Ref _ref;
  final FlutterSecureStorage _secureStorage;

  bool get _shouldUseSecureStorage {
    if (kIsWeb) {
      return false;
    }

    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  bool get _strictAndroid => !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<String?> read() async {
    if (_strictAndroid) {
      final secureValue = await _secureStorage.read(key: _sessionStorageKey);
      final preferences = await _ref.read(sharedPreferencesProvider.future);
      if (secureValue != null && secureValue.isNotEmpty) {
        if (preferences.containsKey(_sessionStorageKey)) {
          if (!await preferences.remove(_sessionStorageKey)) {
            throw StateError('Session migration incomplete');
          }
        }
        return secureValue;
      }
      final legacy = preferences.getString(_sessionStorageKey);
      if (legacy == null || legacy.isEmpty) return null;
      await write(legacy);
      return legacy;
    }
    if (_shouldUseSecureStorage) {
      final secureValue = await _readSecure();
      if (secureValue != null && secureValue.isNotEmpty) return secureValue;
    }
    final preferences = await _ref.read(sharedPreferencesProvider.future);
    final fallbackValue = preferences.getString(_sessionStorageKey);
    if (_shouldUseSecureStorage &&
        fallbackValue != null && fallbackValue.isNotEmpty) {
      await write(fallbackValue);
    }
    return fallbackValue;
  }

  @override
  Future<void> write(String value) async {
    if (_strictAndroid) {
      await _secureStorage.write(key: _sessionStorageKey, value: value);
      if (await _secureStorage.read(key: _sessionStorageKey) != value) {
        throw StateError('Secure session verification failed');
      }
      final preferences = await _ref.read(sharedPreferencesProvider.future);
      if (preferences.containsKey(_sessionStorageKey) &&
          !await preferences.remove(_sessionStorageKey)) {
        throw StateError('Session migration incomplete');
      }
      return;
    }
    if (_shouldUseSecureStorage && await _writeSecure(value)) {
      final preferences = await _ref.read(sharedPreferencesProvider.future);
      await preferences.remove(_sessionStorageKey);
      return;
    }
    final preferences = await _ref.read(sharedPreferencesProvider.future);
    await preferences.setString(_sessionStorageKey, value);
  }

  @override
  Future<void> clear() async {
    if (_strictAndroid) {
      final preferences = await _ref.read(sharedPreferencesProvider.future);
      if (preferences.containsKey(_sessionStorageKey) &&
          !await preferences.remove(_sessionStorageKey)) {
        throw StateError('Legacy session removal failed');
      }
      await _secureStorage.delete(key: _sessionStorageKey);
      if (await _secureStorage.read(key: _sessionStorageKey) != null) {
        throw StateError('Secure session removal failed');
      }
      return;
    }
    if (_shouldUseSecureStorage) await _deleteSecure();
    final preferences = await _ref.read(sharedPreferencesProvider.future);
    await preferences.remove(_sessionStorageKey);
  }

  Future<String?> _readSecure() async {
    try {
      return await _secureStorage.read(key: _sessionStorageKey);
    } on Object {
      return null;
    }
  }

  Future<bool> _writeSecure(String value) async {
    try {
      await _secureStorage.write(key: _sessionStorageKey, value: value);
      return true;
    } on Object {
      return false;
    }
  }

  Future<void> _deleteSecure() async {
    try {
      await _secureStorage.delete(key: _sessionStorageKey);
    } on Object {
      return;
    }
  }
}
