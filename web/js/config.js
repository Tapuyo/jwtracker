// Shared config for the admin dashboard.
// The Supabase key here is the public "publishable"/anon key (same one shipped
// in the Flutter app) — safe to expose client-side, access is controlled by
// Postgres RLS.
window.APP_CONFIG = {
  supabaseUrl: 'https://rbtrutnjmbpihzyuaczn.supabase.co',
  supabaseKey: 'sb_publishable_BSPU_J5WIFDh8Ed5xE46_Q_14UEl6UZ',
  territoryKmlUrl: 'territory/pilar-boh.kml',
};
