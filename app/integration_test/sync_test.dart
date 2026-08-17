// Real end-to-end check against the live Supabase project — not a widget
// test. This runs on an actual device/emulator so it can make real network
// calls, unlike `flutter test`, which fakes the platform and can't reliably
// exercise a live backend.
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:jwtracking/config/supabase_config.dart';
import 'package:jwtracking/data/local/database.dart';
import 'package:jwtracking/data/remote/sync_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a locally-created house pushes to Supabase on sync', (
    tester,
  ) async {
    expect(
      SupabaseConfig.isConfigured,
      isTrue,
      reason: 'Fill in lib/config/supabase_config.dart first.',
    );
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.publishableKey,
    );

    final db = AppDatabase();
    addTearDown(db.close);

    await db.saveLocalProfile(
      authUserId: 'integration-test-user',
      email: 'integration-test@example.com',
      fullName: 'Integration Test',
      groupNumber: '99',
    );
    final statuses = await db.getActiveStatuses();
    final house = await db.addHouse(
      latitude: 14.5995,
      longitude: 120.9842,
      name: 'Integration Test House',
      statusId: statuses.first.id,
      createdByName: 'Integration Test',
      createdByGroup: '99',
    );

    expect(house.dirty, isTrue, reason: 'sanity check before syncing');

    await SyncService(db).sync();

    final afterSync = await db.getHouse(house.id);
    expect(afterSync, isNotNull);
    expect(afterSync!.house.dirty, isFalse);
    expect(afterSync.house.syncStatus, SyncStatus.synced);

    final remote = await Supabase.instance.client
        .from('houses')
        .select()
        .eq('id', house.id)
        .single();
    expect(remote['name'], 'Integration Test House');
    expect(remote['status_id'], statuses.first.id);
  });
}
