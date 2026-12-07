import { useFocusEffect } from 'expo-router';
import { useCallback, useState } from 'react';
import { ActivityIndicator, ScrollView, StyleSheet, Text, View } from 'react-native';

import { Button, ButtonRow, Field, Notice, SectionTitle } from '../../src/components/ui';
import { FEE_KIND_LABELS, CAMPAIGN_STATUS, type Campaign } from '../../src/domain/switches';
import { formatKwacha, parsePrice } from '../../src/domain/money';
import {
  campaignStep, chargeSeller, decidePlan, fetchCampaignQueue, fetchLedgerOpen, fetchLedgerSummary, fetchPlanQueue, settleLedger, type LedgerRow,
} from '../../src/features/switches/api';
import { friendlyError } from '../../src/lib/errors';
import { colors, radius, spacing } from '../../src/theme';

type Queue = {
  campaigns: (Campaign & { name: string })[];
  plans: { id: string; name: string; plan: string; months: number; price: number }[];
  ledger: LedgerRow[];
  summary: { kind: string; status: string; count: number; total: number }[];
};

// Staff: advertising campaigns, seller plans and what is owed to YOUcart. Money is never moved here, only recorded.
export default function Money() {
  const [q, setQ] = useState<Queue>({ campaigns: [], plans: [], ledger: [], summary: [] });
  const [text, setText] = useState<Record<string, string>>({});
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState('');
  const [chargeCode, setChargeCode] = useState('');
  const [chargeKind, setChargeKind] = useState<'verification' | 'storefront'>('verification');
  const [chargeAmount, setChargeAmount] = useState('');
  const [chargeNote, setChargeNote] = useState('');
  const [chargeDone, setChargeDone] = useState('');

  const load = useCallback(async () => {
    // Each part may be refused for a role that does not have it; show what this person is allowed to see.
    const safe = async <T,>(work: Promise<T>, fallback: T): Promise<T> => { try { return await work; } catch { return fallback; } };
    const [campaigns, plans, ledger, summary] = await Promise.all([
      safe(fetchCampaignQueue(), []), safe(fetchPlanQueue(), []), safe(fetchLedgerOpen(), []), safe(fetchLedgerSummary(), []),
    ]);
    setQ({ campaigns, plans, ledger, summary });
    setLoading(false);
  }, []);
  useFocusEffect(useCallback(() => { void load(); }, [load]));

  async function run(id: string, work: () => Promise<void>) {
    setBusy(id);
    setError('');
    try { await work(); await load(); } catch (e) { setError(friendlyError(e)); } finally { setBusy(null); }
  }
  const t = (id: string) => text[id] ?? '';
  const field = (id: string, label: string) => <Field label={label} value={t(id)} onChangeText={(v) => setText((s) => ({ ...s, [id]: v }))} maxLength={300} />;

  if (loading) return <ActivityIndicator style={{ marginTop: spacing.xl }} color={colors.primary} />;

  return (
    <ScrollView style={{ backgroundColor: colors.background }} contentContainerStyle={styles.content}>
      {error ? <Notice tone="error">{error}</Notice> : <Notice>This records what is owed and paid. It does not move money. Type the mobile money reference when something is paid.</Notice>}

      <SectionTitle>Last 30 days</SectionTitle>
      {q.summary.length === 0 ? <Text style={styles.meta}>Nothing recorded yet.</Text> : q.summary.map((s) => (
        <Text key={`${s.kind}-${s.status}`} style={styles.meta}>{FEE_KIND_LABELS[s.kind] ?? s.kind} · {s.status}: {s.count} · {formatKwacha(s.total)}</Text>
      ))}

      <SectionTitle>Advertising campaigns</SectionTitle>
      {q.campaigns.length === 0 ? <Text style={styles.meta}>No campaigns waiting.</Text> : null}
      {q.campaigns.map((c) => (
        <View key={c.id} style={styles.card}>
          <Text style={styles.title}>{c.title}</Text>
          <Text style={styles.meta}>{c.name} · {c.days} days · {CAMPAIGN_STATUS[c.status] ?? c.status}{c.quote !== null ? ` · ${formatKwacha(c.quote)}` : ''}</Text>
          <Text style={styles.body}>{c.brief}</Text>
          {c.status === 'requested' ? (
            <>
              {field(`${c.id}:price`, 'Price in kwacha')}
              {field(c.id, 'Note to the seller (or reason to reject)')}
              <ButtonRow weights={[2, 1]}>
              <Button title="Send price" disabled={busy !== null} loading={busy === c.id} onPress={() => {
                const p = parsePrice(t(`${c.id}:price`));
                if (p === null) { setError('Type the price as a number.'); return; }
                void run(c.id, () => campaignStep(c.id, 'quote', p, t(c.id)));
              }} />
              <Button title="Reject" variant="secondary" disabled={busy !== null} onPress={() => run(c.id, () => campaignStep(c.id, 'reject', null, t(c.id)))} />
              </ButtonRow>
            </>
          ) : null}
          {c.status === 'accepted' ? (
            <>
              {field(c.id, 'Payment reference (after they have paid)')}
              <Button title="Paid: start campaign" disabled={busy !== null} loading={busy === c.id} onPress={() => run(c.id, () => campaignStep(c.id, 'activate', null, t(c.id)))} />
            </>
          ) : null}
          {c.status === 'active' ? <Button title="Mark finished" variant="secondary" disabled={busy !== null} onPress={() => run(c.id, () => campaignStep(c.id, 'finish', null, ''))} /> : null}
        </View>
      ))}

      <SectionTitle>Seller plan requests</SectionTitle>
      {q.plans.length === 0 ? <Text style={styles.meta}>No plan requests waiting.</Text> : null}
      {q.plans.map((p) => (
        <View key={p.id} style={styles.card}>
          <Text style={styles.title}>{p.plan}: {p.months} month(s)</Text>
          <Text style={styles.meta}>{p.name} · {formatKwacha(p.price)}</Text>
          {field(p.id, 'Payment reference, or reason to reject')}
          <ButtonRow weights={[2, 1]}>
          <Button title="Paid: approve" disabled={busy !== null} loading={busy === p.id} onPress={() => run(p.id, () => decidePlan(p.id, true, t(p.id)))} />
          <Button title="Reject" variant="secondary" disabled={busy !== null} onPress={() => run(p.id, () => decidePlan(p.id, false, t(p.id)))} />
          </ButtonRow>
        </View>
      ))}

      <SectionTitle>Commission and service fees owed</SectionTitle>
      {q.ledger.length === 0 ? <Text style={styles.meta}>Nothing is owed right now.</Text> : null}
      {q.ledger.map((e) => (
        <View key={e.id} style={styles.card}>
          <Text style={styles.title}>{FEE_KIND_LABELS[e.kind] ?? e.kind}: {formatKwacha(e.amount)}</Text>
          <Text style={styles.meta}>{e.name}</Text>
          {field(e.id, 'Payment reference, or reason to waive / void')}
          <ButtonRow>
          <Button title="Collected" disabled={busy !== null} loading={busy === e.id} onPress={() => run(e.id, () => settleLedger(e.id, 'collected', t(e.id), ''))} />
          <Button title="Waive" variant="secondary" disabled={busy !== null} onPress={() => run(e.id, () => settleLedger(e.id, 'waived', '', t(e.id)))} />
          <Button title="Void" variant="secondary" disabled={busy !== null} onPress={() => run(e.id, () => settleLedger(e.id, 'voided', '', t(e.id)))} />
          </ButtonRow>
        </View>
      ))}

      <SectionTitle>Add a one-off charge</SectionTitle>
      <View style={styles.card}>
        <Text style={styles.meta}>For a verification fee or a shop page. It joins the seller's list on My fees. Type the seller's USR or SLR number.</Text>
        {chargeDone ? <Notice>{chargeDone}</Notice> : null}
        <Field label="Seller number" value={chargeCode} onChangeText={setChargeCode} autoCapitalize="characters" placeholder="USR-000123" />
        <ButtonRow>
          <Button title="Verification" variant={chargeKind === 'verification' ? 'primary' : 'secondary'} onPress={() => setChargeKind('verification')} />
          <Button title="Shop page" variant={chargeKind === 'storefront' ? 'primary' : 'secondary'} onPress={() => setChargeKind('storefront')} />
        </ButtonRow>
        <Field label="Amount in kwacha" value={chargeAmount} onChangeText={setChargeAmount} keyboardType="decimal-pad" />
        <Field label="What it is for" value={chargeNote} onChangeText={setChargeNote} maxLength={300} />
        <Button title="Add charge" disabled={busy !== null} loading={busy === 'charge'} onPress={async () => {
          const amount = parsePrice(chargeAmount);
          if (amount === null) { setError('Type the amount, for example 50.'); return; }
          setBusy('charge'); setError(''); setChargeDone('');
          try {
            await chargeSeller(chargeCode, chargeKind, amount, chargeNote);
            setChargeDone(`Charged ${chargeCode.trim().toUpperCase()} ${formatKwacha(amount)}.`);
            setChargeCode(''); setChargeAmount(''); setChargeNote('');
            await load();
          } catch (e) { setError(friendlyError(e)); } finally { setBusy(null); }
        }} />
      </View>
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  content: { padding: spacing.lg, gap: spacing.md, paddingBottom: spacing.xl * 2 },
  card: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.lg, gap: spacing.sm },
  title: { fontSize: 16, fontWeight: '700', color: colors.text },
  meta: { fontSize: 13, color: colors.muted },
  body: { fontSize: 14, color: colors.text },
});
