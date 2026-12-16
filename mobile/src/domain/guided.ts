// Words and small rules for the guided steps. The database decides every result; this only words things for the screen.

import type { GuidedQuestion, StepOutcome } from '../features/guided/api';

export const OUTCOME_LABEL: Record<string, string> = {
  not_done: 'Not done',
  passed: 'Passed',
  failed: 'Failed',
  inconclusive: 'Not conclusive',
  not_reached: 'Person not reached',
};

export const CLAIM_CHOICES = [
  { key: 'passed', label: 'I think it passed' },
  { key: 'inconclusive', label: 'Not sure' },
  { key: 'failed', label: 'I think it failed' },
] as const;

const DOC_NAME: Record<string, string> = {
  id_front: 'ID (front)', passport_page: 'passport page', selfie_with_id: 'selfie with ID', proof_of_address: 'proof of address',
  pacra_certificate: 'PACRA certificate', tpin_certificate: 'TPIN certificate', authority_letter: 'authority letter',
  director_id: 'director ID', premises_evidence: 'premises photos', permit: 'permit', ownership_evidence: 'ownership documents',
};

// "Open the ID (front) or passport page first." Empty when no document is needed.
export function documentHint(q: GuidedQuestion): string {
  if (!q.needs_doc || q.needs_doc.length === 0) return '';
  return `Open the ${q.needs_doc.map((k) => DOC_NAME[k] ?? k.replace(/_/g, ' ')).join(' or ')} first. Opening it is recorded.`;
}

// The first question still to ask, or null when every question has been answered.
export function nextQuestion(questions: GuidedQuestion[]): GuidedQuestion | null {
  return questions.find((q) => !q.answered) ?? null;
}

// Whether the answer typed so far has the right shape for the question (the database checks again).
export function answerProblem(q: GuidedQuestion, value: string): string {
  const v = value.trim();
  if (v === '') return 'Enter the answer first.';
  if (q.kind === 'number' && !/^[0-9]{1,7}(\.[0-9]{1,2})?$/.test(v)) return 'Type a number, for example 25.';
  if (q.kind === 'date' && !/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(v)) return 'Type the date as year-month-day, for example 2026-11-03.';
  if (q.kind === 'text' && v.length < 2) return 'Type at least two letters.';
  if ((q.kind === 'yes_no') && v !== 'yes' && v !== 'no') return 'Choose Yes or No.';
  if ((q.kind === 'choice' || q.kind === 'category') && !(q.choices ?? []).some((c) => c.value === v)) return 'Choose one of the answers.';
  return '';
}

export function stepBlocksStart(status: { status: string; by_me: boolean }): string {
  if ((status.status === 'failed' || status.status === 'inconclusive') && status.by_me) {
    return 'A different officer must repeat this step if it did not pass.';
  }
  return '';
}

export const isPassed = (s: StepOutcome | 'not_done' | undefined) => s === 'passed';
