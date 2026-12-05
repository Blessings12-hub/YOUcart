import { supabase } from '../../lib/supabase';
import { pickOnePhoto, signedUrl, uploadPrivate } from '../trust/api';

async function rpc<T>(fn: string, args: Record<string, unknown> = {}): Promise<T> {
  const { data, error } = await supabase.rpc(fn, args);
  if (error) throw error;
  return data as T;
}

export type Category = { key: string; label: string; hint: string };
export type MyTicket = {
  id: string; ref: string; subject: string; category: string; status: string; updatedAt: string; unreadReply: boolean;
  fromStaff: boolean; kind: string | null; subjectLabel: string | null; replyBy: string | null;
};
export type TicketMessage = { id: string; role: 'customer' | 'staff'; body: string; createdAt: string };
export type TicketDetail = {
  id: string; ref: string; subject: string; status: string; resolutionCode: string | null; resolutionNote: string | null;
  rating: number | null; createdAt: string; kind: string | null; subjectLabel: string | null; replyBy: string | null;
};

export async function fetchCategories(): Promise<Category[]> {
  const { data, error } = await supabase.from('support_categories').select('key, label, hint').order('sort_order');
  if (error) throw error;
  return (data ?? []) as Category[];
}

export async function openTicket(category: string, subject: string, description: string, orderId: string | null): Promise<string> {
  const row = await rpc<{ id: string }>('open_ticket', { p_category: category, p_subject: subject, p_description: description, p_order_id: orderId });
  return row.id;
}

export async function fetchMyTickets(): Promise<MyTicket[]> {
  const rows = await rpc<any[]>('my_tickets', { p_limit: 50 });
  return rows.map((r) => ({
    id: r.id, ref: r.ref, subject: r.subject, category: r.category, status: r.status, updatedAt: r.updated_at, unreadReply: r.unread_reply,
    fromStaff: !!r.from_staff, kind: r.kind ?? null, subjectLabel: r.subject_label ?? null, replyBy: r.reply_by ?? null,
  }));
}

export async function fetchTicket(id: string): Promise<{ ticket: TicketDetail; messages: TicketMessage[]; files: { id: string; path: string }[] }> {
  const [t, m, a] = await Promise.all([
    supabase.from('support_tickets')
      .select('id, ref, subject, status, resolution_code, resolution_note, customer_rating, created_at, kind, subject_label, reply_by').eq('id', id).single(),
    supabase.from('support_messages').select('id, author_role, body, created_at').eq('ticket_id', id).order('created_at'),
    supabase.from('support_attachments').select('id, storage_path').eq('ticket_id', id).order('created_at'),
  ]);
  if (t.error) throw t.error;
  if (m.error) throw m.error;
  if (a.error) throw a.error;
  const d: any = t.data;
  return {
    ticket: { id: d.id, ref: d.ref, subject: d.subject, status: d.status, resolutionCode: d.resolution_code, resolutionNote: d.resolution_note, rating: d.customer_rating, createdAt: d.created_at, kind: d.kind ?? null, subjectLabel: d.subject_label ?? null, replyBy: d.reply_by ?? null },
    messages: (m.data ?? []).map((x: any) => ({ id: x.id, role: x.author_role, body: x.body, createdAt: x.created_at })),
    files: (a.data ?? []).map((x: any) => ({ id: x.id, path: x.storage_path })),
  };
}

export async function replyToTicket(id: string, body: string): Promise<void> {
  await rpc('reply_ticket', { p_ticket: id, p_body: body });
}

// Picks a photo, stores it in the private evidence bucket, then records it on the ticket.
export async function attachPhoto(userId: string, ticketId: string): Promise<boolean> {
  const uri = await pickOnePhoto();
  if (!uri) return false;
  const path = await uploadPrivate('support-evidence', userId, ticketId, uri);
  await rpc('add_ticket_attachment', { p_ticket: ticketId, p_path: path });
  return true;
}

export function evidenceLink(path: string): Promise<string> {
  return signedUrl('support-evidence', path);
}

export async function rateTicket(id: string, rating: number, comment: string): Promise<void> {
  await rpc('rate_ticket', { p_ticket: id, p_rating: rating, p_comment: comment || null });
}

export async function closeMyTicket(id: string): Promise<void> {
  await rpc('customer_close_ticket', { p_ticket: id });
}

// ---- Staff ------------------------------------------------------------------

export type QueueRow = {
  id: string; ref: string; subject: string; category: string; status: string; priority: string; requester: string;
  assignedName: string | null; assignedTo: string | null; dueAt: string; overdue: boolean; updatedAt: string;
};

