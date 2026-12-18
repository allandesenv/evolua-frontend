import 'dart:convert';

import 'package:cryptography/cryptography.dart';

/// Deterministic namespace only. Not proof of account ownership or a secret.
/// Callers must establish ownership through a verified online exchange.
Future<String> derivePrivateProfileId({
  required String authority,
  required String subject,
}) async {
  if (authority.isEmpty ||
      subject.isEmpty ||
      utf8.encode(authority).length > 2048 ||
      utf8.encode(subject).length > 512 ||
      authority.trim() != authority ||
      subject.trim() != subject) {
    throw ArgumentError('Invalid private account namespace');
  }
  final encoded = utf8.encode(jsonEncode([
    'evolua-private-profile-v1',
    authority,
    subject,
  ]));
  final digest = await Sha256().hash(encoded);
  return digest.bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
}
