-- Integrity hardening: protect customer-created bookings and prevent double booking.
create extension if not exists btree_gist;
alter table public.bookings
 add constraint bookings_no_overlap
 exclude using gist (tstzrange(start_at,end_at,'[)') with &&)
 where (status in ('pending','confirmed'));
create or replace function public.validate_booking_write()
returns trigger language plpgsql security invoker
set search_path = ''
as $$
declare svc public.services%rowtype;
begin
 if not (select public.is_staff()) then
   if tg_op='INSERT' then
     if new.customer_id is distinct from (select auth.uid()) then
       raise exception 'booking_customer_mismatch' using errcode='42501';
     end if;
     new.status := 'pending';
   elsif tg_op='UPDATE' then
     raise exception 'customers_cannot_edit_bookings' using errcode='42501';
   end if;
 end if;
 if new.end_at <= new.start_at then
   raise exception 'invalid_booking_time' using errcode='23514';
 end if;
 if new.service_id is not null then
   select * into svc from public.services where id=new.service_id;
   if not found or (not svc.is_active and not (select public.is_staff())) then
     raise exception 'service_unavailable' using errcode='23514';
   end if;
   if not (select public.is_staff()) then
     new.total_price := svc.price;
     new.service_name := svc.name;
     new.end_at := new.start_at + make_interval(mins => svc.duration_minutes);
     select phone into new.customer_phone from public.profiles where id=new.customer_id;
     select coalesce(nullif(full_name,''),new.customer_name) into new.customer_name from public.profiles where id=new.customer_id;
   end if;
 end if;
 if exists(select 1 from public.blocked_slots bs where tstzrange(bs.starts_at,bs.ends_at,'[)') && tstzrange(new.start_at,new.end_at,'[)')) then
   raise exception 'booking_overlaps_blocked_slot' using errcode='23P01';
 end if;
 return new;
end;
$$;
create trigger bookings_validate before insert or update on public.bookings
 for each row execute function public.validate_booking_write();
