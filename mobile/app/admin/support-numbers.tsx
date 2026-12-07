import { useFocusEffect } from 'expo-router';
import { useCallback, useState } from 'react';
import { ScrollView, StyleSheet, Text, View } from 'react-native';

import { Button, ButtonRow, Chip, Field, Notice, SectionTitle } from '../../src/components/ui';
import { phoneProblem } from '../../src/domain/supportChat';
import {
  assistantEnabled, deleteContact, fetchStaffContacts, saveContact, setAssistant, type StaffContact,
} from '../../src/features/support/api';
import { friendlyError } from '../../src/lib/errors';
import { colors, radius, spacing } from '../../src/theme';

// The phone numbers people see at the end of a help chat, and the switch for the AI helper.
export default function SupportNumbers() {
  const [rows, setRows] = useState<StaffContact[]>([]);
  const [editing, setEditing] = useState<string | 'new' | null>(null);
  const [label, setLabel] = useState('');
  const [phone, setPhone] = useState('');
  const [hours, setHours] = useState('');
  const [sort, setSort] = useState('1');
  const [active, setActive] = useState(true);
  const [aiOn, setAiOn] = useState(true);
  const [reason, setReason] = useState('');
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');
  const [error, setError] = useState('');

  const load = useCallback(async () => {
    try { setRows(await fetchStaffContacts()); setAiOn(await assistantEnabled()); setError(''); } catch (e) { setError(friendlyError(e)); }
  }, []);
  useFocusEffect(useCallback(() => { load(); }, [load]));

  function edit(r: StaffContact | null) {
    setEditing(r ? r.id : 'new'); setLabel(r?.label ?? ''); setPhone(r?.phone ?? ''); setHours(r?.hours ?? ''); setSort(String(r?.sortOrder ?? rows.length + 1)); setActive(r?.active ?? true);
    setMessage(''); setError('');
  }

  async function run(fn: () => Promise<unknown>, done: string) {
    setBusy(true); setError(''); setMessage('');
    try { await fn(); setMessage(done); setEditing(null); await load(); } catch (e) { setError(friendlyError(e)); } finally { setBusy(false); }
  }

  function save() {
    const prob = phoneProblem(phone);
    if (!label.trim()) { setError('Add a name, for example "Customer support".'); return; }
    if (prob) { setError(prob); return; }
    run(() => saveContact(editing === 'new' ? null : editing, label.trim(), phone.trim(), hours.trim(), Number(sort) || 1, active), 'Saved. People see it in the help chat now.');
  }

  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.pad} keyboardShouldPersistTaps="handled">
      {error ? <Notice tone="error">{error}</Notice> : null}
      {message ? <Notice>{message}</Notice> : null}
      <SectionTitle>Support phone numbers</SectionTitle>
      <Text style={styles.meta}>These show at the end of the AI chat and on the help page. People tap a number to call.</Text>
      {rows.length === 0 ? <Text style={styles.meta}>No numbers yet.</Text> : null}
      {rows.map((r) => (
        <View key={r.id} style={styles.card}>
          <Text style={styles.title}>{r.label}{r.active ? '' : ' (hidden)'}</Text>
          <Text style={styles.text}>{r.phone}{r.hours ? ` · ${r.hours}` : ''}</Text>
          <ButtonRow>
            <Button title="Edit" variant="secondary" compact onPress={() => edit(r)} />
            <Button title="Delete" variant="secondary" compact onPress={() => run(() => deleteContact(r.id), 'Deleted.')} />
          </ButtonRow>
        </View>
      ))}
      {editing ? (
        <View style={styles.card}>
          <Field label="Name" value={label} onChangeText={setLabel} maxLength={60} />
          <Field label="Phone number (for example +260 97 1234567)" value={phone} onChangeText={setPhone} keyboardType="phone-pad" maxLength={22} />
          <Field label="Hours (optional, for example Mon–Fri 8:00–17:00)" value={hours} onChangeText={setHours} maxLength={80} />
          <Field label="Order (1 shows first)" value={sort} onChangeText={setSort} keyboardType="number-pad" maxLength={2} />
          <Chip label={active ? 'Showing to people' : 'Hidden'} selected={active} onPress={() => setActive(!active)} />
          <ButtonRow>
            <Button title="Cancel" variant="secondary" onPress={() => setEditing(null)} disabled={busy} />
            <Button title="Save" onPress={save} loading={busy} />
          </ButtonRow>
        </View>
      ) : <Button title="Add a number" onPress={() => edit(null)} />}

      <SectionTitle>AI helper</SectionTitle>
      <Text style={styles.meta}>The helper is {aiOn ? 'ON' : 'OFF'}. When off, people go straight to the numbers and "Message our team". Only a Tech admin can change this.</Text>
      <Field label="Reason (saved in the audit log)" value={reason} onChangeText={setReason} maxLength={200} />
      <Button title={aiOn ? 'Switch AI helper off' : 'Switch AI helper on'} variant="secondary" loading={busy}
        onPress={() => reason.trim().length < 5 ? setError('Write a short reason first.') : run(() => setAssistant(!aiOn, reason.trim()), 'Done.')} />
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  pad: { padding: spacing.lg, gap: spacing.md },
  meta: { color: colors.muted, fontSize: 13 },
  title: { fontWeight: '700', color: colors.text },
  text: { color: colors.text },
  card: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.md, gap: spacing.sm },
});
