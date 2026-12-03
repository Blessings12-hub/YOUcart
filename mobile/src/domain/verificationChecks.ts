// Labels and rules for the officer's call records and independent checks. The database enforces the real rules
// (an application cannot be approved without them); this file only words them for the screen.

export type SubjectType = 'seller_application' | 'business_application';

export const CALL_OUTCOMES = [
  { key: 'call_attempted', label: 'Tried to call' },
  { key: 'call_answered', label: 'Call answered' },
  { key: 'identity_confirmed', label: 'Identity confirmed' },
  { key: 'identity_not_confirmed', label: 'Not confirmed' },
  { key: 'unreachable', label: 'Could not reach' },
  { key: 'belongs_to_another', label: 'Number is someone else' },
  { key: 'follow_up_required', label: 'Follow-up needed' },
] as const;

export const CONTACT_ROLE_LABEL: Record<string, string> = {
  applicant: 'Applicant',
  business: 'Business line',
  representative: 'Representative',
  director_or_owner: 'Director or owner',
};

export const CHECK_LABEL: Record<string, string> = {
  name_matches_id: 'Name matches the ID',
  photo_matches_selfie: 'ID photo matches the selfie',
  id_number_consistent: 'ID number is the same everywhere',
  documents_genuine: 'Documents look genuine',
  address_proof_matches: 'Proof of address matches the address given',
  address_proof_recent: 'Proof of address is recent (no older than 3 months)',
  registry_lookup: 'Company registry lookup',
  tpin_check: 'Tax number check',
  authority_confirmed: 'Representative is authorised',
  address_check: 'Business address check',
  ownership_review: 'Owners and shares reviewed',
  trading_activity: 'Trading activity seen',
  permit_check: 'Permits or licences checked',
  phone_call: 'Phone call',
  video_call: 'Video call',
  other: 'Other check',
};

export function checkLabel(key: string): string {
  return CHECK_LABEL[key] ?? key.replace(/_/g, ' ');
}

export type CheckResult = 'passed' | 'failed' | 'inconclusive' | null;

// Checks an officer still has to pass, in the order shown. A missing or non-passed result is outstanding.
export function outstanding(items: { check: string; result: CheckResult }[], required: readonly string[]): string[] {
  return required.filter((k) => items.find((i) => i.check === k)?.result !== 'passed');
}

export const SELLER_REQUIRED_CHECKS = [
  'name_matches_id', 'photo_matches_selfie', 'id_number_consistent', 'documents_genuine', 'address_proof_matches', 'address_proof_recent',
] as const;

export function businessRequiredChecks(registered: boolean, hasPermits: boolean): string[] {
  if (!registered) return ['address_check', 'trading_activity', 'authority_confirmed'];
  return ['registry_lookup', 'tpin_check', 'authority_confirmed', 'address_check', 'ownership_review', ...(hasPermits ? ['permit_check'] : [])];
}

// The roles an officer must call before approval.
export function requiredCallRoles(type: SubjectType, registered: boolean): string[] {
  if (type === 'seller_application') return ['applicant'];
  return registered ? ['business', 'representative'] : ['representative'];
}
