import { Stack, useLocalSearchParams, useRouter } from 'expo-router';
import { useEffect, useState } from 'react';
import { ActivityIndicator, Pressable, ScrollView, StyleSheet, Text } from 'react-native';

import { formatDay, LegalSections } from '../../src/components/LegalView';
import { Notice, SectionTitle } from '../../src/components/ui';
import { isLegalType, type LegalDoc } from '../../src/domain/legal';
import { fetchLegalDoc, fetchLegalVersions, type LegalVersion } from '../../src/features/legal/api';
import { friendlyError } from '../../src/lib/errors';
import { colors, spacing } from '../../src/theme';

// One legal document, current or an older version. Open to everyone.
export default function LegalDocument() {
  const router = useRouter();
  const params = useLocalSearchParams<{ type: string; version?: string }>();
  const type = isLegalType(params.type) ? params.type : null;
  const version = params.version ? Number(params.version) : undefined;
  const [doc, setDoc] = useState<LegalDoc | null>(null);
  const [versions, setVersions] = useState<LegalVersion[]>([]);
  const [error, setError] = useState('');
  const [loaded, setLoaded] = useState(false);

  useEffect(() => {
    if (!type) { setLoaded(true); return; }
    let live = true;
    setLoaded(false);
    Promise.all([fetchLegalDoc(type, version), fetchLegalVersions(type)])
      .then(([d, v]) => { if (live) { setDoc(d); setVersions(v); setError(''); } })
      .catch((e) => { if (live) setError(friendlyError(e)); })
      .finally(() => { if (live) setLoaded(true); });
    return () => { live = false; };
  }, [type, version]);

  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.content}>
      <Stack.Screen options={{ title: doc?.title ?? 'Legal' }} />
      {error ? <Notice tone="error">{error}</Notice> : null}
      {!loaded ? <ActivityIndicator color={colors.primary} /> : null}
      {loaded && !doc && !error ? <Notice>This document could not be found.</Notice> : null}
      {doc ? (
        <>
          <Text style={styles.meta}>Version {doc.version} · in force from {formatDay(doc.effectiveFrom)}</Text>
          {!doc.isCurrent ? <Notice tone="warning">This is an older version, shown so you can see what applied before. It is no longer the current one.</Notice> : null}
          {doc.changeNote && doc.version > 1 ? <Notice>What changed: {doc.changeNote}</Notice> : null}
          <LegalSections sections={doc.body} />
          {versions.length > 1 ? (
            <>
              <SectionTitle>Earlier and current versions</SectionTitle>
              {versions.map((v) => (
                <Pressable key={v.version} accessibilityRole="link" onPress={() => router.replace({ pathname: '/legal/[type]', params: { type: doc.docType, version: String(v.version) } })}>
                  <Text style={styles.link}>Version {v.version} · {formatDay(v.effectiveFrom)}{v.isCurrent ? ' (current)' : ''}</Text>
                </Pressable>
              ))}
            </>
          ) : null}
        </>
      ) : null}
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.lg, gap: spacing.md },
  meta: { fontSize: 13, color: colors.muted },
  link: { color: colors.primary, fontWeight: '600', paddingVertical: spacing.xs },
});
