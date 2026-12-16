import { supabase } from '../../lib/supabase';

// The guided steps (migration 0096). The database gives staff every question and works out the result itself.
// A failed call throws, and the screen shows a readable message with a way to try again.

export type GuidedSubject = 'seller_application' | 'business_application' | 'listing';
export type QuestionKind = 'yes_no' | 'choice' | 'text' | 'number' | 'date' | 'category';

export type GuidedQuestion = {
  key: string;
  short: string;
  position: number;
  prompt: string;
  help: string | null;
  kind: QuestionKind;
  choices: { value: string; label: string }[] | null;
  needs_doc: string[];
  answered: boolean;
};

export type GuidedSession = {
  session: string;
  script: string;
  title: string;
  intro: string;
  min_seconds: number;
  started_at: string;
  stopped?: boolean;
  questions: GuidedQuestion[];
};

export type StepOutcome = 'passed' | 'failed' | 'inconclusive' | 'not_reached';
export type GuidedResult = { outcome: StepOutcome; computed: string; conflict: boolean; reasons: string[]; suggested_reason: string | null };

export type StepStatus = {
  script: string;
  title: string;
  role: string | null;
  status: 'not_done' | StepOutcome;
  open_session: string | null;
  by_me: boolean;
  at: string | null;
  reasons: string[] | null;
  suggested_reason: string | null;
  conflict: boolean;
};

export type RequestOption = { key: string; text: string; kinds: string[] };

export type ConflictRow = {
  id: string; title: string; subject_type: GuidedSubject; subject_id: string; officer: string; at: string;
  outcome: string; claimed: string | null; conflict: boolean; reasons: string[];
};

async function rpc<T>(name: string, args?: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.rpc(name, args);
  if (error) {
    console.error(`[guided] ${name} failed`, error);
    throw error;
  }
  return data as T;
}

export const startStep = (script: string, subject: string) => rpc<GuidedSession>('verification_session_start', { p_script: script, p_subject: subject });
export const getStep = (session: string) => rpc<GuidedSession>('verification_session_get', { p_session: session });
export const answerStep = (session: string, key: string, answer: string) =>
  rpc<{ next: string | null; stopped: boolean }>('verification_session_answer', { p_session: session, p_key: key, p_answer: answer });
export const finishStep = (session: string, claim: 'passed' | 'failed' | 'inconclusive') =>
  rpc<GuidedResult>('verification_session_finish', { p_session: session, p_claim: claim });
export const stepOverview = async (type: GuidedSubject, subject: string): Promise<StepStatus[]> => {
  const rows = await rpc<StepStatus[] | null>('verification_guided_overview', { p_subject_type: type, p_subject: subject });
  return Array.isArray(rows) ? rows : [];
};
export const requestOptions = async (type: 'seller_application' | 'business_application'): Promise<RequestOption[]> => {
  const rows = await rpc<RequestOption[] | null>('verification_request_options', { p_subject_type: type });
  return Array.isArray(rows) ? rows : [];
};
export const fetchConflicts = async (): Promise<ConflictRow[]> => {
  const rows = await rpc<ConflictRow[] | null>('verification_conflicts', { p_limit: 50 });
  return Array.isArray(rows) ? rows : [];
};
