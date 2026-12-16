import { useEffect, useState } from 'react';
import { StyleSheet, Text, View } from 'react-native';

import { requestOptions, type RequestOption } from '../features/guided/api';
import { friendlyError } from '../lib/errors';
import { colors, spacing } from '../theme';
import { Button, Chip, Field, Notice } from './ui';

// Asking the applicant for more: pick a fixed request. Staff cannot write their own wording; a short detail is allowed.
export function RequestPicker({ type, busy, onSend }: {
  type: 'seller_application' | 'business_application'; busy: boolean; onSend: (message: string, kinds: string[]) => void;
}) {
  const [opts, setOpts] = useState<RequestOption[] | null>(null);
  const [pick, setPick] = useState<RequestOption | null>(null);
  const [detail, setDetail] = useState('');
  const [error, setError] = useState('');
  useEffect(() => { requestOptions(type).then(setOpts).catch((e) => setError(friendlyError(e))); }, [type]);
  return (
    <View style={{ gap: spacing.sm }}>
      {error ? <Notice tone="error">{error}</Notice> : null}
      {(opts ?? []).map((o) => <Chip key={o.key} label={o.text} selected={pick?.key === o.key} onPress={() => setPick(o)} />)}
      {pick ? (
        <>
          <Field label="Short detail (optional, up to 120 characters)" value={detail} onChangeText={(t) => setDetail(t.slice(0, 120))} />
          <Button title="Send request" disabled={busy} onPress={() => onSend(detail.trim() ? `${pick.text} (${detail.trim()})` : pick.text, pick.kinds ?? [])} />
        </>
      ) : <Text style={{ fontSize: 13, color: colors.muted }}>Choose what to ask for.</Text>}
    </View>
  );
}
