-- Run once after the earlier Flash Sale setup. Existing product prices stay unchanged.
begin;
alter table public.store_flash_sale add column if not exists fixed_price numeric(12,2) check (fixed_price > 0);
create table if not exists public.store_promotions (
  id integer primary key default 1 check (id = 1),
  coupon jsonb not null default '{}'::jsonb,
  combo jsonb not null default '{}'::jsonb
);
insert into public.store_promotions (id) values (1) on conflict (id) do nothing;
alter table public.store_promotions enable row level security;
revoke all on public.store_promotions from anon, authenticated;
grant select on public.store_promotions to anon, authenticated;
grant update on public.store_promotions to authenticated;
drop policy if exists promotions_public_read on public.store_promotions;
create policy promotions_public_read on public.store_promotions for select to anon, authenticated using (true);
drop policy if exists promotions_owner_update on public.store_promotions;
create policy promotions_owner_update on public.store_promotions for update to authenticated
using (exists (select 1 from public.store_admins a where a.user_id = auth.uid()))
with check (exists (select 1 from public.store_admins a where a.user_id = auth.uid()));
commit;
-- Add privacy-minimal analytics (events only, no account/email/IP in rows) and moderated reviews.
begin;
create table if not exists public.store_events (
 id bigint generated always as identity primary key,
 event_type text not null check (event_type in ('visit','product_view','whatsapp_click')),
 product_id text check (length(product_id) <= 150),
 created_at timestamptz not null default now()
);
alter table public.store_events enable row level security;
revoke all on public.store_events from anon,authenticated;
grant insert(event_type,product_id) on public.store_events to anon,authenticated;
grant usage on sequence public.store_events_id_seq to anon,authenticated;
grant select on public.store_events to authenticated;
drop policy if exists events_public_insert on public.store_events;
create policy events_public_insert on public.store_events for insert to anon,authenticated with check (true);
drop policy if exists events_owner_read on public.store_events;
create policy events_owner_read on public.store_events for select to authenticated using
(exists (select 1 from public.store_admins a where a.user_id=auth.uid()));
create or replace function public.store_event_summary()
returns table(event_type text, product_id text, event_count bigint)
language sql stable security invoker set search_path=public as $$
 select e.event_type,e.product_id,count(*) from public.store_events e
 where e.created_at >= now() - interval '30 days' group by e.event_type,e.product_id;
$$;
revoke all on function public.store_event_summary() from public;
grant execute on function public.store_event_summary() to authenticated;
create table if not exists public.store_reviews (
 id bigint generated always as identity primary key,
 product_id text not null check (length(product_id) <= 150),
 display_name text not null check (length(display_name) between 1 and 50),
 rating integer not null check (rating between 1 and 5),
 body text not null check (length(body) between 1 and 500),
 approved boolean not null default false,
 created_at timestamptz not null default now()
);
alter table public.store_reviews enable row level security;
revoke all on public.store_reviews from anon,authenticated;
grant select on public.store_reviews to anon,authenticated;
grant insert(product_id,display_name,rating,body) on public.store_reviews to anon,authenticated;
grant usage on sequence public.store_reviews_id_seq to anon,authenticated;
grant update(approved) on public.store_reviews to authenticated;
drop policy if exists reviews_public_read on public.store_reviews;
create policy reviews_public_read on public.store_reviews for select to anon,authenticated using (approved);
drop policy if exists reviews_owner_read on public.store_reviews;
create policy reviews_owner_read on public.store_reviews for select to authenticated using
(exists (select 1 from public.store_admins a where a.user_id=auth.uid()));
drop policy if exists reviews_public_submit on public.store_reviews;
create policy reviews_public_submit on public.store_reviews for insert to anon,authenticated with check
(not approved and exists (select 1 from public.products p where p.id::text=store_reviews.product_id));
drop policy if exists reviews_owner_update on public.store_reviews;
create policy reviews_owner_update on public.store_reviews for update to authenticated using
(exists (select 1 from public.store_admins a where a.user_id=auth.uid()))
with check (exists (select 1 from public.store_admins a where a.user_id=auth.uid()));
commit;
