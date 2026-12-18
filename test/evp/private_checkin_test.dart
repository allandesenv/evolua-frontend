import 'package:flutter_test/flutter_test.dart';
import 'package:evolua_frontend/core/private_core/private_checkin.dart';
import 'package:evolua_frontend/core/private_core/private_identity.dart';
import 'package:evolua_frontend/core/private_core/private_device_key.dart';
import 'package:evolua_frontend/core/private_core/private_store.dart';

void main() {
  PrivateCheckIn sample() => PrivateCheckIn(id: 'synthetic-1',
      createdAt: 123, mood: 'HAPPY', reflection: 'Synthetic reflection',
      energyLevel: 4);
  test('versioned check-in round trip', () {
    final value = PrivateCheckIn.fromRecord(sample().toRecord());
    expect(value.id, 'synthetic-1');
    expect(value.createdAt, 123);
    expect(value.mood, 'HAPPY');
    expect(value.reflection, 'Synthetic reflection');
    expect(value.energyLevel, 4);
  });
  test('unknown record type rejected', () {
    expect(() => PrivateCheckIn.fromRecord(PrivateRecord(
        id: 'synthetic-1', createdAt: 123, body: '{"v":1,"type":"other"}')),
        throwsFormatException);
  });
  test('locked identity rejects writes and history', () async {
    final repository = PrivateCheckInRepository(PrivateIdentity(
        device: const PrivateDeviceKey(), store: const PrivateStore()));
    await expectLater(repository.save(sample()), throwsStateError);
    await expectLater(repository.history(), throwsStateError);
  });
}
