import { supabase } from '../../lib/supabase';

// Staff reports from migration 0085. Each call is refused by the database unless the person has the right staff role,
// so the page asks for each one separately and simply leaves out what is not allowed.
export type DailySummary = Record<string, number | string>;
export type SignInSignal = { userId: string; name: string; sessions: number; addresses: number; lastSignIn: string; signal: string };
export type StaffActivity = { staffId: string; name: string; listingDecisions: number; ticketReplies: number; auditActions: number; lastActive: string | null };
export type SellerPerformance = { sellerId: string; name: string; orders: number; completed: number; cancelled: number; cancelRate: number | null; disputes: number; rating: number | null; reviews: number };

export const DAILY_LABELS: [string, string][] = [
  ['new_accounts', 'New accounts'], ['new_listings', 'New listings'], ['listings_waiting_review', 'Listings waiting for review'],
  ['orders_placed', 'Orders placed'], ['orders_completed', 'Orders completed'], ['orders_cancelled', 'Orders cancelled or declined'],
  ['reports_opened', 'Reports opened'], ['reports_waiting', 'Reports waiting'], ['disputes_opened', 'Disputes opened'], ['disputes_open', 'Disputes still open'],
  ['appeals_waiting', 'Appeals waiting'], ['tickets_opened', 'Help tickets opened'], ['tickets_waiting_for_staff', 'Tickets waiting for staff'],
  ['tickets_resolved', 'Tickets resolved'], ['risk_flags_new', 'New risk flags'],
  ['payments_succeeded_zmw', 'Payments received (K)'], ['payments_needing_review', 'Payments needing review'],
  ['commission_charged_zmw', 'Commission charged (K)'], ['fees_unpaid_zmw', 'Fees still unpaid (K)'],
];

async function call<T>(fn: string, args: Record<string, unknown>): Promise<T | null> {
  const { data, error } = await supabase.rpc(fn, args);
  if (error) return null; // not allowed for this role, or a temporary problem: the page just leaves the section out
  return data as T;
}

export const fetchDailySummary = (date?: string) => call<DailySummary>('daily_operations_summary', { p_date: date ?? null });

export async function fetchSignInSignals(days = 1): Promise<SignInSignal[] | null> {
  const rows = await call<{ user_id: string; display_name: string | null; sessions: number; distinct_ips: number; last_sign_in: string; signal: string }[]>('security_signals', { p_days: days });
  return rows ? rows.map((r) => ({ userId: r.user_id, name: r.display_name ?? 'Unnamed', sessions: r.sessions, addresses: r.distinct_ips, lastSignIn: r.last_sign_in, signal: r.signal })) : null;
}

export async function fetchStaffActivity(days = 7): Promise<StaffActivity[] | null> {
  const rows = await call<{ staff_id: string; display_name: string | null; listing_decisions: number; ticket_replies: number; audit_actions: number; last_active: string | null }[]>('staff_activity_report', { p_days: days });
  return rows ? rows.map((r) => ({ staffId: r.staff_id, name: r.display_name ?? 'Unnamed', listingDecisions: r.listing_decisions, ticketReplies: r.ticket_replies, auditActions: r.audit_actions, lastActive: r.last_active })) : null;
}

export async function fetchSellerPerformance(days = 90): Promise<SellerPerformance[] | null> {
  const rows = await call<{ seller_id: string; seller_name: string | null; orders: number; completed: number; cancelled: number; cancel_rate: number | string | null; disputes: number; average_rating: number | string | null; review_count: number }[]>('seller_performance', { p_days: days, p_limit: 30 });
  return rows ? rows.map((r) => ({ sellerId: r.seller_id, name: r.seller_name ?? 'Unnamed', orders: r.orders, completed: r.completed, cancelled: r.cancelled, cancelRate: r.cancel_rate == null ? null : Number(r.cancel_rate), disputes: r.disputes, rating: r.average_rating == null ? null : Number(r.average_rating), reviews: r.review_count })) : null;
}
