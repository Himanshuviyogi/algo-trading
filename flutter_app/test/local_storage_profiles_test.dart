import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:algo_trading/services/local_storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<LocalStorageService> fresh(Map<String, Object> values) async {
    SharedPreferences.setMockInitialValues(values);
    return LocalStorageService.create();
  }

  test('saves, merges and orders remembered profiles', () async {
    final storage = await fresh({});
    await storage.saveProfile('uid-a', '+911111111111');
    await storage.saveProfile('uid-b', '+912222222222');
    // Re-saving uid-a moves it to the front and keeps/updates the name.
    await storage.saveProfile('uid-a', '+911111111111', name: 'Alpha');

    final profiles = storage.getSavedProfiles();
    expect(profiles.length, 2);
    expect(profiles.first.uid, 'uid-a');
    expect(profiles.first.name, 'Alpha');
    expect(profiles.first.phone, '+911111111111');
    expect(profiles.last.uid, 'uid-b');
    expect(profiles.last.name, isNull);
  });

  test('removeProfile drops only the targeted profile', () async {
    final storage = await fresh({});
    await storage.saveProfile('uid-a', '+911111111111');
    await storage.saveProfile('uid-b', '+912222222222');
    await storage.removeProfile('uid-a');

    final profiles = storage.getSavedProfiles();
    expect(profiles.map((p) => p.uid), ['uid-b']);
  });

  test('pending switch phone is consumed exactly once', () async {
    final storage = await fresh({});
    expect(storage.consumePendingSwitchPhone(), isNull);

    await storage.setPendingSwitchPhone('+913333333333');
    expect(storage.consumePendingSwitchPhone(), '+913333333333');
    expect(storage.consumePendingSwitchPhone(), isNull);
  });

  test('corrupt registry decodes to an empty list', () async {
    final storage =
        await fresh({'saved_profiles': 'not-json{'});
    expect(storage.getSavedProfiles(), isEmpty);
  });
}
