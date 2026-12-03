import { StyleSheet, Text, View } from 'react-native';

import { Chip, Field, SectionTitle } from './ui';
import { colors, spacing } from '../theme';

export const CONTACT_METHODS = [
  { key: 'call', label: 'Phone call' },
  { key: 'whatsapp', label: 'WhatsApp' },
  { key: 'sms', label: 'Text message' },
  { key: 'email', label: 'Email' },
] as const;

// How YOUcart officers can reach the person to confirm who they are. The number is private: only the officers who check
// applications can read it, and every look is recorded.
export function ContactFields({
  phoneLabel, phone, onPhone, preferred, onPreferred, extra,
}: {
  phoneLabel: string; phone: string; onPhone: (v: string) => void; preferred: string; onPreferred: (v: string) => void; extra?: React.ReactNode;
}) {
  return (
    <View style={styles.box}>
      <SectionTitle required>How we can reach you</SectionTitle>
      <Text style={styles.hint}>An officer will telephone this number to confirm your details before you are approved. It is private.</Text>
      <Field required label={phoneLabel} value={phone} onChangeText={onPhone} keyboardType="phone-pad" placeholder="0971 000 111" />
      {extra}
      <Text style={styles.hint}>Best way to reach me</Text>
      <View style={styles.chips}>
        {CONTACT_METHODS.map((m) => <Chip key={m.key} label={m.label} selected={preferred === m.key} onPress={() => onPreferred(m.key)} />)}
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  box: { gap: spacing.sm },
  hint: { color: colors.muted, fontSize: 13 },
  chips: { flexDirection: 'row', flexWrap: 'wrap', gap: spacing.sm },
});
