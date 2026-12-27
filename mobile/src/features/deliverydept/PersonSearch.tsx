import { useState } from 'react';
import { StyleSheet, Text, View } from 'react-native';

import { Button, Chip, Field } from '../../components/ui';
import { findPeople } from '../admin/api';
import { friendlyError } from '../../lib/errors';
import { colors, spacing } from '../../theme';

// Find a person by name and pick them. Used wherever someone is appointed or invited.
export function PersonSearch({ chosen, onChoose, label, required }: { required?: boolean; chosen: { id: string; name: string } | null; onChoose: (p: { id: string; name: string } | null) => void; label: string }) {
  const [term, setTerm] = useState('');
  const [people, setPeople] = useState<{ id: string; name: string }[]>([]);
  const [error, setError] = useState('');
  async function search() {
    try { setPeople(await findPeople(term)); setError(''); } catch (e) { setError(friendlyError(e)); }
  }
  if (chosen) {
    return (
      <View style={styles.box}>
        <Text style={styles.text}>{label}: {chosen.name}</Text>
        <Button title="Choose someone else" variant="secondary" onPress={() => { onChoose(null); setPeople([]); }} />
      </View>
    );
  }
  return (
    <View style={styles.box}>
      <Field required={required} label={`${label} (type their name, then tap Search)`} value={term} onChangeText={setTerm} />
      <Button title="Search" variant="secondary" onPress={search} disabled={term.trim().length < 2} />
      {error ? <Text style={styles.error}>{error}</Text> : null}
      <View style={styles.chips}>{people.map((p) => <Chip key={p.id} label={p.name} selected={false} onPress={() => onChoose(p)} />)}</View>
    </View>
  );
}

const styles = StyleSheet.create({
  box: { gap: spacing.sm },
  chips: { flexDirection: 'row', flexWrap: 'wrap', gap: spacing.sm },
  text: { color: colors.text },
  error: { color: colors.danger },
});
