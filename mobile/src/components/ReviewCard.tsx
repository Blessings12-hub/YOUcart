import { useRouter } from 'expo-router';
import { useCallback, useEffect, useState } from 'react';
import { Pressable, ScrollView, StyleSheet, Text, View } from 'react-native';

import {
  CHECKLIST_ITEMS, CHECK_METHODS, CHECK_OUTCOMES, PROOF_KINDS, allChecked, decisionLabel, emptyChecklist, outcomeLabel, proofBlocksApproval, proofHelp, proofLabel,
  proofStatusLabel, reasonNeedsNote, reasonsFor, reviewProblem, sellerLine, type Checklist, type ProofKind, type Reason, type ReviewContext, type ReviewDecision,
} from '../domain/moderation';
import { conditionLabel } from '../domain/listing';
import { formatKwacha } from '../domain/money';
import {
  clearReviewFlag, decideProof, fetchListingNumber, fetchReviewContext, recordListingCheck, requestProof, reviewListing, type QueuedListing,
} from '../features/admin/api';
import { friendlyError } from '../lib/errors';
import { listingImageUrl } from '../lib/supabase';
import { colors, radius, spacing } from '../theme';
import { PhotoViewer } from './PhotoViewer';
import { RetryImage } from './RetryImage';
import { Button, Chip, Field, Notice, SectionTitle } from './ui';

