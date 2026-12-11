import { useRouter } from 'expo-router';
import { useCallback, useEffect, useState } from 'react';
import { ActivityIndicator, ScrollView, StyleSheet, Text, View } from 'react-native';

import { Button, Chip, Field, Notice, SectionTitle } from '../src/components/ui';
import { formatKwacha } from '../src/domain/money';
import { CAMPAIGN_DAYS, CAMPAIGN_STATUS, FEE_KIND_LABELS, campaignError, planTotal, type Campaign, type MyFees, type MyPlan, type Plan } from '../src/domain/switches';
import {
  answerQuote, cancelCampaign, cancelPlan, fetchMyCampaigns, fetchMyFees, fetchMyPlans, fetchPlans, requestCampaign, requestPlan,
} from '../src/features/switches/api';
import { useFlags } from '../src/features/switches/useFlags';
import { friendlyError } from '../src/lib/errors';
import { colors, radius, spacing } from '../src/theme';

// "Grow your sales": advertising campaigns, seller plans and what you owe. Each part appears only when its switch is on.
export default function Growth() {
  const router = useRouter();
  const flags = useFlags();
  const [campaigns, setCampaigns] = useState<Campaign[]>([]);
  const [plans, setPlans] = useState<Plan[]>([]);
  const [myPlans, setMyPlans] = useState<MyPlan[]>([]);
  const [fees, setFees] = useState<MyFees | null>(null);
  const [title, setTitle] = useState('');
  const [brief, setBrief] = useState('');
  const [days, setDays] = useState<number>(7);
  const [months, setMonths] = useState(1);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  const load = useCallback(async () => {
    try {
      const [c, p, mp, f] = await Promise.all([fetchMyCampaigns(), fetchPlans(), fetchMyPlans(), fetchMyFees()]);
      setCampaigns(c); setPlans(p); setMyPlans(mp); setFees(f);
    } catch (e) {
      setError(friendlyError(e));
    } finally {
      setLoading(false);
    }
  }, []);
  useEffect(() => { void load(); }, [load]);

  async function run(work: () => Promise<void>) {
    setBusy(true);
    setError('');
    try { await work(); await load(); } catch (e) { setError(friendlyError(e)); } finally { setBusy(false); }
  }

  if (loading) return <ActivityIndicator style={{ marginTop: spacing.xl }} color={colors.primary} />;
  const nothing = !flags['ads.campaigns.enabled'] && !flags['plans.enabled'] && !flags['promotion.enabled'] && (fees?.entries.length ?? 0) === 0;

  return (
    <ScrollView style={{ backgroundColor: colors.background }} contentContainerStyle={styles.content}>
      {error ? <Notice tone="error">{error}</Notice> : null}
      {nothing ? <Notice>Nothing here is available yet. We will tell you when it is.</Notice> : null}

      {fees && fees.entries.length > 0 ? (
        <View style={styles.card}>
          <Text style={styles.title}>What you owe YOUcart</Text>
          <Text style={styles.line}>Owed: {formatKwacha(fees.owed)} · Paid: {formatKwacha(fees.paid)}</Text>
          {fees.entries.slice(0, 10).map((e) => (
            <Text key={e.id} style={styles.small}>{FEE_KIND_LABELS[e.kind] ?? e.kind}: {formatKwacha(e.amount)} ({e.status})</Text>
          ))}
        </View>
      ) : null}

      {flags['promotion.enabled'] ? (
        <>
          <SectionTitle>Promote a listing</SectionTitle>
          <Text style={styles.line}>Open one of your active listings and choose "Promote this listing". It then appears in the Promoted row.</Text>
          <Button title="Go to my listings" variant="secondary" onPress={() => router.push('/selling/listings')} />
        </>
      ) : null}

      {flags['ads.campaigns.enabled'] ? (
        <>
          <SectionTitle>Let YOUcart advertise for you</SectionTitle>
          <Notice>Tell us what you want advertised. We reply with a price. You only pay if you accept it.</Notice>
          <Field label="Campaign title" value={title} onChangeText={setTitle} maxLength={80} />
          <Field label="What should we advertise?" value={brief} onChangeText={setBrief} maxLength={1000} multiline />
          <View style={styles.row}>{CAMPAIGN_DAYS.map((d) => <Chip key={d} label={`${d} days`} selected={days === d} onPress={() => setDays(d)} />)}</View>
          <Button title="Ask for a price" loading={busy} onPress={() => {
            const problem = campaignError(title, brief);
            if (problem) { setError(problem); return; }
            void run(async () => { await requestCampaign(null, title, brief, days); setTitle(''); setBrief(''); });
          }} />
        </>
      ) : null}
      {campaigns.map((c) => (
        <View key={c.id} style={styles.card}>
          <Text style={styles.title}>{c.title}</Text>
          <Text style={styles.small}>{c.days} days · {CAMPAIGN_STATUS[c.status] ?? c.status}{c.quote !== null ? ` · ${formatKwacha(c.quote)}` : ''}</Text>
          {c.staffNote ? <Text style={styles.line}>{c.staffNote}</Text> : null}
          {c.status === 'quoted' ? (
            <View style={{ flexDirection: 'row', gap: 8 }}>
              <View style={{ flex: 2 }}><Button title="Accept the price" disabled={busy} onPress={() => run(() => answerQuote(c.id, true))} /></View>
              <View style={{ flex: 1 }}><Button title="Decline" variant="secondary" disabled={busy} onPress={() => run(() => answerQuote(c.id, false))} /></View>
            </View>
          ) : null}
          {c.status === 'requested' || c.status === 'accepted' ? <Button title="Cancel" variant="secondary" disabled={busy} onPress={() => run(() => cancelCampaign(c.id))} /> : null}
        </View>
      ))}

      {flags['plans.enabled'] ? (
        <>
          <SectionTitle>Seller plans</SectionTitle>
          {plans.length === 0 ? <Text style={styles.small}>No plans are open right now.</Text> : null}
          {plans.map((p) => (
            <View key={p.code} style={styles.card}>
              <Text style={styles.title}>{p.name}: {formatKwacha(p.pricePerMonth)} a month</Text>
              {p.perks.map((perk) => <Text key={perk} style={styles.line}>• {perk}</Text>)}
              <View style={styles.row}>{[1, 3, 6, 12].map((m) => <Chip key={m} label={`${m} mo`} selected={months === m} onPress={() => setMonths(m)} />)}</View>
              <Text style={styles.small}>Total for {months} month(s): {formatKwacha(planTotal(p, months))}. You pay the YOUcart team, who then activate it.</Text>
              <Button title="Ask for this plan" loading={busy} onPress={() => run(() => requestPlan(p.code, months))} />
            </View>
          ))}
        </>
      ) : null}
      {myPlans.map((p) => (
        <View key={p.id} style={styles.card}>
          <Text style={styles.title}>{p.name}</Text>
          <Text style={styles.small}>{p.months} month(s) · {formatKwacha(p.price)} · {p.status}{p.note ? ` · ${p.note}` : ''}</Text>
          {p.status === 'requested' ? <Button title="Cancel" variant="secondary" disabled={busy} onPress={() => run(() => cancelPlan(p.id))} /> : null}
        </View>
      ))}
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  content: { padding: spacing.lg, gap: spacing.md, paddingBottom: spacing.xl * 2 },
  card: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.lg, gap: spacing.sm },
  title: { fontSize: 16, fontWeight: '700', color: colors.text },
  line: { fontSize: 14, color: colors.text },
  small: { fontSize: 13, color: colors.muted },
  row: { flexDirection: 'row', flexWrap: 'wrap', gap: spacing.sm },
});
