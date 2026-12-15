import {
  toBuyerQuote, toCampaigns, toFlags, toMyFees, toMyPlans, toPlans, toSellerQuote, toSwitchRows, toTrackView,
  type BuyerQuote, type Campaign, type FeatureFlags, type FeatureKey, type MyFees, type MyPlan, type Plan, type SellerQuote, type SwitchRow, type TrackView,
} from '../../domain/switches';
import { supabase } from '../../lib/supabase';

// If the phone cannot reach the server, every switch is treated as off.
export async function fetchFlags(): Promise<FeatureFlags> {
  const { data, error } = await supabase.rpc('feature_flags');
  return error ? toFlags(null) : toFlags(data);
}

export async function fetchSwitchRows(): Promise<SwitchRow[]> {
  const { data, error } = await supabase.rpc('feature_switches_status');
  if (error) throw error;
  return toSwitchRows(data);
}

export async function setSwitch(key: SwitchRow['key'], on: boolean, reason: string): Promise<void> {
  const { error } = await supabase.rpc('feature_switch_set', { p_key: key, p_on: on, p_reason: reason.trim() });
  if (error) throw error;
}

export async function setFeeSetting(key: string, value: number, reason: string): Promise<void> {
  const { error } = await supabase.rpc('fee_setting_set', { p_key: key, p_value: value, p_reason: reason.trim() });
  if (error) throw error;
}

export async function fetchFeeSettings(): Promise<Record<string, number>> {
  const { data, error } = await supabase.from('platform_settings').select('key,value').in('key', [
    'fees.commission.percent', 'fees.buyer_service.percent', 'fees.buyer_service.min_zmw', 'fees.buyer_service.max_zmw', 'promotion.price_zmw_7_days',
    'fees.debt_limit.zmw', 'fees.debt_overdue_days',
  ]);
  if (error) throw error;
  const out: Record<string, number> = {};
  for (const r of data ?? []) out[String(r.key)] = Number(r.value);
  return out;
}

export async function fetchPayInstructions(): Promise<string> {
  const { data, error } = await supabase.from('platform_settings').select('value').eq('key', 'fees.pay_instructions').maybeSingle();
  if (error) throw error;
  return typeof data?.value === 'string' ? data.value : '';
}

export async function setPayInstructions(text: string, reason: string): Promise<void> {
  const { error } = await supabase.rpc('fee_pay_instructions_set', { p_text: text, p_reason: reason.trim() });
  if (error) throw error;
}

export async function chargeSeller(code: string, kind: 'verification' | 'storefront', amount: number, note: string): Promise<void> {
  const { error } = await supabase.rpc('finance_ledger_charge', { p_code: code, p_kind: kind, p_amount: amount, p_note: note.trim() });
  if (error) throw error;
}

export async function fetchBuyerQuote(orderId: string): Promise<BuyerQuote | null> {
  const { data, error } = await supabase.rpc('order_fee_quote', { p_order: orderId });
  return error ? null : toBuyerQuote(data);
}

export async function fetchSellerQuote(orderId: string): Promise<SellerQuote | null> {
  const { data, error } = await supabase.rpc('order_fee_quote', { p_order: orderId });
  return error ? null : toSellerQuote(data);
}

export async function fetchMyFees(): Promise<MyFees> {
  const { data, error } = await supabase.rpc('my_fees');
  if (error) throw error;
  return toMyFees(data);
}

export async function fetchTrackView(orderId: string): Promise<TrackView> {
  const { data, error } = await supabase.rpc('delivery_track_view', { p_order: orderId });
  return error ? { enabled: false } : toTrackView(data);
}

export async function pushLocation(deliveryId: string, lat: number, lng: number, accuracy: number | null): Promise<void> {
  const { error } = await supabase.rpc('delivery_track_push', { p_delivery: deliveryId, p_lat: lat, p_lng: lng, p_acc: accuracy });
  if (error) throw error;
}

export async function requestPartnerDelivery(orderId: string, pickup: string): Promise<void> {
  const { error } = await supabase.rpc('delivery_partner_request', { p_order: orderId, p_pickup: pickup });
  if (error) throw error;
}

