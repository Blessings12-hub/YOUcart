import { Fragment } from 'react';
import { StyleSheet, Text } from 'react-native';

import type { LegalSection } from '../domain/legal';
import { colors, spacing } from '../theme';
import { SectionTitle } from './ui';

export function LegalSections({ sections }: { sections: LegalSection[] }) {
  return (
    <>
      {sections.map((s) => (
        <Fragment key={s.title}>
          <SectionTitle>{s.title}</SectionTitle>
          {s.points.map((p) => (
            <Text key={p} style={styles.text}>{'•  '}{p}</Text>
          ))}
        </Fragment>
      ))}
    </>
  );
}

export function formatDay(iso: string): string {
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? '' : d.toLocaleDateString('en-GB', { day: 'numeric', month: 'long', year: 'numeric' });
}

const styles = StyleSheet.create({
  text: { fontSize: 15, color: colors.text, lineHeight: 22, marginBottom: spacing.xs },
});
