import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config/supabase_config.dart';
import 'data/local/database.dart';
import 'features/auth/auth_gate.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Auth requires Supabase, so unlike the rest of sync this isn't optional
  // — but initializing is still just restoring whatever session was cached
  // on-device last time, not a network call, so app startup stays offline
  // -safe once a user has signed in once.
  if (SupabaseConfig.isConfigured) {
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.publishableKey,
    );
  }
  runApp(JwTrackingApp(database: AppDatabase()));
}

class JwTrackingApp extends StatelessWidget {
  const JwTrackingApp({super.key, required this.database});

  final AppDatabase database;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ministry House Mapping',
      theme: AppTheme.light,
      home: SupabaseConfig.isConfigured
          ? AuthGate(database: database)
          : const _SupabaseNotConfiguredScreen(),
    );
  }
}

class _SupabaseNotConfiguredScreen extends StatelessWidget {
  const _SupabaseNotConfiguredScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off_outlined, size: 48),
                const SizedBox(height: 12),
                Text(
                  'Sign-in requires Supabase to be configured — see '
                  'lib/config/supabase_config.dart.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
