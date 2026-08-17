import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jwtracking/data/local/database.dart';
import 'package:jwtracking/features/house/house_detail_screen.dart';

void main() {
  testWidgets('loads existing details, saves edits, and adds a member', (
    tester,
  ) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    await database.saveLocalProfile(
      authUserId: 'test-user',
      email: 'test@example.com',
      fullName: 'Test Member',
      groupNumber: '3',
    );

    final statuses = await database.getActiveStatuses();
    final house = await database.addHouse(
      latitude: 14.5995,
      longitude: 120.9842,
      name: 'Test House',
      statusId: statuses.first.id,
      createdByName: 'Test Member',
      createdByGroup: '3',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: HouseDetailScreen(database: database, houseId: house.id),
      ),
    );
    await tester.pumpAndSettle();

    // Existing values are loaded into the form.
    expect(find.text('Test House'), findsOneWidget);
    expect(find.text(statuses.first.name), findsOneWidget);

    // Edit the name and save — this exercises our updateHouse() wiring,
    // not the DropdownButtonFormField popup (its onChanged -> setState
    // wiring is standard Flutter boilerplate, not our logic to test, and
    // driving its overlay/route in a widget test is flaky under timing).
    await tester.enterText(find.byType(TextField).first, 'Renamed House');
    await tester.tap(find.byIcon(Icons.check));
    await tester.pumpAndSettle();

    expect(find.text('Saved'), findsOneWidget);

    final updated = await database.getHouse(house.id);
    expect(updated!.house.name, 'Renamed House');
    expect(updated.house.dirty, isTrue);

    // Add a household member. Not pumpAndSettle from here on: the dialog's
    // autofocused TextField starts a periodic cursor-blink timer that
    // pumpAndSettle never sees the end of (same class of issue as
    // flutter_map's tile retries in widget_test.dart).
    await tester.tap(find.byIcon(Icons.person_add_alt));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.enterText(find.byType(TextField).last, 'Jane Doe');
    await tester.tap(find.text('Add'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(find.text('Jane Doe'), findsOneWidget);

    final members = await database.watchHouseholdMembers(house.id).first;
    expect(members.map((m) => m.fullName), contains('Jane Doe'));

    // Drift's watch streams schedule a zero-duration timer when their
    // subscription is cancelled (see widget_test.dart) — flush it inside
    // the test's zone instead of leaking past teardown.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
