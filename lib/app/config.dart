/// Build settings, passed with --dart-define-from-file=env.json. All three are safe to publish.
abstract final class Config {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static const vapidPublicKey = String.fromEnvironment('VAPID_PUBLIC_KEY');
  static bool get ready => supabaseUrl != '' && supabaseKey != '';
}
