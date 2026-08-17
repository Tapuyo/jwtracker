import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jwtracking/data/local/database.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() => db.close());

  test('schema creates and a house round-trips through drift', () async {
    final status = await db.into(db.statuses).insertReturning(
          StatusesCompanion.insert(name: 'Not Visited', color: '#9E9E9E'),
        );

    final insertedHouse = await db.into(db.houses).insertReturning(
          HousesCompanion.insert(
            latitude: 14.5995,
            longitude: 120.9842,
            statusId: status.id,
            createdByName: 'Test Member',
            createdByGroup: '1',
            createdAt: DateTime.now(),
            updatedByName: 'Test Member',
            updatedByGroup: '1',
            updatedAt: DateTime.now(),
          ),
        );

    final house = await (db.select(db.houses)
          ..where((h) => h.id.equals(insertedHouse.id)))
        .getSingle();

    expect(house.statusId, status.id);
    expect(house.syncStatus, SyncStatus.pending);
    expect(house.dirty, isTrue);
  });
}
