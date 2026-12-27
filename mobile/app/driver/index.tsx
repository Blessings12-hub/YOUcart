import { useRouter } from 'expo-router';
import { useState } from 'react';
import { ScrollView, StyleSheet, Text, View } from 'react-native';

import { useAuth } from '../../src/auth/AuthProvider';
import { PlacePicker } from '../../src/components/PlacePicker';
import { Button, Chip, Field, Notice, SectionTitle } from '../../src/components/ui';
import { jobStatusLabel, num, str, VEHICLES } from '../../src/domain/deliveryDept';
import { formatKwacha } from '../../src/domain/money';
import { type DriverForm, driverHistory, driverJobs, driverMine, myInvites, pickDocument, registerDriver, setAvailability, takePhoto } from '../../src/features/deliverydept/api';
import { Card, Loading, useLoad } from '../../src/features/deliverydept/ui';
import { friendlyError } from '../../src/lib/errors';
import { colors, spacing } from '../../src/theme';

const EMPTY: DriverForm = { company: '', fullName: '', phone: '', email: '', vehicle: 'motorbike', plate: '', idType: 'nrc', idNumber: '', licence: '', licenceExpiry: '',
  emergencyName: '', emergencyPhone: '', locations: [], photo: null, idFront: null, idBack: null, licenceFile: null };

