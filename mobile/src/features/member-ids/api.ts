import { parseMemberIds, type MemberId, type MemberKind } from '../../domain/memberId';
import { supabase } from '../../lib/supabase';

// Your own ID numbers: account, staff, seller and your businesses.
export async function fetchMyMemberIds(): Promise<MemberId[]> {
  const { data, error } = await supabase.rpc('my_member_ids');
  if (error) throw error;
  return parseMemberIds(data);
}

// A seller's or business's number, shown on their public page. Null when there is none yet.
export async function fetchPublicCode(kind: Extract<MemberKind, 'seller' | 'business'>, subject: string): Promise<string | null> {
  const { data, error } = await supabase.rpc('public_member_code', { p_kind: kind, p_subject: subject });
  if (error) throw error;
  return typeof data === 'string' ? data : null;
}

// For staff who handle people: every number that belongs to one account.
export async function fetchStaffMemberCodes(userId: string): Promise<MemberId[]> {
  const { data, error } = await supabase.rpc('staff_member_codes', { p_user: userId });
  if (error) throw error;
  return parseMemberIds(data);
}
