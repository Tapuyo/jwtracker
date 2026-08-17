// Supabase Auth wiring — reuses the same email/password accounts as the
// Flutter app (auth.users / profiles).
//
// Sign-up is deliberately not exposed here — accounts are created via the
// Flutter app's sign-up screen instead. Note this is a UI-level choice, not
// a security boundary: anyone with the publishable key can still call
// supabase.auth.signUp() directly. Turn off "Allow new users to sign up" in
// Supabase (Authentication -> Sign In / Providers) to actually lock it down.
const Auth = {
  user: null,

  async init() {
    const { data } = await supabaseClient.auth.getSession();
    this.user = data.session?.user ?? null;
    supabaseClient.auth.onAuthStateChange((_event, session) => {
      this.user = session?.user ?? null;
      App.onAuthChange(this.user);
    });
    return this.user;
  },

  async signIn(email, password) {
    const { data, error } = await supabaseClient.auth.signInWithPassword({ email, password });
    if (error) throw error;
    this.user = data.user;
    return data.user;
  },

  async signOut() {
    await supabaseClient.auth.signOut();
    this.user = null;
  },
};

document.getElementById('login-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const email = document.getElementById('login-email').value.trim();
  const password = document.getElementById('login-password').value;
  const errorBox = document.getElementById('login-error');
  const submitBtn = document.getElementById('login-submit');
  errorBox.classList.add('hidden');
  submitBtn.disabled = true;
  submitBtn.textContent = 'Signing in…';
  try {
    await Auth.signIn(email, password);
  } catch (err) {
    errorBox.textContent = err.message || 'Sign in failed.';
    errorBox.classList.remove('hidden');
  } finally {
    submitBtn.disabled = false;
    submitBtn.textContent = 'Sign in';
  }
});

document.getElementById('signout-btn').addEventListener('click', () => Auth.signOut());
