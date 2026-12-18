import 'package:evolua_frontend/core/private_core/private_profile_id.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<String> id(String authority, String subject) =>
      derivePrivateProfileId(authority: authority, subject: subject);

  test('stable bounded native profile identifier', () async {
    final first = await id('synthetic-dev', 'account-1');
    expect(first, matches(RegExp(r'^[a-f0-9]{64}$')));
    expect(await id('synthetic-dev', 'account-1'), first);
  });

  test('separates accounts and environments', () async {
    expect(await id('dev', 'a'), isNot(await id('dev', 'b')));
    expect(await id('dev', 'a'), isNot(await id('prod', 'a')));
    expect(await id('ab', 'c'), isNot(await id('a', 'bc')));
  });

  test('rejects missing or ambiguous identifiers', () async {
    await expectLater(id('', 'a'), throwsArgumentError);
    await expectLater(id('dev', ''), throwsArgumentError);
    await expectLater(id('dev', ' a'), throwsArgumentError);
    await expectLater(id('dev', List.filled(513, 'a').join()), throwsArgumentError);
  });
}
