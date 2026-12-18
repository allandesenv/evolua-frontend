import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Deterministic namespace only. Not proof of account ownership or a secret.
/// Callers must establish ownership through a verified online exchange.
String derivePrivateProfileId({
  required String authority,
  required String subject,
}) {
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
  return sha256.convert(encoded).toString();
}