// Campaigns
export async function fetchMyCampaigns(): Promise<Campaign[]> {
  const { data, error } = await supabase.rpc('ad_campaign_my');
  if (error) throw error;
  return toCampaigns(data);
}
export async function requestCampaign(businessId: string | null, title: string, brief: string, days: number): Promise<void> {
  const { error } = await supabase.rpc('ad_campaign_request', { p_business: businessId, p_title: title.trim(), p_brief: brief.trim(), p_days: days });
  if (error) throw error;
}
export async function answerQuote(id: string, accept: boolean): Promise<void> {
  const { error } = await supabase.rpc('ad_campaign_accept', { p_campaign: id, p_accept: accept });
  if (error) throw error;
}
export async function cancelCampaign(id: string): Promise<void> {
  const { error } = await supabase.rpc('ad_campaign_cancel', { p_campaign: id });
  if (error) throw error;
}
export async function fetchCampaignQueue(): Promise<(Campaign & { name: string })[]> {
  const { data, error } = await supabase.rpc('ad_campaign_queue');
  if (error) throw error;
  const rows = toCampaigns(data);
  const raw = (data ?? []) as { name?: string }[];
  return rows.map((r, i) => ({ ...r, name: String(raw[i]?.name ?? '') }));
}
export async function campaignStep(id: string, step: 'quote' | 'reject' | 'activate' | 'finish', price: number | null, text: string): Promise<void> {
  const { error } = await supabase.rpc('ad_campaign_staff_step', { p_campaign: id, p_step: step, p_price: price, p_text: text.trim() || null });
  if (error) throw error;
}

// Plans
export async function fetchPlans(): Promise<Plan[]> {
  const { data, error } = await supabase.rpc('seller_plans_list');
  if (error) throw error;
  return toPlans(data);
}
export async function fetchMyPlans(): Promise<MyPlan[]> {
  const { data, error } = await supabase.rpc('seller_plan_my');
  if (error) throw error;
  return toMyPlans(data);
}
export async function requestPlan(code: string, months: number): Promise<void> {
  const { error } = await supabase.rpc('seller_plan_request', { p_code: code, p_months: months, p_business: null });
  if (error) throw error;
}
export async function cancelPlan(id: string): Promise<void> {
  const { error } = await supabase.rpc('seller_plan_cancel', { p_id: id });
  if (error) throw error;
}
export async function fetchPlanQueue(): Promise<{ id: string; name: string; plan: string; months: number; price: number }[]> {
  const { data, error } = await supabase.rpc('seller_plan_queue');
  if (error) throw error;
  return ((data ?? []) as Record<string, unknown>[]).map((r) => ({ id: String(r.id), name: String(r.name), plan: String(r.plan), months: Number(r.months), price: Number(r.price_zmw) }));
}
export async function decidePlan(id: string, approve: boolean, text: string): Promise<void> {
  const { error } = await supabase.rpc('seller_plan_decide', { p_id: id, p_approve: approve, p_text: text.trim() });
  if (error) throw error;
}

// Finance ledger
export type LedgerRow = { id: string; kind: string; name: string; amount: number; status: string };
export async function fetchLedgerOpen(): Promise<LedgerRow[]> {
  const { data, error } = await supabase.rpc('finance_ledger_list', { p_status: 'accrued', p_kind: null, p_limit: 100 });
  if (error) throw error;
  return ((data ?? []) as Record<string, unknown>[]).map((r) => ({ id: String(r.id), kind: String(r.kind), name: String(r.name), amount: Number(r.amount_zmw), status: String(r.status) }));
}
export async function settleLedger(id: string, status: 'collected' | 'waived' | 'voided', reference: string, note: string): Promise<void> {
  const { error } = await supabase.rpc('finance_ledger_settle', { p_entry: id, p_status: status, p_reference: reference.trim() || null, p_note: note.trim() || null });
  if (error) throw error;
}
export async function fetchLedgerSummary(): Promise<{ kind: string; status: string; count: number; total: number }[]> {
  const { data, error } = await supabase.rpc('finance_ledger_summary', { p_days: 30 });
  if (error) throw error;
  return ((data ?? []) as Record<string, unknown>[]).map((r) => ({ kind: String(r.kind), status: String(r.status), count: Number(r.count), total: Number(r.total_zmw) }));
}

export type CategoryRate = { categoryId: number; category: string; percent: number };

export async function fetchCategoryRates(): Promise<CategoryRate[]> {
  const { data, error } = await supabase.rpc('commission_rates_list');
  if (error) throw error;
  return ((data ?? []) as { category_id: number; category: string; percent: number | string }[]).map((r) => ({ categoryId: r.category_id, category: r.category, percent: Number(r.percent) }));
}

// percent null removes the category's own rate, so it pays the flat percent again.
export async function setCategoryRate(categoryId: number, percent: number | null, reason: string): Promise<void> {
  const { error } = await supabase.rpc('commission_rate_set', { p_category: categoryId, p_percent: percent, p_reason: reason.trim() });
  if (error) throw error;
}

export async function fetchCategoryChoices(): Promise<{ id: number; name: string }[]> {
  const { data, error } = await supabase.from('categories').select('id, name').is('parent_id', null).order('name');
  if (error) throw error;
  return (data ?? []) as { id: number; name: string }[];
}
