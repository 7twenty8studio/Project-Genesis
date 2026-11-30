-- VRS-26: supporting Versely. The Founder's pass (one time) and tips, bought
-- in the app through the App Store, give the account a seal: gold for
-- Founders, copper for anyone who tipped. Separate from Premium: nothing here
-- unlocks a Premium feature, and Premium never includes it.
--
-- supporter-sync (the app sends its signed transactions) fills
-- supporter_purchases; appstore-notifications marks refunds. The owner can
-- also give a seal without a purchase in supporter_grants. People choose,
-- off by default, whether their seal shows in their groups and whether their
-- name is in the Founders' Thank You list.
--
-- Run once in the Supabase dashboard (SQL Editor) or with the migration tool.
-- Safe to re-run: it only adds what is missing.

create table if not exists public.supporter_purchases (
  -- The pass's original transaction id, or a tip's own transaction id. The
  -- first account to present a purchase keeps it.
  transaction_id text primary key check (char_length(transaction_id) between 1 and 64),
  user_id uuid not null references auth.users (id) on delete cascade,
  product_id text not null check (product_id in (
    'com.7twenty8studio.versely.founder',
    'com.7twenty8studio.versely.tip.small',
    'com.7twenty8studio.versely.tip.medium',
    'com.7twenty8studio.versely.tip.large'
  )),
  environment text not null check (environment in ('Production', 'Sandbox', 'Xcode')),
  purchased_at timestamptz not null default now(),
  -- Apple refunded it (appstore-notifications); a reversed refund clears it.
  revoked_at timestamptz
);

create index if not exists supporter_purchases_user_idx on public.supporter_purchases (user_id);

-- Nobody writes purchases through the API (supporter-sync and
-- appstore-notifications use the service role). People read their own.
alter table public.supporter_purchases enable row level security;

do $$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'supporter_purchases' and policyname = 'Owner can read') then
    create policy "Owner can read" on public.supporter_purchases for select to authenticated using (user_id = (select auth.uid()));
  end if;
end $$;

-- What a supporter chose to show. Both off until they turn them on.
create table if not exists public.supporters (
  user_id uuid primary key references auth.users (id) on delete cascade,
  -- Their seal beside their name in their groups' member lists.
  show_in_groups boolean not null default false,
  -- Their name in the Founders' Thank You list (Founders only).
  thank_you boolean not null default false,
  -- The name shown there ("Maria G."), chosen by them.
  thank_you_name text check (thank_you_name is null or char_length(thank_you_name) between 1 and 40),
  updated_at timestamptz not null default now()
);

-- Read and changed only through the functions below.
alter table public.supporters enable row level security;

do $$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'supporters' and policyname = 'Owner can read') then
    create policy "Owner can read" on public.supporters for select to authenticated using (user_id = (select auth.uid()));
  end if;
end $$;

-- Seals the owner gives without a purchase (for example the team), like
-- premium_grants: added by hand in the SQL editor, by an account's email.
create table if not exists public.supporter_grants (
  user_id uuid primary key references auth.users (id) on delete cascade,
  level text not null check (level in ('founder', 'supporter')),
  granted_at timestamptz not null default now(),
  note text check (note is null or char_length(note) <= 200)
);

-- Written only by the owner (service role); people read their own.
alter table public.supporter_grants enable row level security;

do $$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'supporter_grants' and policyname = 'Owner can read') then
    create policy "Owner can read" on public.supporter_grants for select to authenticated using (user_id = (select auth.uid()));
  end if;
end $$;

