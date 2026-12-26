import { useState } from 'react';
import { StyleSheet, Text, View } from 'react-native';

import { Button, Chip, Field, Notice } from '../../components/ui';
import { jobStatusLabel, PROBLEM_KINDS, rows, str } from '../../domain/deliveryDept';
import { friendlyError } from '../../lib/errors';
import { colors, radius, spacing } from '../../theme';
import { issueCode, myIncidents, reportProblem, trackJob } from './api';
import { useLoad } from './ui';

// Buyer and seller view of a delivery done by a delivery company. Shows nothing if the order has no such job.
// The code is shown on screen once, to be read out to the driver. It is never stored on the phone.
export function JobTrackCard({ orderId, role }: { orderId: string; role: 'buyer' | 'seller' }) {
  const track = useLoad(() => trackJob(orderId), [orderId]);
  const [code, setCode] = useState<{ pin: string; until: string } | null>(null);
  const [kind, setKind] = useState('');
  const [note, setNote] = useState('');
  const [msg, setMsg] = useState('');
  const [error, setError] = useState('');
  const t = track.data;
  const jobId = t ? str(t.job_id) : '';
  const mine = useLoad(() => (jobId ? myIncidents(jobId) : Promise.resolve([])), [jobId]);
  if (!t) return null;
  const status = str(t.status);
  const canShow = (role === 'seller' && status === 'accepted') || (role === 'buyer' && status === 'in_transit');
  const canReport = role === 'buyer' || role === 'seller' ? ['collected', 'in_transit', 'delivered', 'failed'].includes(status) : false;

  async function show() {
    setError('');
    try {
      const r = await issueCode(jobId, role === 'seller' ? 'collection' : 'delivery');
      setCode({ pin: str(r.pin), until: new Date(str(r.expires_at)).toLocaleTimeString() });
    } catch (e) { setError(friendlyError(e)); }
  }
  async function report() {
    setError(''); setMsg('');
    try { await reportProblem(jobId, kind, note); setMsg('Sent. The delivery team will look at it.'); setNote(''); setKind(''); await mine.reload(); } catch (e) { setError(friendlyError(e)); }
  }
  const events = rows(t.events);
  return (
    <View style={styles.card}>
      <Text style={styles.title}>Delivery: {jobStatusLabel(status)}</Text>
      {str(t.company_name) ? <Text style={styles.line}>By {str(t.company_name)}{str(t.driver_first_name) ? `, driver ${str(t.driver_first_name)}` : ''}</Text> : null}
      {events.slice(-4).map((e, i) => <Text key={i} style={styles.line}>{new Date(str(e.at)).toLocaleString()}: {str(e.event)}</Text>)}
      {canShow ? (
        <>
          <Notice>{role === 'seller' ? 'When the driver arrives, show this code. Only show it to the driver collecting your package.' : 'When the driver arrives, read out this code. Only give it when you have your package in your hands.'}</Notice>
          {code ? <Text style={styles.pin} accessibilityLabel={`Code ${code.pin.split('').join(' ')}`}>{code.pin}</Text> : null}
          {code ? <Text style={styles.line}>Valid until {code.until}. It works once.</Text> : null}
          <Button title={code ? 'Get a new code' : 'Show my code'} onPress={show} />
        </>
      ) : null}
      {rows(mine.data).map((i) => <Text key={str(i.id)} style={styles.line}>Your report ({str(i.kind).replace(/_/g, ' ')}): {str(i.status)}{i.resolution_note ? `. ${str(i.resolution_note)}` : ''}</Text>)}
      {canReport ? (
        <>
          <Text style={styles.line}>Something wrong?</Text>
          <View style={styles.chips}>{PROBLEM_KINDS.map((k) => <Chip key={k.key} label={k.label} selected={kind === k.key} onPress={() => setKind(k.key)} />)}</View>
          {kind ? <Field label="What happened?" value={note} onChangeText={setNote} multiline /> : null}
          {kind ? <Button title="Send report" variant="secondary" onPress={report} disabled={!note.trim()} /> : null}
        </>
      ) : null}
      {msg ? <Notice>{msg}</Notice> : null}
      {error ? <Notice tone="error">{error}</Notice> : null}
    </View>
  );
}

const styles = StyleSheet.create({
  card: { backgroundColor: colors.surface, borderColor: colors.border, borderWidth: 1, borderRadius: radius.md, padding: spacing.md, gap: spacing.sm },
  title: { color: colors.text, fontWeight: '700', fontSize: 16 },
  line: { color: colors.muted, fontSize: 14 },
  pin: { color: colors.text, fontSize: 40, fontWeight: '800', letterSpacing: 8, textAlign: 'center' },
  chips: { flexDirection: 'row', flexWrap: 'wrap', gap: spacing.sm },
});