// One listing waiting for review: the photos, what we know about the seller, the four checks, proof and call tools,
// and the three decisions. The database enforces every rule; this screen only guides.
export function ReviewCard({ item, reasons, onDone }: { item: QueuedListing; reasons: Reason[]; onDone: () => void }) {
  const router = useRouter();
  const [ctx, setCtx] = useState<ReviewContext | null>(null);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const [checklist, setChecklist] = useState<Checklist>(emptyChecklist());
  const [decision, setDecision] = useState<ReviewDecision | null>(null);
  const [reason, setReason] = useState<string | null>(null);
  const [note, setNote] = useState('');
  const [viewer, setViewer] = useState<number | null>(null);
  const [flagNote, setFlagNote] = useState('');

  const loadCtx = useCallback(async () => {
    try { setCtx(await fetchReviewContext(item.id)); } catch (e) { setError(friendlyError(e)); }
  }, [item.id]);
  useEffect(() => { void loadCtx(); }, [loadCtx]);

  const flagged = (ctx?.matchingPhotos ?? []).some((m) => m.status === 'open');
  const problem = reviewProblem(decision, checklist, reason, note, flagged);
  const blocked = decision === 'approved' && proofBlocksApproval(ctx?.proof?.status);

  async function send() {
    if (problem || !decision) { setError(problem || 'Choose a decision first.'); return; }
    if (blocked) { setError('Proof of ownership has been asked for. Decide on it first.'); return; }
    setBusy(true); setError('');
    try {
      await reviewListing(item.id, decision, reason, note, checklist);
      onDone();
    } catch (e) { setError(friendlyError(e)); } finally { setBusy(false); }
  }

  return (
    <View style={styles.card}>
      {item.imagePaths.length > 0 ? (
        <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: spacing.sm }}>
          {item.imagePaths.map((path, i) => (
            <Pressable key={path} onPress={() => setViewer(i)} accessibilityRole="button" accessibilityLabel={`Open photo ${i + 1} full screen`}>
              <RetryImage source={{ uri: listingImageUrl(path) }} style={styles.photo} resizeMode="cover" />
            </Pressable>
          ))}
        </ScrollView>
      ) : <Notice tone="warning">This listing has no photos.</Notice>}
      <PhotoViewer paths={item.imagePaths} start={viewer ?? 0} visible={viewer !== null} onClose={() => setViewer(null)} />

      <Text style={styles.title}>{item.title}</Text>
      <Text style={styles.price}>{formatKwacha(item.price)} · {conditionLabel(item.condition)}</Text>
      <Text style={styles.meta}>Seller: {item.sellerName}{item.sellerState !== 'active' ? ` (${item.sellerState})` : ''}</Text>
      {item.note ? <Notice tone="warning">{item.note}</Notice> : null}
      <Button
        title="Message the seller about this listing"
        variant="secondary"
        onPress={() => router.push({ pathname: '/admin/case-new', params: { subjectType: 'listing', subjectId: item.id, label: item.title } })}
      />

      {ctx ? (
        <View style={styles.box}>
          <Text style={styles.boxTitle}>About the seller</Text>
          <Text style={styles.small}>{sellerLine(ctx)}</Text>
          {ctx.trusted ? <Text style={styles.small}>Counts as a trusted seller.</Text> : null}
          {ctx.alwaysReview ? (
            <>
              <Notice tone="warning">This seller is on "always review" after confirmed problems.</Notice>
              <Field label="Why can the extra checks stop? (needed to clear)" value={flagNote} onChangeText={setFlagNote} maxLength={300} />
              <Button title="Clear the always-review flag" variant="secondary" disabled={flagNote.trim().length < 5} onPress={async () => {
                try { await clearReviewFlag(item.sellerId, flagNote); setFlagNote(''); await loadCtx(); } catch (e) { setError(friendlyError(e)); }
              }} />
            </>
          ) : null}
          {ctx.matchingPhotos.map((m, i) => (
            <Notice key={i} tone="warning">{`A photo is the same file as one on "${m.otherTitle}" (${m.otherSeller}) - ${m.status === 'open' ? 'not checked yet' : m.status}.`}</Notice>
          ))}
          {ctx.history.length > 0 ? (
            <Text style={styles.small}>{`Earlier on this listing: ${ctx.history.map((h) => `${decisionLabel(h.decision)}${h.reason ? ` (${h.reason})` : ''}`).join('; ')}`}</Text>
          ) : null}
        </View>
      ) : null}

      <ProofBox item={item} ctx={ctx} onChanged={loadCtx} onError={setError} />
      <CheckBox item={item} ctx={ctx} onChanged={loadCtx} onError={setError} />

      <SectionTitle>Checks (all four needed to approve)</SectionTitle>
      {CHECKLIST_ITEMS.map((c) => (
        <Pressable key={c.key} accessibilityRole="checkbox" accessibilityState={{ checked: checklist[c.key] }}
          onPress={() => setChecklist((s) => ({ ...s, [c.key]: !s[c.key] }))} style={styles.checkRow}>
          <View style={[styles.tick, checklist[c.key] && styles.tickOn]}><Text style={styles.tickText}>{checklist[c.key] ? '✓' : ''}</Text></View>
          <Text style={styles.checkText}>{c.label}</Text>
        </Pressable>
      ))}

      <SectionTitle>Decision</SectionTitle>
      <View style={styles.chips}>
        <Chip label="Approve" selected={decision === 'approved'} onPress={() => { setDecision('approved'); setReason(null); }} />
        <Chip label="Needs changes" selected={decision === 'changes_requested'} onPress={() => { setDecision('changes_requested'); setReason(null); }} />
        <Chip label="Turn down" selected={decision === 'rejected'} onPress={() => { setDecision('rejected'); setReason(null); }} />
      </View>
      {decision && decision !== 'approved' ? (
        <>
          <Text style={styles.small}>{decision === 'rejected' ? 'Why is it being turned down? The seller sees this.' : 'What should the seller fix? The seller sees this.'}</Text>
          <View style={styles.chips}>
            {reasonsFor(reasons, decision).map((r) => <Chip key={r.code} label={r.label} selected={reason === r.code} onPress={() => setReason(r.code)} />)}
          </View>
        </>
      ) : null}
      {decision ? (
        <Field
          label={decision === 'approved' ? (flagged ? 'What did you check about the matching photo? (required)' : 'Note (optional)') : reasonNeedsNote(reason) ? 'Explain (required)' : 'Add a note for the seller (optional)'}
          value={note} onChangeText={setNote} multiline maxLength={400} style={{ minHeight: 70, textAlignVertical: 'top' }}
        />
      ) : null}
      {error ? <Notice tone="error">{error}</Notice> : null}
      {decision === 'approved' && !allChecked(checklist) ? <Text style={styles.small}>Tick all four checks to approve.</Text> : null}
      <Button
        title={decision === 'approved' ? 'Approve listing' : decision === 'changes_requested' ? 'Send back for changes' : decision === 'rejected' ? 'Turn down listing' : 'Choose a decision'}
        variant={decision === 'rejected' ? 'danger' : 'primary'} onPress={send} loading={busy} disabled={!decision || !!problem || blocked}
      />
    </View>
  );
}

