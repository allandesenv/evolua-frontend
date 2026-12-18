import 'package:evolua_frontend/core/private_core/private_profile_id.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String id(String authority, String subject) =>
      derivePrivateProfileId(authority: authority, subject: subject);

  test('stable bounded native profile identifier', () {
    final first = id('synthetic-dev', 'account-1');
    expect(first, matches(RegExp(r'^[a-f0-9]{64}$')));
    expect(id('synthetic-dev', 'account-1'), first);
  });

  test('separates accounts and environments', () {
    expect(id('dev', 'a'), isNot(id('dev', 'b')));
    expect(id('dev', 'a'), isNot(id('prod', 'a')));
    expect(id('ab', 'c'), isNot(id('a', 'bc')));
  });

  test('rejects missing or ambiguous identifiers', () {
    expect(() => id('', 'a'), throwsArgumentError);
    expect(() => id('dev', ''), throwsArgumentError);
    expect(() => id('dev', ' a'), throwsArgumentError);
    expect(() => id('dev', List.filled(513, 'a').join()), throwsArgumentError);
  });
}