export async function fetchQueue(status: string | null, view: string, overdueOnly: boolean, search: string): Promise<QueueRow[]> {
  const rows = await rpc<any[]>('support_queue', {
    p_status: status, p_view: view, p_category: null, p_overdue_only: overdueOnly, p_search: search.trim() || null, p_limit: 50, p_offset: 0,
  });
  return rows.map((r) => ({
    id: r.id, ref: r.ref, subject: r.subject, category: r.category, status: r.status, priority: r.priority, requester: r.requester_name,
    assignedName: r.assigned_name, assignedTo: r.assigned_to, dueAt: r.due_at, overdue: r.overdue, updatedAt: r.updated_at,
  }));
}

export async function fetchStaffTicket(id: string): Promise<any> {
  return rpc<any>('support_ticket_detail', { p_ticket: id });
}
export const claimTicket = (id: string) => rpc('support_claim', { p_ticket: id });
export const staffReply = (id: string, body: string, internal: boolean) => rpc('support_reply', { p_ticket: id, p_body: body, p_internal: internal });
export const setTicketStatus = (id: string, status: string) => rpc('support_set_status', { p_ticket: id, p_status: status });
export const escalateTicket = (id: string, reason: string) => rpc('support_escalate', { p_ticket: id, p_reason: reason });
export const resolveTicket = (id: string, code: string, note: string) => rpc('support_resolve', { p_ticket: id, p_code: code, p_note: note });
export const assignTicket = (id: string, userId: string | null) => rpc('support_assign', { p_ticket: id, p_user: userId });

export async function fetchOverview(days = 30): Promise<{ metric: string; value: number | null }[]> {
  const rows = await rpc<any[]>('support_overview', { p_days: days });
  return rows.map((r) => ({ metric: r.metric, value: r.value === null ? null : Number(r.value) }));
}

export type AgentRow = {
  id: string; name: string; resolved: number; firstResponse: number | null; resolution: number | null;
  rating: number | null; openNow: number; overdueNow: number;
};
export async function fetchPerformance(days = 30): Promise<AgentRow[]> {
  const rows = await rpc<any[]>('support_performance', { p_days: days });
  const num = (v: any) => (v === null || v === undefined ? null : Number(v));
  return rows.map((r) => ({
    id: r.agent_id, name: r.agent_name, resolved: r.resolved, firstResponse: num(r.avg_first_response_minutes),
    resolution: num(r.avg_resolution_hours), rating: num(r.avg_rating), openNow: r.open_now, overdueNow: r.overdue_now,
  }));
}

// ---- Complaints about something specific, the AI helper and the support numbers ------------------------------

export type SubjectType = 'listing' | 'seller' | 'business' | 'order';

export async function openTicketAbout(category: string, subject: string, description: string, subjectType: SubjectType, subjectId: string): Promise<string> {
  return rpc<string>('open_ticket_about', {
    p_category: category, p_subject: subject, p_description: description, p_subject_type: subjectType, p_subject_id: subjectId,
  });
}

export type SupportContact = { id: string; label: string; phone: string; hours: string | null };

export async function fetchSupportContacts(): Promise<SupportContact[]> {
  const rows = await rpc<any[]>('support_contacts_list');
  return rows.map((r) => ({ id: r.id, label: r.label, phone: r.phone, hours: r.hours ?? null }));
}

export type AssistantReply = { reply: string; finished: boolean; ai: boolean };

// The helper function answers with a readable error (switched off, too many messages). Show that text, not a code.
export async function askAssistant(messages: { role: 'user' | 'assistant'; content: string }[]): Promise<AssistantReply> {
  const { data, error } = await supabase.functions.invoke('support-assistant', { body: { messages } });
  if (error) {
    let message = 'Sorry, the AI helper is unavailable right now. Please call a support number below or message our team.';
    try {
      const ctx = (error as { context?: Response }).context;
      if (ctx && typeof ctx.json === 'function') {
        const body = await ctx.json();
        if (body?.error) message = String(body.error);
      }
    } catch { /* keep the default text */ }
    throw new Error(message);
  }
  return { reply: String(data?.reply ?? ''), finished: !!data?.finished, ai: !!data?.ai };
}

export async function assistantEnabled(): Promise<boolean> {
  const r = await rpc<{ enabled: boolean }>('assistant_status');
  return !!r?.enabled;
}

// ---- Staff: cases ---------------------------------------------------------------------------------------------

export type CaseRow = {
  id: string; ref: string; subject: string; kind: string | null; subjectType: string; subjectLabel: string | null; status: string;
  fromStaff: boolean; person: string; startedBy: string | null; assignedName: string | null; assignedTo: string | null;
  replyBy: string | null; late: boolean; updatedAt: string;
};

export async function fetchCases(view: string): Promise<CaseRow[]> {
  const rows = await rpc<any[]>('case_queue', { p_view: view, p_limit: 50, p_offset: 0 });
  return rows.map((r) => ({
    id: r.id, ref: r.ref, subject: r.subject, kind: r.kind, subjectType: r.subject_type, subjectLabel: r.subject_label, status: r.status,
    fromStaff: r.from_staff, person: r.person_name, startedBy: r.started_by_name, assignedName: r.assigned_name, assignedTo: r.assigned_to,
    replyBy: r.reply_by, late: r.late, updatedAt: r.updated_at,
  }));
}

