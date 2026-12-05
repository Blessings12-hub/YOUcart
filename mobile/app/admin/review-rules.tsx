import { useFocusEffect } from 'expo-router';
import { useCallback, useState } from 'react';
import { ScrollView, StyleSheet, Text, View } from 'react-native';

import { Button, Field, Notice } from '../../src/components/ui';
import { fetchReviewRules, setReviewRule, type ReviewRules } from '../../src/features/admin/api';
import { friendlyError } from '../../src/lib/errors';
import { colors, radius, spacing } from '../../src/theme';

type Rule = { key: string; label: string; help: string; get: (r: ReviewRules) => number; unit?: string };

const RULES: Rule[] = [
  { key: 'moderation.review_every_listing', label: 'Review every listing (1 = yes, 0 = no)', help: 'When 1, nothing goes live until a moderator approves it.', get: (r) => (r.reviewEveryListing ? 1 : 0) },
  { key: 'moderation.trusted_skip_review', label: 'Trusted sellers skip review (1 = yes, 0 = no)', help: 'Only turn on once you trust the team to audit. High-value, risky and flagged listings are still checked.', get: (r) => (r.trustedSkipReview ? 1 : 0) },
  { key: 'moderation.trusted_min_sales', label: 'Sales needed to count as trusted', help: 'Between 1 and 100.', get: (r) => r.trustedMinSales },
  { key: 'moderation.risk_threshold', label: 'Problems before a seller is always reviewed', help: 'Confirmed not-as-described, fake or not-delivered reports. Between 1 and 10.', get: (r) => r.riskThreshold },
  { key: 'moderation.proof_days', label: 'Days a seller has to give proof', help: 'Between 1 and 30.', get: (r) => r.proofDays },
  { key: 'promotion.min_sales', label: 'Sales needed before promotion', help: 'New sellers cannot promote until they have this many completed sales. 0 turns the rule off. Between 0 and 50.', get: (r) => r.promotionMinSales },
  { key: 'moderation.high_value_zmw', label: 'High-value price (Kwacha)', help: 'Listings at or above this always get a full check. Between 100 and 1,000,000.', get: (r) => r.highValueZmw },
];

export default function ReviewRulesScreen() {
  const [rules, setRules] = useState<ReviewRules | null>(null);
  const [error, setError] = useState('');

  const load = useCallback(async () => {
    try { setRules(await fetchReviewRules()); setError(''); } catch (e) { setError(friendlyError(e)); }
  }, []);
  useFocusEffect(useCallback(() => { void load(); }, [load]));

  return (
    <ScrollView style={styles.screen} contentContainerStyle={{ padding: spacing.lg, gap: spacing.md }} keyboardShouldPersistTaps="handled">
      <Text style={styles.intro}>These rules decide how much checking a listing gets. Every change needs a reason and is saved in the audit log.</Text>
      {error ? <Notice tone="error">{error}</Notice> : null}
      {rules ? RULES.map((r) => <RuleRow key={r.key} rule={r} current={r.get(rules)} onSaved={load} />) : null}
    </ScrollView>
  );
}

function RuleRow({ rule, current, onSaved }: { rule: Rule; current: number; onSaved: () => Promise<void> }) {
  const [value, setValue] = useState(String(current));
  const [reason, setReason] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [done, setDone] = useState(false);
  const n = Number(value.replace(/,/g, ''));
  const valid = value.trim() !== '' && Number.isFinite(n) && n !== current && reason.trim().length >= 5;

  async function save() {
    setBusy(true); setError(''); setDone(false);
    try { await setReviewRule(rule.key, n, reason); setReason(''); setDone(true); await onSaved(); } catch (e) { setError(friendlyError(e)); } finally { setBusy(false); }
  }

  return (
    <View style={styles.card}>
      <Text style={styles.label}>{rule.label}</Text>
      <Text style={styles.help}>{rule.help}</Text>
      <Text style={styles.help}>Now: {current}</Text>
      <Field label="New value" value={value} onChangeText={setValue} keyboardType="numeric" />
      <Field label="Why? (at least 5 letters)" value={reason} onChangeText={setReason} maxLength={300} />
      {error ? <Notice tone="error">{error}</Notice> : null}
      {done ? <Notice>Saved.</Notice> : null}
      <Button title="Save" onPress={save} loading={busy} disabled={!valid} />
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  intro: { fontSize: 14, color: colors.muted },
  card: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.lg, gap: spacing.sm },
  label: { fontSize: 15, fontWeight: '700', color: colors.text },
  help: { fontSize: 13, color: colors.muted },
});