-- Every source of an account's seal: unrefunded purchases and grants, each
-- with its level and date.
create or replace function public.genesis_supporter_sources(p_user uuid)
returns table (level text, since timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select case when p.product_id = 'com.7twenty8studio.versely.founder' then 'founder' else 'supporter' end, p.purchased_at
  from public.supporter_purchases p
  where p.user_id = p_user and p.revoked_at is null
  union all
  select g.level, g.granted_at
  from public.supporter_grants g
  where g.user_id = p_user;
$$;

revoke all on function public.genesis_supporter_sources(uuid) from public;

-- An account's seal: 'founder' with an unrefunded pass or a Founder grant,
-- 'supporter' with an unrefunded tip or a Supporter grant, otherwise null.
create or replace function public.genesis_supporter_level(p_user uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when bool_or(s.level = 'founder') then 'founder'
    when count(*) > 0 then 'supporter'
  end
  from public.genesis_supporter_sources(p_user) s;
$$;

revoke all on function public.genesis_supporter_level(uuid) from public;

-- The caller's seal, since when, and their choices.
create or replace function public.my_supporter()
returns table (
  level text,
  supporter_since timestamptz,
  founder_since timestamptz,
  show_in_groups boolean,
  thank_you boolean,
  thank_you_name text
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    public.genesis_supporter_level((select auth.uid())),
    (select min(x.since) from public.genesis_supporter_sources((select auth.uid())) x),
    (select min(x.since) from public.genesis_supporter_sources((select auth.uid())) x where x.level = 'founder'),
    coalesce(s.show_in_groups, false),
    coalesce(s.thank_you, false),
    s.thank_you_name
  from (select 1) as one
  left join public.supporters s on s.user_id = (select auth.uid());
$$;

revoke all on function public.my_supporter() from public;
grant execute on function public.my_supporter() to authenticated;

-- Saves the caller's choices. The Thank You list is for Founders only, and a
-- name is needed to be in it.
create or replace function public.set_supporter_preferences(
  p_show_in_groups boolean,
  p_thank_you boolean,
  p_thank_you_name text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := (select auth.uid());
  v_level text;
  v_name text := nullif(btrim(coalesce(p_thank_you_name, '')), '');
begin
  if v_user is null then
    raise exception 'Sign in first.' using errcode = '42501';
  end if;
  v_level := public.genesis_supporter_level(v_user);
  if v_level is null then
    raise exception 'Only supporters can choose this.' using errcode = '42501';
  end if;
  if p_thank_you and (v_level <> 'founder' or v_name is null) then
    raise exception 'The Thank You list is for Founders, with a name.' using errcode = '22023';
  end if;
  if v_name is not null and char_length(v_name) > 40 then
    raise exception 'That name is too long.' using errcode = '22023';
  end if;
  if v_name is not null and public.genesis_is_objectionable(v_name) then
    raise exception 'Please choose another name.' using errcode = '22023';
  end if;
  insert into public.supporters (user_id, show_in_groups, thank_you, thank_you_name, updated_at)
  values (v_user, coalesce(p_show_in_groups, false), coalesce(p_thank_you, false), v_name, now())
  on conflict (user_id) do update
    set show_in_groups = excluded.show_in_groups,
        thank_you = excluded.thank_you,
        thank_you_name = excluded.thank_you_name,
        updated_at = now();
end;
$$;

revoke all on function public.set_supporter_preferences(boolean, boolean, text) from public;
grant execute on function public.set_supporter_preferences(boolean, boolean, text) to authenticated;

-- The seals in a group the caller belongs to: only members who chose to
-- show theirs there.
create or replace function public.group_member_seals(p_group uuid)
returns table (user_id uuid, level text)
language sql
stable
security definer
set search_path = ''
as $$
  select m.user_id, public.genesis_supporter_level(m.user_id)
  from public.group_members m
  join public.supporters s on s.user_id = m.user_id and s.show_in_groups
  where m.group_id = p_group
    and public.genesis_is_member(p_group)
    and public.genesis_supporter_level(m.user_id) is not null;
$$;

revoke all on function public.group_member_seals(uuid) from public;
grant execute on function public.group_member_seals(uuid) to authenticated;

-- The Founders' Thank You list (in the app and on the website): the names
-- Founders chose to show, earliest Founders first.
create or replace function public.founders_thank_you()
returns table (name text, founder_since timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select s.thank_you_name, f.since
  from public.supporters s
  cross join lateral (
    select min(x.since) as since from public.genesis_supporter_sources(s.user_id) x where x.level = 'founder'
  ) f
  where s.thank_you and s.thank_you_name is not null and f.since is not null
  order by f.since
  limit 5000;
$$;

revoke all on function public.founders_thank_you() from public;
grant execute on function public.founders_thank_you() to anon, authenticated;

-- To give a seal (SQL editor):
--   insert into public.supporter_grants (user_id, level, note)
--   select id, 'founder', 'Versely team' from auth.users where lower(email) = 'someone@example.com'
--   on conflict (user_id) do update set level = excluded.level;
