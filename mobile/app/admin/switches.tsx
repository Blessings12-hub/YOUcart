import { useFocusEffect } from 'expo-router';
import { useCallback, useState } from 'react';
import { ActivityIndicator, ScrollView, StyleSheet, Text, View } from 'react-native';

import { Button, Chip, Field, Notice, SectionTitle } from '../../src/components/ui';
import { FEE_SETTING_LIMITS, isRegionKey, parseFeeValue, reasonError, type SwitchRow } from '../../src/domain/switches';
import { fetchCategoryChoices, fetchCategoryRates, setCategoryRate, type CategoryRate, fetchFeeSettings, fetchPayInstructions, fetchSwitchRows, setFeeSetting, setPayInstructions, setSwitch } from '../../src/features/switches/api';
import { friendlyError } from '../../src/lib/errors';
import { colors, radius, spacing } from '../../src/theme';

// Owner / tech admin: the master switches for money and delivery features. Everything starts OFF.
export default function Switches() {
  const [rows, setRows] = useState<SwitchRow[]>([]);
  const [fees, setFees] = useState<Record<string, number>>({});
  const [edit, setEdit] = useState<Record<string, string>>({});
  const [reason, setReason] = useState('');
  const [pay, setPay] = useState('');
  const [rates, setRates] = useState<CategoryRate[]>([]);
  const [cats, setCats] = useState<{ id: number; name: string }[]>([]);
  const [rateCat, setRateCat] = useState<number | null>(null);
  const [rateValue, setRateValue] = useState('');
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [done, setDone] = useState('');

  const load = useCallback(async () => {
    try {
      const [r, f, p] = await Promise.all([fetchSwitchRows(), fetchFeeSettings(), fetchPayInstructions()]);
      // Category rates are a bonus: if they cannot load, the rest of the screen still works.
      fetchCategoryRates().then(setRates).catch(() => setRates([]));
      fetchCategoryChoices().then(setCats).catch(() => undefined);
      setRows(r);
      setFees(f);
      setPay((cur) => cur || p);
      setError('');
    } catch (e) {
      setError(friendlyError(e));
    } finally {
      setLoading(false);
    }
  }, []);
  useFocusEffect(useCallback(() => { void load(); }, [load]));

  async function run(work: () => Promise<void>, message: string) {
    const problem = reasonError(reason);
    if (problem) { setError(problem); return; }
    setBusy(true);
    setError('');
    setDone('');
    try {
      await work();
      setDone(message);
      await load();
    } catch (e) {
      setError(friendlyError(e));
    } finally {
      setBusy(false);
    }
  }

  if (loading) return <ActivityIndicator style={{ marginTop: spacing.xl }} color={colors.primary} />;

  return (
    <ScrollView style={{ backgroundColor: colors.background }} contentContainerStyle={styles.content}>
      <Notice tone="warning">Every switch below starts OFF. Turn one on only after the "Needs first" line is settled. Each change is saved in the audit log with your reason.</Notice>
      {error ? <Notice tone="error">{error}</Notice> : null}
      {done ? <Notice>{done}</Notice> : null}
      <Field label="Reason for your next change (required)" value={reason} onChangeText={setReason} maxLength={300} placeholder="For example: MTN account approved" />

      <SectionTitle>Switches</SectionTitle>
      {rows.filter((r) => !isRegionKey(r.key)).map((r) => (
        <View key={r.key} style={styles.card}>
          <Text style={styles.title}>{r.label}: {r.on ? 'ON' : 'OFF'}</Text>
          <Text style={styles.meta}>Needs first: {r.needs}</Text>
          <Button
            title={r.on ? 'Turn off' : 'Turn on'}
            variant={r.on ? 'secondary' : 'primary'}
            disabled={busy}
            onPress={() => run(() => setSwitch(r.key, !r.on, reason), `${r.label} is now ${r.on ? 'off' : 'on'}.`)}
          />
        </View>
      ))}

      <SectionTitle>Provinces (where YOUcart is open)</SectionTitle>
      <Notice>Turn a province on when you are ready to serve it. Its towns then appear when people choose where they are, and sellers there can post. While it is off, nobody can pick a town in it. Listings already there stay visible if you turn a province off again. At least one province must stay on.</Notice>
      {rows.filter((r) => isRegionKey(r.key)).map((r) => (
        <View key={r.key} style={styles.card}>
          <Text style={styles.title}>{r.label}: {r.on ? 'ON' : 'OFF'}</Text>
          <Text style={styles.meta}>Before you turn it on: {r.needs}</Text>
          <Button
            title={r.on ? 'Turn off' : 'Turn on'}
            variant={r.on ? 'secondary' : 'primary'}
            disabled={busy}
            onPress={() => run(() => setSwitch(r.key, !r.on, reason), `${r.label} is now ${r.on ? 'off' : 'on'}.`)}
          />
        </View>
      ))}

      <SectionTitle>Prices and percentages</SectionTitle>
      <Notice>These are placeholders until you decide. Commission is planned at 3 to 5 percent of the item price.</Notice>
      {Object.entries(FEE_SETTING_LIMITS).map(([key, lim]) => (
        <View key={key} style={styles.card}>
          <Text style={styles.title}>{lim.label}: {fees[key] ?? '?'}{lim.unit === '%' ? '%' : ''}{lim.unit === 'K' ? ' kwacha' : ''}{lim.unit === 'days' ? ' days' : ''}</Text>
          <Field label="New value" value={edit[key] ?? ''} onChangeText={(t) => setEdit((e) => ({ ...e, [key]: t }))} keyboardType="decimal-pad" />
          <Button
            title="Save"
            variant="secondary"
            disabled={busy}
            onPress={() => {
              const parsed = parseFeeValue(key, edit[key] ?? '');
              if ('error' in parsed) { setError(parsed.error); return; }
              void run(() => setFeeSetting(key, parsed.value, reason), `${lim.label} saved.`);
            }}
          />
        </View>
      ))}

      <SectionTitle>Commission by category</SectionTitle>
      <Notice>A category with its own rate pays that percent instead of the flat one above. Categories without one use the flat percent. A change applies to future sales only; an order already quoted keeps its rate.</Notice>
      {rates.length === 0 ? <Text style={styles.meta}>No category has its own rate yet.</Text> : null}
      {rates.map((r) => (
        <View key={r.categoryId} style={styles.card}>
          <Text style={styles.title}>{r.category}: {r.percent}%</Text>
          <Button title="Use the flat percent again" variant="secondary" disabled={busy} onPress={() => void run(() => setCategoryRate(r.categoryId, null, reason), `${r.category} now uses the flat percent.`)} />
        </View>
      ))}
      <View style={styles.card}>
        <Text style={styles.title}>Set a category rate</Text>
        <View style={{ flexDirection: 'row', flexWrap: 'wrap', gap: spacing.sm }}>
          {cats.map((c) => <Chip key={c.id} label={c.name} selected={rateCat === c.id} onPress={() => setRateCat(c.id)} />)}
        </View>
        <Field label="Percent of the item price (0 to 10)" value={rateValue} onChangeText={setRateValue} keyboardType="decimal-pad" />
        <Button
          title="Save category rate"
          variant="secondary"
          disabled={busy || rateCat === null}
          onPress={() => {
            const n = Number(rateValue.replace(',', '.'));
            if (rateCat === null || rateValue.trim() === '' || !Number.isFinite(n) || n < 0 || n > 10) { setError('Choose a category and enter a percent from 0 to 10.'); return; }
            const name = cats.find((c) => c.id === rateCat)?.name ?? 'Category';
            void run(() => setCategoryRate(rateCat, n, reason), `${name} rate saved.`);
          }}
        />
      </View>

      <SectionTitle>How sellers pay you</SectionTitle>
      <Notice>Shown to sellers on their My fees screen. Say which number or account to pay and what to quote, for example their USR number.</Notice>
      <Field label="Payment instructions" value={pay} onChangeText={setPay} maxLength={400} multiline />
      <Button title="Save instructions" variant="secondary" disabled={busy} onPress={() => void run(() => setPayInstructions(pay, reason), 'Payment instructions saved.')} />
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  content: { padding: spacing.lg, gap: spacing.md, paddingBottom: spacing.xl * 2 },
  card: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.lg, gap: spacing.sm },
  title: { fontSize: 16, fontWeight: '700', color: colors.text },
  meta: { fontSize: 13, color: colors.muted },
});
