-- 0076: when a moderator opens a reported conversation, a message that was deleted for everyone shows its original
-- text (kept in deleted_message_archive) and still carries its deleted_at time, so the screen can label it.
-- Opening the conversation is still written to the audit log, as before.
create or replace function public.staff_read_reported_conversation(p_report_id uuid)
returns setof public.messages
language plpgsql security definer set search_path = ''
as $$
declare
  r public.reports;
  conv uuid;
begin
  if not public.has_staff_role('moderator') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;

  select * into r from public.reports where id = p_report_id and target_type = 'message';
  if not found then
    raise exception 'That report is not about a message.' using errcode = 'no_data_found';
  end if;

  select conversation_id into conv from public.messages where id = r.target_id;
  if conv is null then
    raise exception 'Message not found.' using errcode = 'no_data_found';
  end if;

  perform public.write_audit('conversation.read_for_report', 'conversation', conv::text,
    jsonb_build_object('report_id', p_report_id));

  return query
    select m.id, m.conversation_id, m.sender_id, coalesce(a.body, m.body), m.read_at, m.created_at,
           m.delivered_at, m.deleted_at, m.deleted_by, m.reacted_at
      from public.messages m
      left join public.deleted_message_archive a on a.message_id = m.id
     where m.conversation_id = conv
     order by m.created_at;
end;
$$;
