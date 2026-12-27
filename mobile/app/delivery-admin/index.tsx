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
    try { await work(); setNote(''); await Promise.all([companies.reload(), problems.reload(), pay.reload(), audit.reload()]); } catch (e) { setMsg(friendlyError(e)); }
  }
  async function showOwed(id: string) {
    try { const e = await earnings(id); setOwed((o) => ({ ...o, [id]: `Ready ${formatKwacha(num(e.ready_to_settle_zmw))}, still owed ${formatKwacha(num(e.outstanding_zmw))}` })); } catch (e) { setMsg(friendlyError(e)); }
  }

  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.content}>
      <Card title="How delivery works" lines={[
        '1. You create a company here and choose its manager.',
        '2. The manager signs in, turns on two-step sign-in, opens Delivery work in the selling menu and invites drivers.',
        '3. Each driver gives their details and documents. The manager approves them.',
        '4. When a customer orders delivery, the manager takes the job and assigns one of their drivers.',
        'You step in for problems, disputes and paying companies.',
      ]} />
      {msg ? <Notice tone="error">{msg}</Notice> : null}
      <Field required label="Reason (write it first, then tap the action)" value={note} onChangeText={setNote} />
      <Text style={styles.hint}>Needed to create a company, add a manager, suspend, settle a problem or mark a payment. It is saved in the activity log and clears after each action.</Text>
      <SectionTitle>Create a delivery company</SectionTitle>
      <Text style={styles.hint}>The manager you choose runs the company and invites its drivers. They must already have a YOUcart account.</Text>
      <Field required label="Company name" value={cName} onChangeText={setCName} />
      <Field required label="Company phone" value={cPhone} onChangeText={setCPhone} keyboardType="phone-pad" />
      <PersonSearch required chosen={manager} onChoose={setManager} label="Manager" />
      <Button title="Create company" disabled={!cName.trim() || !cPhone.trim() || !manager || !note.trim()}
        onPress={() => act(async () => { await createCompany(cName, cPhone, '', manager!.id, note); setCName(''); setCPhone(''); setManager(null); })} />
      <SectionTitle>Companies</SectionTitle>
      <Loading loading={companies.loading} error={companies.error} />
      {(companies.data ?? []).length === 0 && !companies.loading ? <Text style={styles.hint}>No companies yet. Create the first one above.</Text> : null}
      {(companies.data ?? []).map((c) => {
        const managers = Array.isArray(c.managers) ? (c.managers as { name?: unknown }[]).map((m) => str(m.name)).filter(Boolean) : [];
        const st = str(c.status);
        return (
          <Card key={str(c.id)} title={str(c.name)} lines={[
            `${st === 'approved' ? 'Active' : st === 'suspended' ? 'Suspended' : st === 'pending' ? 'Waiting for your approval' : st} · ${str(c.phone)}`,
            managers.length ? `Manager: ${managers.join(', ')}` : 'No manager',
            `Drivers: ${num(c.drivers_approved)} approved, ${num(c.drivers_waiting)} waiting for the manager's approval`,
            `Deliveries in progress: ${num(c.jobs_open)}`,
            owed[str(c.id)] ?? '',
          ]}>
            {st === 'pending' ? (
              <>
                <Button title="Approve" onPress={() => act(() => reviewCompany(str(c.id), 'approve', note))} />
                <Button title="Reject" variant="danger" disabled={!note.trim()} onPress={() => act(() => reviewCompany(str(c.id), 'reject', note))} />
              </>
            ) : null}
            {st === 'approved' || st === 'suspended' ? (
              <>
                <PersonSearch chosen={extra} onChoose={setExtra} label="Add another manager" />
                {extra ? <Button title={`Add ${extra.name} as manager`} variant="secondary" disabled={!note.trim()} onPress={() => act(async () => { await addManager(str(c.id), extra.id, note); setExtra(null); })} /> : null}
              </>
            ) : null}
            {st === 'approved' ? (
              <>
                <Button title="Show what they are owed" variant="secondary" onPress={() => showOwed(str(c.id))} />
                <Button title="Create a settlement" variant="secondary" onPress={() => act(() => createSettlement(str(c.id)))} />
                <Text style={styles.hint}>Only if something is wrong: suspending stops this company's manager and drivers from working on deliveries until you reactivate it.</Text>
                <Button title="Suspend this company" variant="danger" disabled={!note.trim()} onPress={() => act(() => reviewCompany(str(c.id), 'suspend', note))} />
              </>
            ) : null}
            {st === 'suspended' ? <Button title="Reactivate this company" onPress={() => act(() => reviewCompany(str(c.id), 'reactivate', note))} /> : null}
          </Card>
        );
      })}
      <SectionTitle>Open problems and disputes</SectionTitle>
      {(problems.data ?? []).length === 0 && !problems.loading ? <Text style={styles.hint}>Nothing open.</Text> : null}
      {(problems.data ?? []).map((i) => (
        <Card key={str(i.id)} title={`${str(i.kind).replace(/_/g, ' ')}${i.is_dispute ? ' (dispute)' : ''}`} lines={[str(i.note), `Reported by the ${str(i.source)}`]}>
          <Button title="Uphold and take company pay back" variant="danger" disabled={!note.trim()} onPress={() => act(() => resolveIncident(str(i.id), 'upheld', 'company', note))} />
          <Button title="Uphold, no money change" variant="secondary" disabled={!note.trim()} onPress={() => act(() => resolveIncident(str(i.id), 'upheld', 'none', note))} />
          <Button title="Reject the report" variant="secondary" disabled={!note.trim()} onPress={() => act(() => resolveIncident(str(i.id), 'rejected', 'none', note))} />
        </Card>
      ))}
      <SectionTitle>Settlements</SectionTitle>
      <Text style={styles.hint}>Marking paid only records that you paid outside the app.</Text>
      {(pay.data ?? []).length === 0 && !pay.loading ? <Text style={styles.hint}>No settlements yet.</Text> : null}
      {(pay.data ?? []).map((s) => (
        <Card key={str(s.id)} title={formatKwacha(num(s.total_zmw))} lines={[str(s.status), str(s.reference)]}>
          {str(s.status) === 'pending' ? <Button title="Mark as paid" disabled={!note.trim()} onPress={() => act(() => markSettlementPaid(str(s.id), note))} /> : null}
        </Card>
      ))}
      <SectionTitle>Recent activity</SectionTitle>
      {(audit.data ?? []).length === 0 && !audit.loading ? <Text style={styles.hint}>Nothing yet.</Text> : null}
      {(audit.data ?? []).slice(0, 30).map((a, i) => <Text key={i} style={styles.hint}>{when(str(a.at))}: {actionLabel(str(a.action))}</Text>)}
    </ScrollView>
  );
}

