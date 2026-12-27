import { useState } from 'react';
import { ScrollView, StyleSheet, Text } from 'react-native';

import { Button, Field, Notice, SectionTitle } from '../../src/components/ui';
import { num, str } from '../../src/domain/deliveryDept';
import { formatKwacha } from '../../src/domain/money';
import { addManager, adminCompanies, auditList, createCompany, createSettlement, earnings, incidents, markSettlementPaid, resolveIncident, reviewCompany, settlements } from '../../src/features/deliverydept/api';
import { PersonSearch } from '../../src/features/deliverydept/PersonSearch';
import { StepUpGate } from '../../src/features/deliverydept/StepUpGate';
import { Card, Loading, useLoad } from '../../src/features/deliverydept/ui';
import { friendlyError } from '../../src/lib/errors';
import { colors, spacing } from '../../src/theme';

export default function DeliveryAdminScreen() {
  return <StepUpGate><DeliveryAdmin /></StepUpGate>;
}

function DeliveryAdmin() {
  const [cName, setCName] = useState('');
  const [cPhone, setCPhone] = useState('');
  const [manager, setManager] = useState<{ id: string; name: string } | null>(null);
  const [extra, setExtra] = useState<{ id: string; name: string } | null>(null);
  const companies = useLoad(() => adminCompanies(null), []);
  const problems = useLoad(() => incidents(null, 'open'), []);
  const pay = useLoad(() => settlements(null), []);
  const audit = useLoad(auditList, []);
  const [note, setNote] = useState('');
  const [msg, setMsg] = useState('');
  const [owed, setOwed] = useState<Record<string, string>>({});

  async function act(work: () => Promise<unknown>) {
    setMsg('');
    try { await work(); await Promise.all([companies.reload(), problems.reload(), pay.reload(), audit.reload()]); } catch (e) { setMsg(friendlyError(e)); }
  }
  async function showOwed(id: string) {
    try { const e = await earnings(id); setOwed((o) => ({ ...o, [id]: `Ready ${formatKwacha(num(e.ready_to_settle_zmw))}, still owed ${formatKwacha(num(e.outstanding_zmw))}` })); } catch (e) { setMsg(friendlyError(e)); }
  }

  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.content}>
      <Notice>For YOUcart's delivery administrators. Needs two-step sign-in. Every decision here is recorded.</Notice>
      {msg ? <Notice tone="error">{msg}</Notice> : null}
      <Field required label="Reason or payment reference for the next action" value={note} onChangeText={setNote} />
      <SectionTitle>Create a delivery company</SectionTitle>
      <Text style={styles.hint}>Companies are created here, never by applying. The manager you choose can then invite drivers. Write the reason above first.</Text>
      <Field required label="Company name" value={cName} onChangeText={setCName} />
      <Field required label="Company phone" value={cPhone} onChangeText={setCPhone} keyboardType="phone-pad" />
      <PersonSearch chosen={manager} onChoose={setManager} label="Manager" />
      <Button title="Create company" disabled={!cName.trim() || !cPhone.trim() || !manager || !note.trim()}
        onPress={() => act(async () => { await createCompany(cName, cPhone, '', manager!.id, note); setCName(''); setCPhone(''); setManager(null); })} />
      <SectionTitle>Companies</SectionTitle>
      <Loading loading={companies.loading} error={companies.error} />
      {(companies.data ?? []).map((c) => (
        <Card key={str(c.id)} title={str(c.name)} lines={[`${str(c.status)} · ${str(c.phone)}`, owed[str(c.id)] ?? '']}>
          {str(c.status) === 'pending' ? (
            <>
              <Button title="Approve" onPress={() => act(() => reviewCompany(str(c.id), 'approve', note))} />
              <Button title="Reject" variant="danger" disabled={!note.trim()} onPress={() => act(() => reviewCompany(str(c.id), 'reject', note))} />
            </>
          ) : null}
          {str(c.status) === 'approved' ? <Button title="Suspend" variant="danger" disabled={!note.trim()} onPress={() => act(() => reviewCompany(str(c.id), 'suspend', note))} /> : null}
          {str(c.status) === 'suspended' ? <Button title="Reactivate" onPress={() => act(() => reviewCompany(str(c.id), 'reactivate', note))} /> : null}
          {str(c.status) === 'approved' || str(c.status) === 'suspended' ? (
            <>
              <PersonSearch chosen={extra} onChoose={setExtra} label="Add another manager" />
              {extra ? <Button title={`Add ${extra.name} as manager`} variant="secondary" disabled={!note.trim()} onPress={() => act(async () => { await addManager(str(c.id), extra.id, note); setExtra(null); })} /> : null}
            </>
          ) : null}
          {str(c.status) === 'approved' ? (
            <>
              <Button title="Show what they are owed" variant="secondary" onPress={() => showOwed(str(c.id))} />
              <Button title="Create a settlement" variant="secondary" onPress={() => act(() => createSettlement(str(c.id)))} />
            </>
          ) : null}
        </Card>
      ))}
      <SectionTitle>Open problems and disputes</SectionTitle>
      {(problems.data ?? []).map((i) => (
        <Card key={str(i.id)} title={`${str(i.kind).replace(/_/g, ' ')}${i.is_dispute ? ' (dispute)' : ''}`} lines={[str(i.note), `Reported by the ${str(i.source)}`]}>
          <Button title="Uphold and take company pay back" variant="danger" disabled={!note.trim()} onPress={() => act(() => resolveIncident(str(i.id), 'upheld', 'company', note))} />
          <Button title="Uphold, no money change" variant="secondary" disabled={!note.trim()} onPress={() => act(() => resolveIncident(str(i.id), 'upheld', 'none', note))} />
          <Button title="Reject the report" variant="secondary" disabled={!note.trim()} onPress={() => act(() => resolveIncident(str(i.id), 'rejected', 'none', note))} />
        </Card>
      ))}
      <SectionTitle>Settlements</SectionTitle>
      <Text style={styles.hint}>Marking paid only records that you paid outside the app.</Text>
      {(pay.data ?? []).map((s) => (
        <Card key={str(s.id)} title={formatKwacha(num(s.total_zmw))} lines={[str(s.status), str(s.reference)]}>
          {str(s.status) === 'pending' ? <Button title="Mark as paid" disabled={!note.trim()} onPress={() => act(() => markSettlementPaid(str(s.id), note))} /> : null}
        </Card>
      ))}
      <SectionTitle>Recent activity</SectionTitle>
      {(audit.data ?? []).slice(0, 30).map((a, i) => <Text key={i} style={styles.hint}>{str(a.at)} {str(a.action)}</Text>)}
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.lg, gap: spacing.md, paddingBottom: spacing.xl * 2 },
  hint: { color: colors.muted },
});
