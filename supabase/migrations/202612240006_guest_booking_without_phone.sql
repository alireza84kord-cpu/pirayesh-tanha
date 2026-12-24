-- Guest booking: customers do not need a phone number or account.
alter table public.bookings alter column customer_id drop not null;
alter table public.bookings alter column customer_phone set default '';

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
revoke all on function public.available_booking_slots(date,uuid) from public;
grant execute on function public.available_booking_slots(date,uuid) to anon,authenticated;

create or replace function public.create_public_booking(p_customer_name text,p_customer_phone text,p_service_id uuid,p_start_at timestamptz,p_note text default '')
returns uuid
language plpgsql
security definer
set search_path=''
as $fn$
declare v_service public.services%rowtype; v_end timestamptz; v_id uuid; v_phone text;
begin
 if p_customer_name is null or length(trim(p_customer_name))<2 or length(p_customer_name)>100 then
  raise exception 'نام معتبر وارد کنید';
 end if;
 v_phone:=regexp_replace(coalesce(p_customer_phone,''),'[[:space:]()-]','','g');
 if v_phone !~ '^\+?[0-9]{8,15}$' then raise exception 'شماره موبایل معتبر وارد کنید'; end if;
 if p_note is not null and length(p_note)>500 then raise exception 'توضیحات بیش از حد طولانی است'; end if;
 select * into v_service from public.services where id=p_service_id and is_active=true;
 if not found then raise exception 'خدمت انتخاب‌شده معتبر نیست'; end if;
 v_end:=p_start_at+make_interval(mins=>v_service.duration_minutes);
 if p_start_at is null or p_start_at<=now()+interval '60 minutes' then raise exception 'زمان انتخاب‌شده معتبر یا در دسترس نیست'; end if;
 if not exists(select 1 from public.available_booking_slots((p_start_at at time zone 'Asia/Tehran')::date,p_service_id) a where a.slot_start=p_start_at and a.slot_end=v_end) then
  raise exception 'این ساعت دیگر آزاد نیست؛ لطفاً زمان دیگری انتخاب کنید';
 end if;
 insert into public.bookings(customer_id,customer_name,customer_phone,service_id,service_name,start_at,end_at,total_price,note,status)
 values(null,trim(p_customer_name),v_phone,p_service_id,v_service.name,p_start_at,v_end,v_service.price,coalesce(trim(p_note),''),'pending')
 returning id into v_id;
 return v_id;
end
$fn$;
revoke all on function public.create_public_booking(text,uuid,timestamptz,text) from public,anon,authenticated;
revoke all on function public.create_public_booking(text,text,uuid,timestamptz,text) from public;
grant execute on function public.create_public_booking(text,text,uuid,timestamptz,text) to anon,authenticated;
