-- Customers need blocked time ranges to build an accurate availability calendar.
-- This exposes only the time-block table; no customer or staff profile data.
create policy "authenticated customers read blocked times"
on public.blocked_slots for select to authenticated using (true);
