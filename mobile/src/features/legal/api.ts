import { parseSections, sortLegal, type LegalDoc, type LegalType } from '../../domain/legal';
import { supabase } from '../../lib/supabase';

export type LegalListItem = { docType: LegalType; version: number; title: string; summary: string; effectiveFrom: string };
export type LegalVersion = { version: number; effectiveFrom: string; changeNote: string | null; isCurrent: boolean };
export type LegalPending = { docType: LegalType; version: number; title: string; summary: string; changeNote: string | null };

export async function fetchLegalList(): Promise<LegalListItem[]> {
  const { data, error } = await supabase.rpc('legal_documents_current');
  if (error) throw error;
  return sortLegal(((data ?? []) as { doc_type: LegalType; version: number; title: string; summary: string; effective_from: string }[]).map((r) => ({
    docType: r.doc_type, version: r.version, title: r.title, summary: r.summary, effectiveFrom: r.effective_from,
  })));
}

export async function fetchLegalDoc(type: LegalType, version?: number): Promise<LegalDoc | null> {
  const { data, error } = await supabase.rpc('legal_document', { p_type: type, p_version: version ?? null });
  if (error) throw error;
  if (!data) return null;
  const d = data as Record<string, unknown>;
  return {
    docType: d.doc_type as LegalType,
    version: Number(d.version),
    title: String(d.title),
    summary: String(d.summary),
    effectiveFrom: String(d.effective_from),
    isCurrent: d.is_current === true,
    changeNote: (d.change_note as string | null) ?? null,
    body: parseSections(d.body),
  };
}

export async function fetchLegalVersions(type: LegalType): Promise<LegalVersion[]> {
  const { data, error } = await supabase.rpc('legal_document_versions', { p_type: type });
  if (error) throw error;
  return ((data ?? []) as { version: number; effective_from: string; change_note: string | null; is_current: boolean }[]).map((r) => ({
    version: r.version, effectiveFrom: r.effective_from, changeNote: r.change_note, isCurrent: r.is_current,
  }));
}

export async function fetchLegalPending(): Promise<LegalPending[]> {
  const { data, error } = await supabase.rpc('legal_pending');
  if (error) throw error;
  return ((data ?? []) as { doc_type: LegalType; version: number; title: string; summary: string; change_note: string | null }[]).map((r) => ({
    docType: r.doc_type, version: r.version, title: r.title, summary: r.summary, changeNote: r.change_note,
  }));
}

export type AcceptContext = 'sign_up' | 'sign_in' | 'seller_application' | 'business_application' | 'update';

export async function acceptLegal(type: LegalType, version: number, context: AcceptContext, subjectId?: string): Promise<void> {
  const { error } = await supabase.rpc('legal_accept', { p_type: type, p_version: version, p_context: context, p_subject: subjectId ?? null });
  if (error) throw error;
}

export async function fetchMarketingConsent(): Promise<boolean> {
  const { data, error } = await supabase.rpc('marketing_consent_get');
  if (error) throw error;
  return data === true;
}

export async function setMarketingConsent(granted: boolean): Promise<void> {
  const { error } = await supabase.rpc('marketing_consent_set', { p_granted: granted });
  if (error) throw error;
}

export type MyAcceptance = { docType: LegalType; version: number; context: string; acceptedAt: string; subjectId: string | null };
export async function fetchMyAcceptances(): Promise<MyAcceptance[]> {
  const { data, error } = await supabase.rpc('legal_my_acceptances');
  if (error) throw error;
  return ((data ?? []) as { doc_type: LegalType; version: number; context: string; accepted_at: string; subject_id: string | null }[]).map((r) => ({
    docType: r.doc_type, version: r.version, context: r.context, acceptedAt: r.accepted_at, subjectId: r.subject_id,
  }));
}
