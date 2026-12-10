import { useState } from 'react';
import { ActivityIndicator, StyleSheet, Text, View } from 'react-native';
import { useRouter } from 'expo-router';

import { AuthShell } from '../src/components/AuthShell';
import { Button, Notice, PasswordField } from '../src/components/ui';
import { useAuth } from '../src/auth/AuthProvider';
import { passwordProblem } from '../src/domain/password';
import { useAuthLinkState } from '../src/features/auth/authLinkStore';
import { friendlyError } from '../src/lib/errors';
import { supabase } from '../src/lib/supabase';
import { colors } from '../src/theme';

// Opened from the link in the "reset your password" email. The link has already signed the person in (see useAuthLinks).
export default function ResetPassword() {
  const router = useRouter();
  const { session, loading } = useAuth();
  const link = useAuthLinkState();
  const [password, setPassword] = useState('');
  const [again, setAgain] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const [done, setDone] = useState(false);

  async function save() {
    setError('');
    const weak = passwordProblem(password, session?.user.email ?? '');
    if (weak) return setError(weak);
    if (password !== again) return setError('The two passwords are not the same.');
    setBusy(true);
    const { error: failure } = await supabase.auth.updateUser({ password });
    setBusy(false);
    if (failure) {
      if (/aal2/i.test(failure.message)) {
        return setError('Staff accounts must finish the two-step check first. Sign in normally, then change the password under Account, Security.');
      }
      return setError(friendlyError(failure));
    }
    // A new password should end every other sign-in that used the old one.
    await supabase.auth.signOut({ scope: 'others' }).catch(() => undefined);
    setDone(true);
  }

  if (loading || link.pending) {
    return (
      <View style={styles.center}>
        <ActivityIndicator color={colors.primary} />
        <Text style={styles.wait}>Checking your link…</Text>
      </View>
    );
  }

  if (!session || link.problem) {
    return (
      <AuthShell method="email" mode="in" title="This link did not work">
        <Notice tone="error">{link.problem ?? 'This link has expired or was already used. Ask for a new one.'}</Notice>
        <Text style={styles.text}>On the sign-in screen, enter your email and press "Forgot your password?" to get a new link.</Text>
        <Button title="Back to sign in" onPress={() => router.replace('/sign-in')} />
      </AuthShell>
    );
  }

  if (done) {
    return (
      <AuthShell method="email" mode="in" title="Password changed">
        <Notice>Your new password is saved. Other phones and browsers were signed out.</Notice>
        <Button title="Continue to YOUcart" onPress={() => router.replace('/')} />
      </AuthShell>
    );
  }

  return (
    <AuthShell method="email" mode="in" title="Choose a new password" subtitle={session.user.email ? `For ${session.user.email}` : undefined}>
      {error ? <Notice tone="error">{error}</Notice> : null}
      <PasswordField label="New password" value={password} onChangeText={setPassword} autoComplete="new-password" />
      <PasswordField label="New password again" value={again} onChangeText={setAgain} autoComplete="new-password" />
      <Button title="Save new password" onPress={save} loading={busy} />
    </AuthShell>
  );
}

const styles = StyleSheet.create({
  center: { flex: 1, alignItems: 'center', justifyContent: 'center', gap: 12, backgroundColor: colors.background },
  wait: { color: colors.muted },
  text: { color: colors.text, lineHeight: 22 },
});
