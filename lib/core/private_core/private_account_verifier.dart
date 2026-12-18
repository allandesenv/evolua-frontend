import 'package:dio/dio.dart';

import 'private_profile_id.dart';

/// Enrollment prerequisite, never an offline authentication mechanism.
final class PrivateAccountVerifier {
  const PrivateAccountVerifier(this._dio, {required this.authority});

  final Dio _dio;
  final String authority;

  Future<String> verify({
    required String accessToken,
    required String expectedSubject,
  }) async {
    if (accessToken.isEmpty || expectedSubject.isEmpty) {
      throw StateError('Private account verification required');
    }
    final response = await _dio.get<dynamic>(
      '/v1/auth/me',
      options: Options(
        headers: {'Authorization': 'Bearer $accessToken'},
        followRedirects: false,
        validateStatus: (status) => status == 200,
      ),
    );
    final body = response.data;
    final data = body is Map<String, dynamic> ? body['data'] : null;
    final subject = data is Map<String, dynamic> ? data['userId'] : null;
    if (response.statusCode != 200 ||
        subject is! String ||
        subject != expectedSubject) {
      throw StateError('Private account verification failed');
    }
    return derivePrivateProfileId(authority: authority, subject: subject);
  }
}
