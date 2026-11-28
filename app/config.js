// SCOUT company workspaces.
// Leave both values empty to run without company sign-in (cases stay on each device).
// Fill them in from Supabase: Project Settings → API → Project URL and the "anon public" key.
// The anon key is safe to publish: row-level security in the database decides who sees what.
window.SCOUT_CONFIG = {
  supabaseUrl: "",
  supabaseAnonKey: ""
};