export default function Driver() {
  const router = useRouter();
  const { userId } = useAuth();
  const me = useLoad(driverMine, []);
  const invites = useLoad(myInvites, []);
  const jobs = useLoad(driverJobs, [me.data?.status]);
  const past = useLoad(driverHistory, [me.data?.status]);
  const [form, setForm] = useState<DriverForm>(EMPTY);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState('');
  const set = (patch: Partial<DriverForm>) => setForm((f) => ({ ...f, ...patch }));

  async function submit() {
    if (!userId) return;
    setBusy(true); setMsg('');
    try { await registerDriver(userId, form); setForm(EMPTY); await me.reload(); } catch (e) { setMsg(friendlyError(e)); } finally { setBusy(false); }
  }
  async function toggle(to: 'available' | 'offline') {
    try { await setAvailability(to); await me.reload(); } catch (e) { setMsg(friendlyError(e)); }
  }

  const d = me.data;
  const approved = d && str(d.status) === 'approved';
  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.content}>
      <Loading loading={me.loading} error={me.error} />
      {msg ? <Notice tone="error">{msg}</Notice> : null}
      {!me.loading && !d ? (
        (invites.data ?? []).length === 0 ? (
          <Notice>Drivers join by invitation. Ask your delivery company's manager to invite you, then come back here to give your details.</Notice>
        ) : (
        <>
          <Notice>Fields marked * are required. Your details stay pending until the company manager approves them. Your ID and licence photos are private: only your manager and YOUcart's delivery team can open them.</Notice>
          <SectionTitle>You were invited by</SectionTitle>
          <View style={styles.chips}>{(invites.data ?? []).map((i) => <Chip key={str(i.id)} label={str(i.company_name)} selected={form.company === str(i.company_id)} onPress={() => set({ company: str(i.company_id) })} />)}</View>
          <Field required label="Full name" value={form.fullName} onChangeText={(v) => set({ fullName: v })} />
          <Field required label="Phone number" value={form.phone} onChangeText={(v) => set({ phone: v })} keyboardType="phone-pad" />
          <Field label="Email (optional)" value={form.email} onChangeText={(v) => set({ email: v })} autoCapitalize="none" />
          <SectionTitle>Vehicle *</SectionTitle>
          <View style={styles.chips}>{VEHICLES.map((v) => <Chip key={v} label={v} selected={form.vehicle === v} onPress={() => set({ vehicle: v })} />)}</View>
          <Field label="Number plate (required for motorbike, car, van, truck)" value={form.plate} onChangeText={(v) => set({ plate: v })} autoCapitalize="characters" />
          <SectionTitle>ID type *</SectionTitle>
          <View style={styles.chips}>{(['nrc', 'passport'] as const).map((t) => <Chip key={t} label={t.replace('_', ' ')} selected={form.idType === t} onPress={() => set({ idType: t })} />)}</View>
          <Field required label="ID number" value={form.idNumber} onChangeText={(v) => set({ idNumber: v })} autoCapitalize="characters" />
          <Field label="Licence number (required for motorbike, car, van, truck)" value={form.licence} onChangeText={(v) => set({ licence: v })} />
          <Field label="Licence expiry, YYYY-MM-DD (required for motorbike, car, van, truck)" value={form.licenceExpiry} onChangeText={(v) => set({ licenceExpiry: v })} />
          <Field required label="Emergency contact name" value={form.emergencyName} onChangeText={(v) => set({ emergencyName: v })} />
          <Field required label="Emergency contact phone" value={form.emergencyPhone} onChangeText={(v) => set({ emergencyPhone: v })} keyboardType="phone-pad" />
          <SectionTitle>Where you can work *</SectionTitle>
          <PlacePicker value={null} onChange={(id) => { if (id != null && !form.locations.includes(id)) set({ locations: [...form.locations, id] }); }} label="Add a town" />
          <Text style={styles.hint}>{form.locations.length} place(s) added</Text>
          <SectionTitle>Photos</SectionTitle>
          <Button title={form.photo ? 'Your photo: added' : 'Take your photo *'} variant="secondary" onPress={async () => set({ photo: await takePhoto() ?? form.photo })} />
          <Button title={form.idFront ? 'ID front: added' : 'Add ID front *'} variant="secondary" onPress={async () => set({ idFront: await pickDocument() ?? form.idFront })} />
          <Button title={form.idBack ? 'ID back: added' : 'Add ID back'} variant="secondary" onPress={async () => set({ idBack: await pickDocument() ?? form.idBack })} />
          <Button title={form.licenceFile ? 'Licence: added' : 'Add licence photo'} variant="secondary" onPress={async () => set({ licenceFile: await pickDocument() ?? form.licenceFile })} />
          <Button title="Send my details" onPress={submit} loading={busy} disabled={!form.company} />
        </>
        )
      ) : null}
      {d && !approved ? <Notice tone="warning">{str(d.status) === 'pending' ? 'Your application is waiting for your company manager.' : `Your account is ${str(d.status)}. ${str(d.status_note)}`}</Notice> : null}
      {approved ? (
        <>
          <Card title={str(d.full_name)} lines={[`${str(d.company_name)} · ${str(d.vehicle_type)}`, `You are ${str(d.availability)}`]}>
            <Button title={str(d.availability) === 'offline' ? 'Go online' : 'Go offline'} variant="secondary" onPress={() => toggle(str(d.availability) === 'offline' ? 'available' : 'offline')} disabled={str(d.availability) === 'busy'} />
          </Card>
          <SectionTitle>My jobs</SectionTitle>
          <Loading loading={jobs.loading} error={jobs.error} />
          {(jobs.data ?? []).length === 0 && !jobs.loading ? <Text style={styles.hint}>No jobs right now.</Text> : null}
          {(jobs.data ?? []).map((j) => (
            <Card key={str(j.id)} title={str(j.item_title)} lines={[jobStatusLabel(str(j.status)), `${str(j.pickup_town)} to ${str(j.drop_town)}`, `You earn ${formatKwacha(num(j.allocation_zmw))}`]}>
              <Button title="Open" onPress={() => router.push({ pathname: '/driver/job/[id]', params: { id: str(j.id) } })} />
            </Card>
          ))}
          <SectionTitle>Finished</SectionTitle>
          {(past.data ?? []).map((j) => <Card key={str(j.id)} title={str(j.item_title)} lines={[jobStatusLabel(str(j.status)), str(j.drop_town)]} />)}
          <Button title="Refresh" variant="secondary" onPress={() => { void jobs.reload(); void past.reload(); }} />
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
