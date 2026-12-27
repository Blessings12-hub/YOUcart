import { useState } from 'react';
import { ScrollView, StyleSheet, Text } from 'react-native';

import { Button, Field, Notice, SectionTitle } from '../../src/components/ui';
import { str } from '../../src/domain/deliveryDept';
import { appointDeliveryAdmin, deliveryAdmins, removeDeliveryAdmin } from '../../src/features/deliverydept/api';
import { PersonSearch } from '../../src/features/deliverydept/PersonSearch';
import { Card, Loading, useLoad } from '../../src/features/deliverydept/ui';
import { friendlyError } from '../../src/lib/errors';
import { colors, spacing } from '../../src/theme';

// Technical admins appoint and remove YOUcart's delivery administrators. Nobody can appoint themselves.
export default function DeliveryTeam() {
  const admins = useLoad(deliveryAdmins, []);
  const [person, setPerson] = useState<{ id: string; name: string } | null>(null);
  const [reason, setReason] = useState('');
  const [msg, setMsg] = useState('');

  async function act(work: () => Promise<unknown>) {
    setMsg('');
    try { await work(); setReason(''); setPerson(null); await admins.reload(); } catch (e) { setMsg(friendlyError(e)); }
  }

  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.content} keyboardShouldPersistTaps="handled">
      <Notice>Delivery administrators run the delivery department for YOUcart: they create companies, handle disputes and record payments. They need two-step sign-in. Every appointment is recorded.</Notice>
      {msg ? <Notice tone="error">{msg}</Notice> : null}
      <Field label="Reason (required)" value={reason} onChangeText={setReason} />
      <SectionTitle>Appoint someone</SectionTitle>
      <PersonSearch chosen={person} onChoose={setPerson} label="Person" />
      {person ? <Button title={`Make ${person.name} a delivery administrator`} disabled={reason.trim().length < 5} onPress={() => act(() => appointDeliveryAdmin(person.id, reason))} /> : null}
      <SectionTitle>Current delivery administrators</SectionTitle>
      <Loading loading={admins.loading} error={admins.error} />
      {(admins.data ?? []).length === 0 && !admins.loading ? <Text style={styles.hint}>None yet. The delivery switch must be on for this to work.</Text> : null}
      {(admins.data ?? []).map((a) => (
        <Card key={str(a.user_id)} title={str(a.name)}>
          <Button title="Remove" variant="danger" disabled={reason.trim().length < 5} onPress={() => act(() => removeDeliveryAdmin(str(a.user_id), reason))} />
        </Card>
      ))}
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.lg, gap: spacing.md, paddingBottom: spacing.xl * 2 },
  hint: { color: colors.muted },
});
