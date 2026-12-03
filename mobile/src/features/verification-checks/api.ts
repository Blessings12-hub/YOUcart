import type { CheckResult, SubjectType } from '../../domain/verificationChecks';
import { supabase } from '../../lib/supabase';

export type ContactNumber = { role: string; number: string | null };
export type CallRecord = { id: string; role: string; number: string; outcome: string; notes: string; officer: string; at: string };
export type ContactOverview = { numbers: ContactNumber[]; preferred: string | null; email: string | null; history: CallRecord[] };
export type ChecklistItem = { check: string; result: CheckResult; notes: string | null; at: string | null };

async function call<T>(name: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.rpc(name, args);
  if (error) throw error;
  return data as T;
}

// Opening the numbers is written to the audit trail by the database.
export const fetchContactOverview = (type: SubjectType, id: string) =>
  call<ContactOverview>('verification_contact_overview', { p_subject_type: type, p_subject_id: id });

export const recordCall = (type: SubjectType, id: string, role: string, outcome: string, notes: string) =>
  call<void>('verification_record_contact', { p_subject_type: type, p_subject_id: id, p_role: role, p_outcome: outcome, p_notes: notes });

export const fetchChecklist = (type: SubjectType, id: string) =>
  call<ChecklistItem[]>('verification_checklist', { p_subject_type: type, p_subject_id: id });

export const recordCheck = (type: SubjectType, id: string, check: string, result: string, notes: string) =>
  type === 'seller_application'
    ? call<void>('seller_application_record_check', { p_id: id, p_check: check, p_result: result, p_notes: notes })
    : call<void>('business_application_record_check', { p_id: id, p_check: check, p_result: result, p_notes: notes });
