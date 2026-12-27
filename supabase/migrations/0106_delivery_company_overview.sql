-- 0106: the delivery administrator's company list now shows who manages each company and how busy it is,
-- so the screen can say what is going on. Same name and arguments as before; only more fields come back.
create or replace function public.delivery_company_list(p_status text default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.is_delivery_admin() then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'phone', c.phone, 'email', c.email, 'status', c.status,
            'status_note', c.status_note, 'created_at', c.created_at,
            'managers', coalesce((select jsonb_agg(jsonb_build_object('user_id', m.user_id, 'name', p.display_name) order by m.created_at)
                                    from public.delivery_company_members m join public.profiles p on p.id = m.user_id where m.company_id = c.id), '[]'),
            'drivers_approved', (select count(*) from public.delivery_company_drivers d where d.company_id = c.id and d.status = 'approved'),
            'drivers_waiting', (select count(*) from public.delivery_company_drivers d where d.company_id = c.id and d.status = 'pending'),
            'jobs_open', (select count(*) from public.delivery_jobs j where j.company_id = c.id and j.status in ('claimed', 'offered', 'accepted', 'collected', 'in_transit'))
          ) order by c.created_at desc)
    from (select * from public.delivery_companies where p_status is null or status = p_status order by created_at desc limit 200) c), '[]');
end;
$$;
