import { useLocalSearchParams } from 'expo-router';
import { useState } from 'react';
import { ScrollView, StyleSheet, Text } from 'react-native';

import { useAuth } from '../../../src/auth/AuthProvider';
import { Button, Chip, Field, Notice, SectionTitle } from '../../../src/components/ui';
import { cleanCode, codeMessage, codeReady, driverActions, failReasonsFor, jobStatusLabel, num, str } from '../../../src/domain/deliveryDept';
import { formatKwacha } from '../../../src/domain/money';
import { addProof, collectJob, completeJob, driverJobs, failJob, proofList, respondToJob, startTransit } from '../../../src/features/deliverydept/api';
import { Card, Loading, useLoad } from '../../../src/features/deliverydept/ui';
import { showAlert } from '../../../src/lib/dialog';
import { friendlyError } from '../../../src/lib/errors';
import { colors, spacing } from '../../../src/theme';

export default function DriverJob() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const { userId } = useAuth();
  const jobs = useLoad(driverJobs, []);
  const photos = useLoad(() => proofList(id), [id]);
  const [pin, setPin] = useState('');
  const [reason, setReason] = useState('');
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [info, setInfo] = useState('');

  const job = (jobs.data ?? []).find((j) => str(j.id) === id);

  async function run(work: () => Promise<void>) {
    setBusy(true); setError(''); setInfo('');
    try { await work(); await jobs.reload(); await photos.reload(); } catch (e) { setError(friendlyError(e)); } finally { setBusy(false); }
  }
  async function check(step: 'collect' | 'deliver') {
    await run(async () => {
      const r = step === 'collect' ? await collectJob(id, cleanCode(pin)) : await completeJob(id, cleanCode(pin));
      const ok = r.ok === true;
      setPin('');
      setInfo(codeMessage({ ok, reason: str(r.reason), triesLeft: r.tries_left == null ? undefined : num(r.tries_left) }));
      if (!ok) setError('The code was not accepted.');
    });
  }

  if (jobs.loading && !job) return <Loading loading error="" />;
  if (!job) return <ScrollView style={styles.screen} contentContainerStyle={styles.content}><Loading loading={false} error={jobs.error} /><Notice>This job is not on your list any more.</Notice></ScrollView>;
  const status = str(job.status);
  const actions = driverActions(status);
  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.content}>
      <Card title={str(job.item_title)} lines={[jobStatusLabel(status), `Collect from: ${str(job.pickup_town)} ${str(job.pickup_note)}`,
        job.drop_address ? `Deliver to: ${str(job.drop_address)} (${str(job.drop_town)})` : `Deliver to: ${str(job.drop_town)} (street address shows after you accept)`,
        job.buyer_first_name ? `Buyer: ${str(job.buyer_first_name)}` : '', `You earn ${formatKwacha(num(job.allocation_zmw))}`]} />
      {error ? <Notice tone="error">{error}</Notice> : null}
      {info ? <Notice>{info}</Notice> : null}

      {actions.includes('accept') ? (
        <>
          <Button title="Accept this job" onPress={() => run(() => respondToJob(id, true) as Promise<void>)} loading={busy} />
          <Field required label="Why can you not take it?" value={reason} onChangeText={setReason} />
          <Button title="Reject" variant="danger" onPress={() => run(() => respondToJob(id, false, reason) as Promise<void>)} disabled={!reason.trim()} />
        </>
      ) : null}

      {actions.includes('collect') ? (
        <>
          <SectionTitle>Collect from the seller</SectionTitle>
          <Notice>Ask the seller to show you their collection code, then type the 6 digits.</Notice>
          <Field required label="Collection code" value={pin} onChangeText={(v) => setPin(cleanCode(v))} keyboardType="number-pad" maxLength={6} />
          <Button title="Check code and collect" onPress={() => check('collect')} disabled={!codeReady(pin)} loading={busy} />
        </>
      ) : null}

      {actions.includes('start') ? <Button title="I am on my way to the buyer" onPress={() => run(() => startTransit(id) as Promise<void>)} loading={busy} /> : null}

      {actions.includes('deliver') ? (
        <>
          <SectionTitle>Hand over to the buyer</SectionTitle>
          <Notice>First take a photo of the package at the door. Then ask the buyer to show their delivery code.</Notice>
          <Text style={styles.hint}>{(photos.data ?? []).filter((p) => str(p.kind) === 'delivery').length} delivery photo(s) taken</Text>
          <Button title="Take delivery photo" variant="secondary" onPress={() => run(async () => { if (userId) await addProof(userId, id, 'delivery'); })} />
          <Field required label="Delivery code" value={pin} onChangeText={(v) => setPin(cleanCode(v))} keyboardType="number-pad" maxLength={6} />
          <Button title="Check code and finish" onPress={() => check('deliver')} disabled={!codeReady(pin)} loading={busy} />
        </>
      ) : null}

      {actions.includes('fail') ? (
        <>
          <SectionTitle>Cannot complete it?</SectionTitle>
          {failReasonsFor(status).map((r) => <Chip key={r.key} label={r.label} selected={reason === r.key} onPress={() => setReason(r.key)} />)}
          {reason === 'item_damaged' ? <Button title="Take photo of the damage" variant="secondary" onPress={() => run(async () => { if (userId) await addProof(userId, id, 'damage'); })} /> : null}
          <Field label="What happened?" value={note} onChangeText={setNote} />
          <Button title="Report it" variant="danger" disabled={!failReasonsFor(status).some((r) => r.key === reason)}
            onPress={() => run(async () => { const r = await failJob(id, reason, note); showAlert('Reported', r.result === 'will_retry' ? 'The buyer was told. Try again.' : 'Reported to your company.'); })} />
        </>
      ) : null}
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.lg, gap: spacing.md, paddingBottom: spacing.xl * 2 },
  hint: { color: colors.muted },
});
