import { useState } from 'react';
import { ScrollView, StyleSheet, Text, View } from 'react-native';

import { Button, Chip, Field, Notice, SectionTitle } from '../../src/components/ui';
import { jobStatusLabel, num, str } from '../../src/domain/deliveryDept';
import { formatKwacha } from '../../src/domain/money';
import { assignJob, cancelJob, claimJob, cancelInvite, driverInvites, inviteDriver, companyDrivers, companyJobs, companyMine, companyQueue, earnings, incidents, resolveIncident, reviewDriver, settlements } from '../../src/features/deliverydept/api';
import { PersonSearch } from '../../src/features/deliverydept/PersonSearch';
import { StepUpGate } from '../../src/features/deliverydept/StepUpGate';
import { Card, Loading, useLoad } from '../../src/features/deliverydept/ui';
import { friendlyError } from '../../src/lib/errors';
import { colors, spacing } from '../../src/theme';

const STATUS_FILTERS = [null, 'unassigned', 'claimed', 'offered', 'accepted', 'collected', 'in_transit', 'delivered', 'failed', 'cancelled'] as const;

export default function DeliveryCompanyScreen() {
  return <StepUpGate><DeliveryCompany /></StepUpGate>;
}

function DeliveryCompany() {
  const mine = useLoad(companyMine, []);
  const [invitee, setInvitee] = useState<{ id: string; name: string } | null>(null);
  const [msg, setMsg] = useState('');
  const company = (mine.data ?? []).find((c) => str(c.status) === 'approved');
  const cid = company ? str(company.id) : '';
  const [status, setStatus] = useState<string | null>(null);
  const [driverFilter, setDriverFilter] = useState<string | null>(null);
  const [from, setFrom] = useState('');
  const [to, setTo] = useState('');
  const [note, setNote] = useState('');

  const queue = useLoad(() => (cid ? companyQueue(cid) : Promise.resolve([])), [cid]);
  const jobs = useLoad(() => (cid ? companyJobs(cid, status, driverFilter, from ? `${from}T00:00:00Z` : null, to ? `${to}T23:59:59Z` : null) : Promise.resolve([])), [cid, status, driverFilter, from, to]);
  const drivers = useLoad(() => (cid ? companyDrivers(cid, null) : Promise.resolve([])), [cid]);
  const invites = useLoad(() => (cid ? driverInvites(cid) : Promise.resolve([])), [cid]);
  const money = useLoad(() => (cid ? earnings(cid) : Promise.resolve(null)), [cid]);
  const problems = useLoad(() => (cid ? incidents(cid, 'open') : Promise.resolve([])), [cid]);
  const paid = useLoad(() => (cid ? settlements(cid) : Promise.resolve([])), [cid]);

  async function act(work: () => Promise<unknown>) {
    setMsg('');
    try { await work(); await Promise.all([queue.reload(), jobs.reload(), drivers.reload(), invites.reload(), money.reload(), problems.reload()]); } catch (e) { setMsg(friendlyError(e)); }
  }
  const all = jobs.data ?? [];
  const count = (s: string) => all.filter((j) => str(j.status) === s).length;
  const ready = (drivers.data ?? []).filter((d) => str(d.status) === 'approved' && str(d.availability) === 'available');

  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.content}>
      <Loading loading={mine.loading} error={mine.error} />
      {msg ? <Notice tone="error">{msg}</Notice> : null}
      {!mine.loading && (mine.data ?? []).length === 0 ? (
        <Notice>You do not manage a delivery company. YOUcart's delivery team appoints company managers. If you should have access, ask them to add you.</Notice>
      ) : null}
      {(mine.data ?? []).filter((c) => str(c.status) !== 'approved').map((c) => <Notice key={str(c.id)} tone="warning">{str(c.name)} is {str(c.status)}. {str(c.status_note)}</Notice>)}

      {company ? (
        <>
          <Card title={str(company.name)} lines={[
            'How it works',
            '1. Invite your drivers (Invite a driver, below).',
            '2. Each driver gives their details. Approve them under Drivers.',
            '3. Take a delivery from New jobs in your areas.',
            '4. Assign one of your available drivers. They accept, collect with the seller\'s code and deliver with the buyer\'s code.',
          ]} />
          <SectionTitle>Overview</SectionTitle>
          <Card title="Drivers" lines={[`${(drivers.data ?? []).filter((d) => str(d.status) === 'approved').length} approved, ${ready.length} available, ${(drivers.data ?? []).filter((d) => str(d.status) === 'pending').length} waiting for approval`]} />
          <Card title="Jobs" lines={[`${(queue.data ?? []).length} unassigned in your areas`, `${count('accepted') + count('offered') + count('collected') + count('in_transit')} active`, `${count('delivered')} delivered, ${count('failed')} failed (current filter)`]} />
          {money.data ? <Card title="Earnings" lines={[`Earned ${formatKwacha(num(money.data.earned_zmw))}, taken back ${formatKwacha(Math.abs(num(money.data.reversed_zmw)))}`,
            `Net ${formatKwacha(num(money.data.net_zmw))}`, `Ready to be paid ${formatKwacha(num(money.data.ready_to_settle_zmw))}`, `Paid so far ${formatKwacha(num(money.data.paid_zmw))}`,
            `Still owed ${formatKwacha(num(money.data.outstanding_zmw))}`, `Delivered ${num(money.data.jobs_delivered)}, failed ${num(money.data.jobs_failed)}`]} /> : null}
          <Text style={styles.hint}>Pay is recorded here. Payments are made outside the app.</Text>

          <SectionTitle>New jobs in your areas</SectionTitle>
          {(queue.data ?? []).map((j) => (
            <Card key={str(j.id)} title={str(j.item_title)} lines={[`${str(j.pickup_town)} to ${str(j.drop_town)}`, `${str(j.vehicle_type)} · pays ${formatKwacha(num(j.allocation_zmw))}`]}>
              <Button title="Take this job" onPress={() => act(() => claimJob(str(j.id), cid))} />
            </Card>
          ))}

          <SectionTitle>Jobs</SectionTitle>
          <View style={styles.chips}>{STATUS_FILTERS.map((s) => <Chip key={s ?? 'all'} label={s ? jobStatusLabel(s) : 'All'} selected={status === s} onPress={() => setStatus(s)} />)}</View>
          <Field label="From date (YYYY-MM-DD)" value={from} onChangeText={setFrom} />
          <Field label="To date (YYYY-MM-DD)" value={to} onChangeText={setTo} />
          {driverFilter ? <Button title="Show all drivers" variant="secondary" onPress={() => setDriverFilter(null)} /> : null}
          <Loading loading={jobs.loading} error={jobs.error} />
          {all.map((j) => (
            <Card key={str(j.id)} title={str(j.item_title)} lines={[jobStatusLabel(str(j.status)), str(j.drop_town), `Pays ${formatKwacha(num(j.allocation_zmw))}`]}>
              {['claimed'].includes(str(j.status)) ? ready.map((d) => <Button key={str(d.id)} title={`Give to ${str(d.full_name)}`} variant="secondary" onPress={() => act(() => assignJob(str(j.id), str(d.id)))} />) : null}
              {['unassigned', 'claimed', 'offered', 'accepted'].includes(str(j.status)) ? <Button title="Cancel job" variant="danger" onPress={() => act(() => cancelJob(str(j.id), note || 'Cancelled by the company'))} /> : null}
            </Card>
          ))}
          <Field label="Reason (used when cancelling or deciding)" value={note} onChangeText={setNote} />

          <SectionTitle>Invite a driver</SectionTitle>
          <Text style={styles.hint}>The person needs a YOUcart account. After you invite them, they open Delivery work in their app, give their details and documents, and wait for your approval.</Text>
          <PersonSearch chosen={invitee} onChoose={setInvitee} label="Person to invite" />
          {invitee ? <Button title={`Invite ${invitee.name}`} onPress={() => act(async () => { await inviteDriver(cid, invitee.id); setInvitee(null); })} /> : null}
          {(invites.data ?? []).filter((i) => str(i.status) === 'open').map((i) => (
            <Card key={str(i.id)} title={str(i.name)} lines={['Invited, has not given details yet']}>
              <Button title="Cancel invitation" variant="secondary" onPress={() => act(() => cancelInvite(str(i.id)))} />
            </Card>
          ))}

          <SectionTitle>Drivers</SectionTitle>
          {(drivers.data ?? []).map((d) => (
            <Card key={str(d.id)} title={str(d.full_name)} lines={[`${str(d.vehicle_type)} · ${str(d.status)} · ${str(d.availability)}`, str(d.phone)]}>
              {str(d.status) === 'pending' ? (
                <>
                  <Button title="Approve" onPress={() => act(() => reviewDriver(str(d.id), 'approve', note))} />
                  <Button title="Reject" variant="danger" onPress={() => act(() => reviewDriver(str(d.id), 'reject', note))} disabled={!note.trim()} />
                </>
              ) : null}
              {str(d.status) === 'approved' ? <Button title="Suspend" variant="danger" onPress={() => act(() => reviewDriver(str(d.id), 'suspend', note))} disabled={!note.trim()} /> : null}
              {str(d.status) === 'suspended' ? <Button title="Reactivate" onPress={() => act(() => reviewDriver(str(d.id), 'reactivate', note))} /> : null}
              <Button title="Show only this driver's jobs" variant="secondary" onPress={() => setDriverFilter(str(d.id))} />
            </Card>
          ))}

          <SectionTitle>Problems to look at</SectionTitle>
          {(problems.data ?? []).length === 0 ? <Text style={styles.hint}>No open problems.</Text> : null}
          {(problems.data ?? []).map((i) => (
            <Card key={str(i.id)} title={str(i.kind).replace(/_/g, ' ')} lines={[str(i.note), `Reported by the ${str(i.source)}`]}>
              <Button title="Mark as handled" variant="secondary" disabled={!note.trim()} onPress={() => act(() => resolveIncident(str(i.id), 'no_fault', 'none', note))} />
            </Card>
          ))}

          <SectionTitle>Payments</SectionTitle>
          {(paid.data ?? []).map((s) => <Card key={str(s.id)} title={formatKwacha(num(s.total_zmw))} lines={[str(s.status), str(s.reference)]} />)}
        </>
      ) : null}
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.lg, gap: spacing.md, paddingBottom: spacing.xl * 2 },
  chips: { flexDirection: 'row', flexWrap: 'wrap', gap: spacing.sm },
  hint: { color: colors.muted },
});
