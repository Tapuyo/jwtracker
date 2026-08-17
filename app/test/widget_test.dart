import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:jwtracking/data/local/database.dart';
import 'package:jwtracking/features/main/main_shell.dart';
import 'package:jwtracking/main.dart';

/// In-memory stand-in for gotrue's PKCE code-verifier storage, so
/// `Supabase.initialize()` doesn't touch the shared_preferences platform
/// channel — there's no real plugin registered in a plain `flutter_test`
/// environment.
class _InMemoryGotrueAsyncStorage extends GotrueAsyncStorage {
  final _store = <String, String>{};

  @override
  Future<String?> getItem({required String key}) async => _store[key];

  @override
  Future<void> removeItem({required String key}) async => _store.remove(key);

  @override
  Future<void> setItem({required String key, required String value}) async {
    _store[key] = value;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // A fake project, deliberately pointed at a closed local port rather
    // than a real (if unreachable) hostname: MapScreen fires a best-effort
    // background sync on init, and a DNS lookup for a nonexistent host can
    // hang for tens of seconds per attempt, whereas a closed local port
    // fails instantly with "connection refused". Nothing in these tests
    // depends on sync actually succeeding (that's what
    // integration_test/sync_test.dart is for) — this just lets
    // AuthGate/AuthService touch Supabase.instance without throwing.
    await Supabase.initialize(
      url: 'http://127.0.0.1:1',
      publishableKey: 'test-anon-key',
      authOptions: FlutterAuthClientOptions(
        localStorage: const EmptyLocalStorage(),
        pkceAsyncStorage: _InMemoryGotrueAsyncStorage(),
      ),
    );
  });

  testWidgets('shows the sign-in screen when signed out', (tester) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);

    await tester.pumpWidget(JwTrackingApp(database: database));
    await tester.pumpAndSettle();

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('shows the houses map once signed in with a local profile', (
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

    // MainShell directly, rather than through JwTrackingApp/AuthGate — a
    // real sign-in requires a live Supabase project to answer the auth
    // request, which is out of scope for a widget test.
    //
    // Not pumpAndSettle: flutter_map's tile layer retries/animates
    // indefinitely in a test environment with no real network, so settling
    // never completes. A couple of fixed pumps is enough for routing +
    // first frame to land.
    await tester.pumpWidget(MaterialApp(home: MainShell(database: database)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // MainShell opens on the Home tab; the Houses tab (and its FlutterMap)
    // is mounted but offstage until selected — finders skip offstage
    // widgets by default, so switch tabs before looking for it.
    expect(find.text('Houses'), findsOneWidget);
    await tester.tap(find.text('Houses'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(FlutterMap), findsOneWidget);

    // The "Add house" button only appears once a point on the map has been
    // tapped and staged. flutter_map delays firing its own onTap by 250ms
    // to disambiguate from a double-tap, so the pump has to wait that out.
    expect(find.text('Add house'), findsNothing);
    await tester.tap(find.byType(FlutterMap));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Add house'), findsOneWidget);

    // Drift's watchHouses() stream schedules a zero-duration timer when its
    // subscription is cancelled. Unmount explicitly (replacing flutter_map
    // with a plain widget makes pumpAndSettle safe again) so that timer
    // fires inside the test's zone, instead of leaking past test teardown.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
