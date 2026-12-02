import { useFocusEffect, useRouter } from 'expo-router';
import { useCallback, useState } from 'react';
import { ActivityIndicator, ScrollView, StyleSheet, Text, View } from 'react-native';

import { useAuth } from '../../src/auth/AuthProvider';
import { MenuGroup, Pills } from '../../src/components/MenuGroup';
import { Button, Notice } from '../../src/components/ui';
import { ROLE_LABELS, canReadTrust, canSeeTrustAudit, type AdminRole } from '../../src/domain/admin';
import { fetchAssurance, fetchMyRoles } from '../../src/features/admin/api';
import { friendlyError } from '../../src/lib/errors';
import { colors, spacing } from '../../src/theme';

// The home of User & Trust Management. It is its own section: the Staff tools page
// stays about the staff team and day-to-day queues.
export default function TrustHome() {
  const router = useRouter();
  const { userId } = useAuth();
  const [roles, setRoles] = useState<AdminRole[] | null>(null);
  const [twoFactor, setTwoFactor] = useState(false);
  const [error, setError] = useState('');

  const load = useCallback(async () => {
    if (!userId) return;
    try {
      const [myRoles, level] = await Promise.all([fetchMyRoles(userId), fetchAssurance()]);
      setRoles(myRoles);
      setTwoFactor(level.currentLevel === 'aal2');
      setError('');
    } catch (e) {
      setError(friendlyError(e));
    }
  }, [userId]);

  useFocusEffect(
    useCallback(() => {
      load();
    }, [load]),
  );

  if (!roles && !error) {
    return (
      <View style={styles.center}>
        <ActivityIndicator color={colors.primary} />
      </View>
    );
  }

  if (!roles || !canSeeTrustAudit(roles)) {
    return (
      <View style={styles.center}>
        {error ? <Notice tone="error">{error}</Notice> : null}
        <Text style={styles.title}>Staff only</Text>
        <Text style={styles.text}>This section is for support and moderation staff.</Text>
      </View>
    );
  }

  if (!twoFactor) {
    return (
      <View style={styles.center}>
        <Text style={styles.title}>Two-factor sign-in needed</Text>
        <Text style={styles.text}>This section holds personal documents, so it stays locked until you have signed in with your authenticator code.</Text>
        <Button title="Go to Staff tools to sign in" onPress={() => router.push('/admin')} />
      </View>
    );
  }

  const reader = canReadTrust(roles);
  const go = (href: string) => () => router.push(href as never);
  const users = (filter: string) => () => router.push({ pathname: '/trust/users', params: { filter } });
  const applications = (status: string) => () => router.push({ pathname: '/trust/applications', params: { status } });

  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.content}>
      {error ? <Notice tone="error">{error}</Notice> : null}
      <View style={styles.header}>
        <Text style={styles.title}>Users and trust</Text>
        <Text style={styles.text}>Checks on sellers, businesses and people. Everything you open is recorded.</Text>
        <Pills labels={roles.map((r) => ROLE_LABELS[r])} />
      </View>

      {reader ? (
        <>
          <MenuGroup
            title="Seller and business verification"
            items={[
              { key: 'sellers', title: 'Seller applications', note: 'People applying to sell, and the review queues', onPress: go('/trust/seller-applications') },
              { key: 'businesses', title: 'Business applications', note: 'Businesses applying to be verified', onPress: go('/trust/business-applications') },
              { key: 'workload', title: 'Workload and deadlines', note: 'Open applications, who holds them, overdue escalations and who opened documents', onPress: go('/trust/workload') },
              { key: 'photos', title: 'Repeated photos', note: 'The same photo file used more than once', onPress: go('/trust/photo-flags') },
            ]}
          />
          <MenuGroup
            title="Earlier identity and business checks"
            items={[
              { key: 'pending', title: 'Pending', note: 'Waiting for a decision', onPress: applications('pending') },
              { key: 'rejected', title: 'Rejected', note: 'Applications that were turned down', onPress: applications('rejected') },
            ]}
          />
          <MenuGroup
            title="People"
            items={[
              { key: 'find', title: 'Find a person', note: 'Search by name or ID number, for example USR-000123', onPress: users('all') },
              { key: 'verified', title: 'Verified users', note: 'People whose identity has been checked', onPress: users('verified') },
              { key: 'restricted', title: 'Restricted accounts', note: 'Accounts with limits on what they can do', onPress: users('restricted') },
              { key: 'suspended', title: 'Suspended accounts', note: 'Accounts that are switched off', onPress: users('suspended') },
            ]}
          />
        </>
      ) : null}

      <MenuGroup
        title="Accountability"
        items={[{ key: 'audit', title: 'Audit trail', note: 'Who opened which document and what staff changed', onPress: go('/trust/audit') }]}
      />
      <Text style={styles.footnote}>
        Opening a document is written to the audit trail with your name. Support and moderators see the entries for this section;
        technical admins see everything.
      </Text>
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.lg, gap: spacing.md },
  center: { flex: 1, padding: spacing.xl, gap: spacing.md, justifyContent: 'center', backgroundColor: colors.background },
  title: { fontSize: 22, fontWeight: '700', color: colors.text },
  text: { fontSize: 15, lineHeight: 22, color: colors.muted },
  header: { gap: spacing.sm },
  footnote: { fontSize: 13, lineHeight: 18, color: colors.muted },
});
