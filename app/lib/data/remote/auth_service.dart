import 'package:supabase_flutter/supabase_flutter.dart';

/// Thin wrapper around Supabase Auth. The session itself is persisted
/// on-device by supabase_flutter (configured in main.dart) — restoring it
/// at launch is a local read, not a network call, which is what lets
/// "signed in" survive an offline app restart.
class AuthService {
  SupabaseClient get _client => Supabase.instance.client;

  Session? get currentSession => _client.auth.currentSession;

  Stream<AuthState> get onAuthStateChange => _client.auth.onAuthStateChange;

  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String fullName,
    required String groupNumber,
    String? role,
  }) {
    return _client.auth.signUp(
      email: email,
      password: password,
      data: {
        'full_name': fullName,
        'group_number': groupNumber,
        if (role != null) 'role': role,
      },
    );
  }

  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) {
    return _client.auth.signInWithPassword(email: email, password: password);
  }

  /// Local scope so this always succeeds offline — there's no meaningful
  /// server round trip to wait on to forget this device's session.
  Future<void> signOut() {
    return _client.auth.signOut(scope: SignOutScope.local);
  }

  /// The server's copy of a profile — used to populate the local database
  /// on a device that's never seen this account before (see
  /// database/SCHEMA.md "Authentication & profiles").
  Future<Map<String, dynamic>?> fetchProfile(String userId) {
    return _client.from('profiles').select().eq('id', userId).maybeSingle();
  }
}
