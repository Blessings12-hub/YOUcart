import type { ReactNode } from 'react';
import { KeyboardAvoidingView, Platform, ScrollView, StyleSheet, Text, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';

import type { AuthMethod, AuthMode } from '../domain/authRoute';
import { colors, spacing } from '../theme';
import { AuthPicker } from './AuthPicker';
import { Logo } from './Logo';

// The frame shared by every sign-in and create-account screen: the logo, the two choices (sign in or create account,
// email or phone number), a plain heading, then the form.
export function AuthShell({ method, mode, title, subtitle, children }: { method: AuthMethod; mode: AuthMode; title: string; subtitle?: string; children: ReactNode }) {
  return (
    <SafeAreaView style={styles.screen}>
      <KeyboardAvoidingView behavior={Platform.OS === 'ios' ? 'padding' : undefined} style={{ flex: 1 }}>
        <ScrollView contentContainerStyle={styles.scroll} keyboardShouldPersistTaps="handled">
          <View style={styles.column}>
            <View style={styles.brand}>
              <Logo size={36} />
            </View>
            <AuthPicker method={method} mode={mode} />
            <View style={styles.heading}>
              <Text accessibilityRole="header" style={styles.title}>{title}</Text>
              {subtitle ? <Text style={styles.subtitle}>{subtitle}</Text> : null}
            </View>
            <View style={styles.form}>{children}</View>
          </View>
        </ScrollView>
      </KeyboardAvoidingView>
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  scroll: { flexGrow: 1, alignItems: 'center', paddingHorizontal: spacing.xl, paddingTop: spacing.lg, paddingBottom: 40 },
  column: { width: '100%', maxWidth: 440, gap: spacing.xl },
  brand: { paddingTop: spacing.sm },
  heading: { gap: 6 },
  title: { fontSize: 28, fontWeight: '800', color: colors.text, letterSpacing: -0.5 },
  subtitle: { fontSize: 16, lineHeight: 22, color: colors.muted },
  form: { gap: spacing.lg },
});
