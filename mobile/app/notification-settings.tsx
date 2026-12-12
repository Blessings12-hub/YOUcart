import { useFocusEffect } from 'expo-router';
import { useCallback, useState } from 'react';
import { Pressable, ScrollView, StyleSheet, Switch, Text, View } from 'react-native';

import { Button, Notice } from '../src/components/ui';
import { CATEGORIES, canTurnOff } from '../src/domain/notifications';
import {
  fetchChannels,
  fetchSettings,
  saveSetting,
  type Channels,
  type NotificationSetting,
} from '../src/features/notifications/api';
import { fetchMarketingConsent, setMarketingConsent } from '../src/features/legal/api';
import { fetchPresenceHidden, setPresenceHidden } from '../src/features/chat/api';
import { enablePush } from '../src/features/notifications/push';
import { friendlyError } from '../src/lib/errors';
import { colors, radius, spacing } from '../src/theme';

export default function NotificationSettingsScreen() {
  const [settings, setSettings] = useState<NotificationSetting[]>([]);
  const [channels, setChannels] = useState<Channels>({ push: true, email: false, sms: false });
  const [error, setError] = useState('');
  const [pushNote, setPushNote] = useState('');
  const [marketing, setMarketing] = useState(false);
  const [showOnline, setShowOnline] = useState(true);
  const [tab, setTab] = useState<'alerts' | 'privacy'>('alerts');

  const load = useCallback(async () => {
    try {
      const [s, c, m] = await Promise.all([fetchSettings(), fetchChannels(), fetchMarketingConsent()]);
      setMarketing(m);
      setShowOnline(!(await fetchPresenceHidden().catch(() => false)));
      setSettings(s);
      setChannels(c);
      setError('');
    } catch (e) {
      setError(friendlyError(e));
    }
  }, []);

  useFocusEffect(
    useCallback(() => {
      void load();
    }, [load]),
  );

  async function change(next: NotificationSetting) {
    const before = settings;
    setSettings((prev) => prev.map((s) => (s.category === next.category ? next : s)));
    try {
      await saveSetting(next);
    } catch (e) {
      setSettings(before);
      setError(friendlyError(e));
    }
  }

  async function changeMarketing(v: boolean) {
    setMarketing(v);
    try {
      await setMarketingConsent(v);
    } catch (e) {
      setMarketing(!v);
      setError(friendlyError(e));
    }
  }

  async function changeShowOnline(v: boolean) {
    setShowOnline(v);
    try {
      await setPresenceHidden(!v);
    } catch (e) {
      setShowOnline(!v);
      setError(friendlyError(e));
    }
  }

  async function turnOnPush() {
    const r = await enablePush();
    setPushNote(
      r === 'on'
        ? 'Push notifications are on for this phone.'
        : r === 'denied'
          ? 'Notifications are blocked for YOUcart. Allow them in your phone settings.'
          : r === 'needs-home-screen'
            ? 'On iPhone, first open this site in Safari, tap Share, then "Add to Home Screen". Open YOUcart from the new icon, then try again.'
            : 'Push is not available in this version of the app yet.',
    );
  }

  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.content}>
      {error ? <Notice tone="error">{error}</Notice> : null}
      <View style={styles.tabs}>
        <Pressable accessibilityRole="tab" accessibilityState={{ selected: tab === 'alerts' }} onPress={() => setTab('alerts')} style={[styles.tab, tab === 'alerts' && styles.tabOn]}>
          <Text style={[styles.tabText, tab === 'alerts' && styles.tabTextOn]}>Alerts</Text>
        </Pressable>
        <Pressable accessibilityRole="tab" accessibilityState={{ selected: tab === 'privacy' }} onPress={() => setTab('privacy')} style={[styles.tab, tab === 'privacy' && styles.tabOn]}>
          <Text style={[styles.tabText, tab === 'privacy' && styles.tabTextOn]}>Privacy and offers</Text>
        </Pressable>
      </View>
      {tab === 'privacy' ? (
        <>
      <View style={styles.card}>
        <Text style={styles.title}>Offers and news from YOUcart</Text>
        <Text style={styles.hint}>Optional. Off unless you turn it on. You can turn it off at any time. You do not need it to use YOUcart.</Text>
        <Line label="Send me offers and news" value={marketing} onChange={changeMarketing} />
      </View>
      <View style={styles.card}>
        <Text style={styles.title}>Chat privacy</Text>
        <Text style={styles.hint}>Let people you chat with see when you are online and when you were last seen. If you turn this off, you will not see theirs either.</Text>
        <Line label="Show online and last seen" value={showOnline} onChange={changeShowOnline} />
      </View>
        </>
      ) : (
        <>
      <Button title="Turn on push for this phone" variant="secondary" onPress={turnOnPush} />
      {pushNote ? <Notice>{pushNote}</Notice> : null}
      {!channels.email && !channels.sms ? (
        <Notice>Email and SMS are not available yet. In-app and push are.</Notice>
      ) : null}
      {CATEGORIES.map((c) => {
        const s = settings.find((x) => x.category === c.key);
        if (!s) return null;
        const locked = !canTurnOff(c.key);
        return (
          <View key={c.key} style={styles.card}>
            <Text style={styles.title}>{c.label}</Text>
            <Text style={styles.hint}>{c.hint}</Text>
            <Line label="Show in the app" value={s.inApp} disabled={locked} onChange={(v) => change({ ...s, inApp: v })} />
            <Line label="Push to this phone" value={s.push} disabled={locked || !s.inApp} onChange={(v) => change({ ...s, push: v })} />
            {channels.email ? <Line label="Email" value={s.email} disabled={!s.inApp} onChange={(v) => change({ ...s, email: v })} /> : null}
            {channels.sms ? <Line label="SMS" value={s.sms} disabled={!s.inApp} onChange={(v) => change({ ...s, sms: v })} /> : null}
          </View>
        );
      })}
        </>
      )}
    </ScrollView>
  );
}

function Line({ label, value, disabled, onChange }: { label: string; value: boolean; disabled?: boolean; onChange: (v: boolean) => void }) {
  return (
    <View style={styles.line}>
      <Text style={styles.label}>{label}</Text>
      <Switch value={value} onValueChange={onChange} disabled={disabled} />
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.lg, gap: spacing.md },
  card: { backgroundColor: colors.surface, borderRadius: radius.md, padding: spacing.md, gap: spacing.sm, borderWidth: 1, borderColor: colors.border },
  tabs: { flexDirection: 'row', gap: spacing.sm },
  tab: { flex: 1, minHeight: 44, alignItems: 'center', justifyContent: 'center', borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, backgroundColor: colors.surface },
  tabOn: { backgroundColor: colors.primary, borderColor: colors.primary },
  tabText: { color: colors.text, fontWeight: '600' },
  tabTextOn: { color: colors.onPrimary },
  title: { color: colors.text, fontSize: 16, fontWeight: '700' },
  hint: { color: colors.muted, fontSize: 13 },
  line: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between' },
  label: { color: colors.text, fontSize: 15 },
});