export type CaseOverview = { open: number; waitingOnUser: number; unassigned: number; lateFollowups: number };
export async function fetchCaseOverview(): Promise<CaseOverview> {
  const r = await rpc<any>('case_overview');
  return { open: r.open, waitingOnUser: r.waiting_on_user, unassigned: r.unassigned, lateFollowups: r.late_followups };
}

export type CaseMessage = { id: string; role: 'customer' | 'staff'; author: string; body: string; internal: boolean; at: string };
export type CaseDetail = {
  ticket: {
    id: string; ref: string; subject: string; kind: string | null; status: string; subjectType: string; subjectId: string; subjectLabel: string | null;
    fromStaff: boolean; startedBy: string | null; assignedTo: string | null; assignedName: string | null; replyBy: string | null;
    resolutionCode: string | null; resolutionNote: string | null; relatedTicket: string | null;
  };
  person: { id: string; name: string; accountState: string };
  messages: CaseMessage[];
  events: { event: string; actor: string | null; at: string }[];
};

export async function fetchCaseDetail(id: string): Promise<CaseDetail> {
  const r = await rpc<any>('case_detail', { p_ticket: id });
  const t = r.ticket;
  return {
    ticket: {
      id: t.id, ref: t.ref, subject: t.subject, kind: t.kind, status: t.status, subjectType: t.subject_type, subjectId: t.subject_id,
      subjectLabel: t.subject_label, fromStaff: t.from_staff, startedBy: t.started_by, assignedTo: t.assigned_to, assignedName: t.assigned_name,
      replyBy: t.reply_by, resolutionCode: t.resolution_code, resolutionNote: t.resolution_note, relatedTicket: t.related_ticket,
    },
    person: { id: r.person.id, name: r.person.name, accountState: r.person.account_state },
    messages: (r.messages ?? []).map((m: any) => ({ id: m.id, role: m.role, author: m.author, body: m.body, internal: m.internal, at: m.at })),
    events: r.events ?? [],
  };
}

export type CaseTemplate = { kind: string; label: string; body: string; minNote: number };
export async function fetchCaseTemplates(): Promise<CaseTemplate[]> {
  const rows = await rpc<any[]>('case_templates_list');
  return rows.map((r) => ({ kind: r.kind, label: r.label, body: r.body, minNote: r.min_note }));
}

export async function startCase(
  kind: string, subjectType: string, subjectId: string, note: string, recipient: string | null, related: string | null,
): Promise<string> {
  return rpc<string>('case_start', {
    p_kind: kind, p_subject_type: subjectType, p_subject_id: subjectId, p_note: note, p_recipient: recipient, p_related: related, p_reply_days: null,
  });
}
export const claimCase = (id: string) => rpc('case_claim', { p_ticket: id });
export const replyToCase = (id: string, body: string, internal: boolean) => rpc('case_reply', { p_ticket: id, p_body: body, p_internal: internal });
export const closeCase = (id: string, code: string, note: string) => rpc('case_close', { p_ticket: id, p_code: code, p_note: note });

export type CaseAbout = { id: string; ref: string; kind: string | null; status: string; fromStaff: boolean; startedBy: string | null; assignedName: string | null; createdAt: string };
export async function fetchCasesAbout(subjectType: string, subjectId: string): Promise<CaseAbout[]> {
  const rows = await rpc<any[]>('cases_about', { p_subject_type: subjectType, p_subject_id: subjectId });
  return rows.map((r) => ({ id: r.id, ref: r.ref, kind: r.kind, status: r.status, fromStaff: r.from_staff, startedBy: r.started_by_name, assignedName: r.assigned_name, createdAt: r.created_at }));
}

// ---- Staff: support numbers and the helper switch -------------------------------------------------------------

export type StaffContact = SupportContact & { sortOrder: number; active: boolean };
export async function fetchStaffContacts(): Promise<StaffContact[]> {
  const rows = await rpc<any[]>('support_contacts_staff');
  return rows.map((r) => ({ id: r.id, label: r.label, phone: r.phone, hours: r.hours ?? null, sortOrder: r.sort_order, active: r.active }));
}
export const saveContact = (id: string | null, label: string, phone: string, hours: string, sort: number, active: boolean) =>
  rpc<string>('support_contact_save', { p_id: id, p_label: label, p_phone: phone, p_hours: hours, p_sort: sort, p_active: active });
export const deleteContact = (id: string) => rpc('support_contact_delete', { p_id: id });
export const setAssistant = (on: boolean, reason: string) => rpc('assistant_set', { p_on: on, p_reason: reason });
