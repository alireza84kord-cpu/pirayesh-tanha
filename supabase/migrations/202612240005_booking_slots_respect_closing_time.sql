-- Ensure a service always finishes before the shop closes.
create or replace function public.available_booking_slots(p_day date,p_service_id uuid)
returns table(slot_start timestamptz,slot_end timestamptz)
language sql stable security definer set search_path=''
as $$
 with svc as (select duration_minutes from public.services where id=p_service_id and is_active),
 local_slots as (
  select t as local_start,svc.duration_minutes from svc cross join generate_series(p_day::timestamp + interval '9 hours',p_day::timestamp + interval '12 hours 45 minutes',interval '15 minutes') t
  union all
  select t as local_start,svc.duration_minutes from svc cross join generate_series(p_day::timestamp + interval '15 hours',p_day::timestamp + interval '21 hours 45 minutes',interval '15 minutes') t
 ), slots as (
  select local_start at time zone 'Asia/Tehran' as s,duration_minutes,local_start from local_slots
 )
 select s,s+make_interval(mins=>duration_minutes)
 from slots
 where p_day >= (now() at time zone 'Asia/Tehran')::date
 and s > now() + interval '60 minutes'
 and ((local_start < p_day::timestamp + interval '13 hours' and local_start+make_interval(mins=>duration_minutes)<=p_day::timestamp+interval '13 hours')
   or (local_start >= p_day::timestamp+interval '15 hours' and local_start+make_interval(mins=>duration_minutes)<=p_day::timestamp+interval '22 hours'))
 and not exists(select 1 from public.bookings b where b.status in ('pending','confirmed') and tstzrange(b.start_at,b.end_at,'[)') && tstzrange(s,s+make_interval(mins=>duration_minutes),'[)'))
 and not exists(select 1 from public.blocked_slots b where tstzrange(b.starts_at,b.ends_at,'[)') && tstzrange(s,s+make_interval(mins=>duration_minutes),'[)'))
 order by s
$$;
revoke all on function public.available_booking_slots(date,uuid) from public,anon;
grant execute on function public.available_booking_slots(date,uuid) to authenticated;
