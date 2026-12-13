-- Chat alerts: no limit. Every message gets its own push, even several in a row. (0 = never fold messages together.)
-- Staff can still raise it in platform settings: notifications.message_push_gap_seconds.
insert into public.platform_settings (key, value, note) values
  ('notifications.message_push_gap_seconds', '0', 'A second chat push for the same chat within this many seconds of an unread one is folded into it. 0 = push every message (no limit).')
on conflict (key) do update set value = '0', note = excluded.note;
