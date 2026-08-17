/// Fill these in with your Supabase project's values (Project Settings ->
/// API in the Supabase dashboard — labeled "Publishable key", formerly
/// called the "anon key"). It's safe to ship in the app: it's the public
/// client key, and access is controlled by Postgres RLS, not by keeping
/// this secret.
///
/// Run database/supabase_schema.sql in the Supabase SQL editor first, so
/// the tables (and seed data) this app syncs against actually exist.
class SupabaseConfig {
  static const url = 'https://rbtrutnjmbpihzyuaczn.supabase.co';
  static const publishableKey = 'sb_publishable_BSPU_J5WIFDh8Ed5xE46_Q_14UEl6UZ';

  // Checks for the placeholder pattern rather than the exact original
  // placeholder string — comparing against a literal copy of the default
  // broke the moment the default itself got filled in with a real value.
  static bool get isConfigured =>
      url.isNotEmpty &&
      publishableKey.isNotEmpty &&
      !url.contains('YOUR-PROJECT') &&
      !publishableKey.contains('YOUR-PUBLISHABLE-KEY');
}
