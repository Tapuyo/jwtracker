import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/local/database.dart';
import '../../data/remote/auth_service.dart';
import '../main/main_shell.dart';
import 'sign_in_screen.dart';

/// Top-level router: signed out → [SignInScreen]; signed in → make sure
/// this device has a local copy of the profile, then [MainShell].
///
/// Listens to Supabase's auth state stream rather than polling — a
/// successful sign in/up/out anywhere in the app rebuilds this without
/// each screen needing to know how to navigate away from itself.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.database});

  final AppDatabase database;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final _authService = AuthService();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: _authService.onAuthStateChange,
      builder: (context, snapshot) {
        // The stream replays the current state to new listeners, but on the
        // very first frame (before that arrives) fall back to the session
        // Supabase.initialize() already restored from disk — a local read,
        // so this is offline-safe.
        final session = snapshot.data?.session ?? _authService.currentSession;

        if (session == null) {
          return SignInScreen(
            authService: _authService,
            database: widget.database,
          );
        }

        return _ProfileGate(
          key: ValueKey(session.user.id),
          database: widget.database,
          authService: _authService,
          userId: session.user.id,
          email: session.user.email,
        );
      },
    );
  }
}

/// Makes sure the signed-in account has a local [MemberProfile] row before
/// showing [MainShell] — needed the first time an account signs in on a
/// device that's never seen it before, since the profile itself (name,
/// group, role, avatar) otherwise only exists on the server.
class _ProfileGate extends StatefulWidget {
  const _ProfileGate({
    super.key,
    required this.database,
    required this.authService,
    required this.userId,
    required this.email,
  });

  final AppDatabase database;
  final AuthService authService;
  final String userId;
  final String? email;

  @override
  State<_ProfileGate> createState() => _ProfileGateState();
}

class _ProfileGateState extends State<_ProfileGate> {
  late Future<void> _ready = _ensureLocalProfile();

  Future<void> _ensureLocalProfile() async {
    final local = await widget.database.getMemberProfile();
    if (local != null && local.authUserId == widget.userId) return;

    final remote = await widget.authService.fetchProfile(widget.userId);
    if (remote == null) {
      throw StateError(
        "Couldn't find your profile. Check your connection and try again.",
      );
    }
    await widget.database.upsertProfileFromRemote(
      remote,
      authUserId: widget.userId,
      email: widget.email ?? '',
    );
  }

  void _retry() => setState(() => _ready = _ensureLocalProfile());

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _ready,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_outlined, size: 48),
                    const SizedBox(height: 12),
                    Text('${snapshot.error}', textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _retry,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        return MainShell(database: widget.database);
      },
    );
  }
}
