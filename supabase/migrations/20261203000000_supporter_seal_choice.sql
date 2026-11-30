-- VRS-26: a Founder who also tipped holds both seals, gold and copper. They
-- choose which their groups see: the gold, the copper, or both (gold first).
-- Until they choose, both show; with one seal held, that one.
--
-- Run once in the Supabase dashboard (SQL Editor) or with the migration tool.
-- Safe to re-run: it only adds what is missing.

alter table public.supporters
  add column if not exists shown_seal text check (shown_seal is null or shown_seal in ('founder', 'supporter', 'both'));

-- The seals an account holds, and the one it chose to show.
create or replace function public.my_supporter_seals()
returns table (founder boolean, supporter boolean, shown_seal text)
language sql
stable
security definer
set search_path = ''
as $$
  select
    exists (select 1 from public.genesis_supporter_sources((select auth.uid())) x where x.level = 'founder'),
    exists (select 1 from public.genesis_supporter_sources((select auth.uid())) x where x.level = 'supporter'),
    (select s.shown_seal from public.supporters s where s.user_id = (select auth.uid()));
$$;

revoke all on function public.my_supporter_seals() from public;
grant execute on function public.my_supporter_seals() to authenticated;

-- Saves which seal the caller shows: 'founder', 'supporter' or 'both'.
create or replace function public.set_supporter_seal(p_seal text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := (select auth.uid());
begin
  if v_user is null then
    raise exception 'Sign in first.' using errcode = '42501';
  end if;
  if p_seal is null or p_seal not in ('founder', 'supporter', 'both') then
    raise exception 'Choose founder, supporter or both.' using errcode = '22023';
  end if;
  if public.genesis_supporter_level(v_user) is null then
    raise exception 'Only supporters can choose this.' using errcode = '42501';
  end if;
  insert into public.supporters (user_id, shown_seal, updated_at)
  values (v_user, p_seal, now())
  on conflict (user_id) do update
    set shown_seal = excluded.shown_seal,
        updated_at = now();
end;
$$;

revoke all on function public.set_supporter_seal(text) from public;
grant execute on function public.set_supporter_seal(text) to authenticated;

-- The seals an account shows: what it chose among those it holds, gold
-- first; otherwise its highest.
create or replace function public.genesis_supporter_shown(p_user uuid)
returns table (level text)
language sql
stable
security definer
set search_path = ''
as $$
  with held as (
    select
      bool_or(x.level = 'founder') as founder,
      bool_or(x.level = 'supporter') as supporter
    from public.genesis_supporter_sources(p_user) x
  ),
  choice as (
    select coalesce((select s.shown_seal from public.supporters s where s.user_id = p_user), 'both') as seal
  )
  select v.level
  from held, choice,
  lateral (values ('founder', 1), ('supporter', 2)) as v(level, place)
  where case
    when held.founder and held.supporter then
      (choice.seal = 'both')
      or (choice.seal = 'supporter' and v.level = 'supporter')
      or (choice.seal not in ('supporter', 'both') and v.level = 'founder')
    when held.founder then v.level = 'founder'
    when held.supporter then v.level = 'supporter'
    else false
  end
  order by v.place;
$$;

revoke all on function public.genesis_supporter_shown(uuid) from public;

-- The seals in a group the caller belongs to: only members who chose to
-- show theirs there; one row per seal, gold first (a member showing both
-- has two rows).
create or replace function public.group_member_seals(p_group uuid)
returns table (user_id uuid, level text)
language sql
stable
security definer
set search_path = ''
as $$
  select m.user_id, shown.level
  from public.group_members m
  join public.supporters s on s.user_id = m.user_id and s.show_in_groups
  cross join lateral public.genesis_supporter_shown(m.user_id) shown
  where m.group_id = p_group
    and public.genesis_is_member(p_group);
$$;

revoke all on function public.group_member_seals(uuid) from public;
grant execute on function public.group_member_seals(uuid) to authenticated;