function ProofBox({ item, ctx, onChanged, onError }: { item: QueuedListing; ctx: ReviewContext | null; onChanged: () => void; onError: (m: string) => void }) {
  const [kind, setKind] = useState<ProofKind>('serial_or_imei');
  const [text, setText] = useState('');
  const [busy, setBusy] = useState(false);
  const proof = ctx?.proof ?? null;
  const live = proof && (proof.status === 'open' || proof.status === 'submitted');

  async function run(fn: () => Promise<void>) {
    setBusy(true); onError('');
    try { await fn(); setText(''); onChanged(); } catch (e) { onError(friendlyError(e)); } finally { setBusy(false); }
  }

  return (
    <View style={styles.box}>
      <Text style={styles.boxTitle}>Proof of ownership</Text>
      {proof ? (
        <>
          <Text style={styles.small}>{`${proofLabel(proof.kind)} - ${proofStatusLabel(proof.status)}`}</Text>
          {proof.reply ? <Text style={styles.reply}>{`Seller wrote: ${proof.reply}`}</Text> : null}
          {proof.status === 'submitted' ? (
            <>
              <Field label="Note (required if it is not enough)" value={text} onChangeText={setText} maxLength={300} />
              <View style={{ gap: spacing.sm }}>
                <Button title="Accept the proof" onPress={() => run(() => decideProof(proof.id, true, text))} loading={busy} />
                <Button title="Not enough" variant="secondary" onPress={() => run(() => decideProof(proof.id, false, text))} disabled={busy || text.trim() === ''} />
              </View>
            </>
          ) : null}
        </>
      ) : <Text style={styles.small}>None asked for.</Text>}
      {!live ? (
        <>
          <Text style={styles.small}>Ask the seller to show they own it (they have a few days to answer, and you cannot approve until you decide):</Text>
          <View style={styles.chips}>{PROOF_KINDS.map((p) => <Chip key={p.kind} label={p.label} selected={kind === p.kind} onPress={() => setKind(p.kind)} />)}</View>
          <Text style={styles.small}>{proofHelp(kind)}</Text>
          <Field label="Extra instructions (optional)" value={text} onChangeText={setText} maxLength={300} />
          <Button title="Ask for proof" variant="secondary" onPress={() => run(() => requestProof(item.id, kind, text))} loading={busy} />
        </>
      ) : null}
    </View>
  );
}

function CheckBox({ item, ctx, onChanged, onError }: { item: QueuedListing; ctx: ReviewContext | null; onChanged: () => void; onError: (m: string) => void }) {
  const [number, setNumber] = useState<string | null>(null);
  const [method, setMethod] = useState<'call' | 'message'>('call');
  const [outcome, setOutcome] = useState<'confirmed' | 'not_confirmed' | 'no_answer' | 'declined'>('confirmed');
  const [text, setText] = useState('');
  const [busy, setBusy] = useState(false);
  const [shown, setShown] = useState(false);

  async function reveal() {
    setBusy(true); onError('');
    try { setNumber(await fetchListingNumber(item.id)); setShown(true); } catch (e) { onError(friendlyError(e)); } finally { setBusy(false); }
  }
  async function save() {
    setBusy(true); onError('');
    try { await recordListingCheck(item.id, method, outcome, text); setText(''); onChanged(); } catch (e) { onError(friendlyError(e)); } finally { setBusy(false); }
  }

  return (
    <View style={styles.box}>
      <Text style={styles.boxTitle}>Call or message check</Text>
      {(ctx?.checks ?? []).map((c, i) => (
        <Text key={i} style={styles.small}>{`${c.method === 'call' ? 'Call' : 'Message'}: ${outcomeLabel(c.outcome)}${c.note ? ` - ${c.note}` : ''} (${c.at.slice(0, 10)})`}</Text>
      ))}
      {!shown ? (
        <Button title="Show the seller's number (recorded)" variant="secondary" onPress={reveal} loading={busy} />
      ) : (
        <Text style={styles.number}>{number ?? 'The seller has not given a number.'}</Text>
      )}
      <View style={styles.chips}>{CHECK_METHODS.map((m) => <Chip key={m.key} label={m.label} selected={method === m.key} onPress={() => setMethod(m.key)} />)}</View>
      <View style={styles.chips}>{CHECK_OUTCOMES.map((o) => <Chip key={o.key} label={o.label} selected={outcome === o.key} onPress={() => setOutcome(o.key)} />)}</View>
      <Field label="What was said (optional)" value={text} onChangeText={setText} maxLength={300} />
      <Button title="Save this check" variant="secondary" onPress={save} loading={busy} />
    </View>
  );
}

const styles = StyleSheet.create({
  card: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.lg, gap: spacing.sm },
  photo: { width: 160, height: 160, borderRadius: radius.sm, backgroundColor: colors.primarySoft },
  title: { fontSize: 17, fontWeight: '600', color: colors.text },
  price: { fontSize: 16, fontWeight: '700', color: colors.text },
  meta: { fontSize: 14, color: colors.muted },
  small: { fontSize: 13, color: colors.muted },
  reply: { fontSize: 14, color: colors.text },
  number: { fontSize: 17, fontWeight: '700', color: colors.text },
  box: { gap: spacing.sm, padding: spacing.md, borderRadius: radius.sm, backgroundColor: colors.background, borderWidth: 1, borderColor: colors.border },
  boxTitle: { fontSize: 14, fontWeight: '700', color: colors.text },
  chips: { flexDirection: 'row', flexWrap: 'wrap', gap: spacing.sm },
  checkRow: { flexDirection: 'row', alignItems: 'center', gap: spacing.sm, paddingVertical: 4 },
  tick: { width: 24, height: 24, borderRadius: 6, borderWidth: 2, borderColor: colors.border, alignItems: 'center', justifyContent: 'center' },
  tickOn: { backgroundColor: colors.primary, borderColor: colors.primary },
  tickText: { color: '#fff', fontWeight: '800' },
  checkText: { flex: 1, fontSize: 14, color: colors.text },
});
