-- Pirayesh Tanha: isolated single-branch barber business schema.
-- Staff authorization uses server-managed app_metadata.role, never user_metadata.
create extension if not exists pgcrypto;
create type public.booking_status as enum ('pending','confirmed','completed','cancelled','no_show');
create type public.payment_method as enum ('cash','card','online','other');
create type public.transaction_kind as enum ('income','expense','refund');
create table public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 full_name text not null default '',
 phone text unique,
 birth_date date,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table public.services (
 id uuid primary key default gen_random_uuid(),
 name text not null,
 description text not null default '',
 price bigint not null check(price>=0),
 duration_minutes int not null check(duration_minutes between 5 and 600),
 is_active boolean not null default true,
 sort_order int not null default 0,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table public.bookings (
 id uuid primary key default gen_random_uuid(),
 customer_id uuid not null references auth.users(id),
 customer_name text not null,
 customer_phone text not null,
 service_id uuid references public.services(id) on delete set null,
 service_name text not null,
 start_at timestamptz not null,
 end_at timestamptz not null,
 status public.booking_status not null default 'pending',
 total_price bigint not null check(total_price>=0),
 note text not null default '',
 created_by uuid references auth.users(id),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 constraint booking_time_valid check(end_at>start_at)
);
create index bookings_start_idx on public.bookings(start_at);
create index bookings_customer_idx on public.bookings(customer_id,created_at desc);
create table public.customer_notes (
 id uuid primary key default gen_random_uuid(),
 customer_id uuid not null references auth.users(id) on delete cascade,
 staff_id uuid not null references auth.users(id),
 note text not null,
 created_at timestamptz not null default now()
);
create table public.transactions (
 id uuid primary key default gen_random_uuid(),
 kind public.transaction_kind not null,
 amount bigint not null check(amount>0),
 method public.payment_method not null default 'cash',
 booking_id uuid references public.bookings(id) on delete set null,
 customer_id uuid references auth.users(id) on delete set null,
 title text not null,
 description text not null default '',
 occurred_at timestamptz not null default now(),
 created_by uuid references auth.users(id),
 created_at timestamptz not null default now()
);
create table public.notifications (
 id uuid primary key default gen_random_uuid(),
 recipient_id uuid references auth.users(id) on delete cascade,
 title text not null,
 body text not null,
 kind text not null default 'general',
 scheduled_at timestamptz,
 sent_at timestamptz,
 read_at timestamptz,
 created_at timestamptz not null default now()
);
create table public.business_settings (
 key text primary key,
 value jsonb not null default '{}'::jsonb,
 updated_at timestamptz not null default now(),
 updated_by uuid references auth.users(id)
);
create table public.blocked_slots (
 id uuid primary key default gen_random_uuid(),
 starts_at timestamptz not null,
 ends_at timestamptz not null,
 reason text not null default '',
 created_by uuid references auth.users(id),
 created_at timestamptz not null default now(),
 check(ends_at>starts_at)
);
create table public.audit_logs (
 id bigint generated always as identity primary key,
 actor_id uuid references auth.users(id),
 action text not null,
 entity text not null,
 entity_id text,
 details jsonb not null default '{}'::jsonb,
 created_at timestamptz not null default now()
);
create or replace function public.is_staff()
returns boolean language sql stable security invoker
set search_path = ''
as $$
 select coalesce((auth.jwt()->'app_metadata'->>'role') in ('owner','manager','staff'),false)
$$;
create or replace function public.touch_updated_at()
returns trigger language plpgsql set search_path=''
as $$ begin new.updated_at=now(); return new; end $$;
create trigger profiles_touch before update on public.profiles for each row execute function public.touch_updated_at();
create trigger services_touch before update on public.services for each row execute function public.touch_updated_at();
create trigger bookings_touch before update on public.bookings for each row execute function public.touch_updated_at();
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer
set search_path = ''
as $$
begin
 insert into public.profiles(id,phone,full_name)
 values(new.id,new.phone,coalesce(new.raw_user_meta_data->>'full_name',''))
 on conflict(id) do nothing;
 return new;
end;
$$;
revoke all on function public.handle_new_user() from public, anon, authenticated;
create trigger on_auth_user_created after insert on auth.users for each row execute function public.handle_new_user();
alter table public.profiles enable row level security;
alter table public.services enable row level security;
alter table public.bookings enable row level security;
alter table public.customer_notes enable row level security;
alter table public.transactions enable row level security;
alter table public.notifications enable row level security;
alter table public.business_settings enable row level security;
alter table public.blocked_slots enable row level security;
alter table public.audit_logs enable row level security;
create policy "profiles read self or staff" on public.profiles for select to authenticated using(id=(select auth.uid()) or (select public.is_staff()));
create policy "profiles update self or staff" on public.profiles for update to authenticated using(id=(select auth.uid()) or (select public.is_staff())) with check(id=(select auth.uid()) or (select public.is_staff()));
create policy "services public active read" on public.services for select to anon,authenticated using(is_active or (select public.is_staff()));
create policy "services staff manage" on public.services for all to authenticated using((select public.is_staff())) with check((select public.is_staff()));
create policy "bookings customer read own or staff" on public.bookings for select to authenticated using(customer_id=(select auth.uid()) or (select public.is_staff()));
create policy "bookings customer create own" on public.bookings for insert to authenticated with check(customer_id=(select auth.uid()));
create policy "bookings staff update" on public.bookings for update to authenticated using((select public.is_staff())) with check((select public.is_staff()));
create policy "bookings staff delete" on public.bookings for delete to authenticated using((select public.is_staff()));
create policy "notes staff only" on public.customer_notes for all to authenticated using((select public.is_staff())) with check((select public.is_staff()));
create policy "transactions staff only" on public.transactions for all to authenticated using((select public.is_staff())) with check((select public.is_staff()));
create policy "notifications recipient or staff read" on public.notifications for select to authenticated using(recipient_id=(select auth.uid()) or (select public.is_staff()));
create policy "notifications recipient mark read" on public.notifications for update to authenticated using(recipient_id=(select auth.uid())) with check(recipient_id=(select auth.uid()));
create policy "notifications staff manage" on public.notifications for all to authenticated using((select public.is_staff())) with check((select public.is_staff()));
create policy "settings public read" on public.business_settings for select to anon,authenticated using(key in ('public_profile','opening_hours','booking_rules'));
create policy "settings staff manage" on public.business_settings for all to authenticated using((select public.is_staff())) with check((select public.is_staff()));
create policy "blocked slots staff only" on public.blocked_slots for all to authenticated using((select public.is_staff())) with check((select public.is_staff()));
create policy "audit staff read" on public.audit_logs for select to authenticated using((select public.is_staff()));
create policy "audit staff insert" on public.audit_logs for insert to authenticated with check((select public.is_staff()));
grant usage on schema public to anon,authenticated;
grant select on public.services,public.business_settings to anon,authenticated;
grant select,insert,update on public.profiles to authenticated;
grant select,insert,update,delete on public.services to authenticated;
grant select,insert,update,delete on public.bookings to authenticated;
grant select,insert,update,delete on public.customer_notes,public.transactions,public.notifications,public.blocked_slots,public.audit_logs to authenticated;
grant select on public.notifications to authenticated;