const ACTIONS: Record<string, string> = {
  'company.create': 'Company created', 'company.approve': 'Company approved', 'company.reject': 'Company rejected', 'company.suspend': 'Company suspended',
  'company.reactivate': 'Company reactivated', 'manager.add': 'Manager added', 'manager.remove': 'Manager removed',
  'driver.invite': 'Driver invited', 'driver.invite_cancel': 'Invitation cancelled', 'driver.apply': 'Driver sent details', 'driver.approve': 'Driver approved',
  'driver.reject': 'Driver turned down', 'driver.suspend': 'Driver suspended', 'driver.reactivate': 'Driver reactivated', 'driver.private_viewed': 'Driver documents opened',
  'job.claim': 'Company took a job', 'job.assign': 'Driver assigned', 'job.reassign': 'Job moved to another driver', 'job.cancel': 'Job cancelled',
  incident_resolved: 'Problem settled', settlement_created: 'Settlement created', settlement_paid: 'Settlement marked paid',
};
const actionLabel = (a: string) => ACTIONS[a] ?? a.replace(/[._]/g, ' ');
function when(iso: string): string {
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? iso : d.toLocaleString('en-GB', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.lg, gap: spacing.md, paddingBottom: spacing.xl * 2 },
  hint: { color: colors.muted },
});
