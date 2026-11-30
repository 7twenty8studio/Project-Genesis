-- Supporter seals (20261202000000) and the choice of seal (20261203000000).
-- Run by run.sh as a superuser on a throwaway database.
set client_min_messages = warning;
create schema st;
create table st.results (n serial, name text, ok boolean, detail text);

-- Runs `sql` as the signed-in user `who`; its value as text, or 'ERROR: <message>'.
create function st.run(who uuid, sql text) returns text language plpgsql as $$
declare t text;
begin
  perform set_config('request.jwt.claim.sub', who::text, true);
  set local role authenticated;
  begin
    execute 'select (' || sql || ')::text' into t;
  exception when others then t := 'ERROR: ' || sqlerrm;
  end;
  reset role;
  perform set_config('request.jwt.claim.sub', '', true);
  return t;
end $$;
create function st.check(name text, ok boolean, detail text default null) returns void language sql as $$
  insert into st.results (name, ok, detail) values (name, coalesce(ok, false), detail) $$;
-- A group's seals as 'name:level,…' in order (gold first per person).
create function st.seals(who uuid, grp uuid) returns text language plpgsql as $$
declare raw text; u record;
begin
  raw := st.run(who, format($q$(select string_agg(s.user_id::text || ':' || s.level, ',' order by s.user_id, s.level = 'supporter')
    from public.group_member_seals(%L) s)$q$, grp));
  for u in select id, email from auth.users loop
    raw := replace(raw, u.id::text, u.email);
  end loop;
  return raw;
end $$;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-000000000001', 'both'),
  ('00000000-0000-0000-0000-000000000002', 'founder'),
  ('00000000-0000-0000-0000-000000000003', 'tipper'),
  ('00000000-0000-0000-0000-000000000004', 'none');
insert into public.supporter_purchases (transaction_id, user_id, product_id, environment) values
  ('p1', '00000000-0000-0000-0000-000000000001', 'com.7twenty8studio.versely.founder', 'Sandbox'),
  ('t1', '00000000-0000-0000-0000-000000000001', 'com.7twenty8studio.versely.tip.small', 'Sandbox'),
  ('p2', '00000000-0000-0000-0000-000000000002', 'com.7twenty8studio.versely.founder', 'Sandbox'),
  ('t3', '00000000-0000-0000-0000-000000000003', 'com.7twenty8studio.versely.tip.large', 'Sandbox');
insert into public.groups (id, name, invite_code, created_by)
values ('10000000-0000-0000-0000-000000000001', 'Readers', 'seals1', '00000000-0000-0000-0000-000000000001');
insert into public.group_members (group_id, user_id, role, display_name)
select '10000000-0000-0000-0000-000000000001', id, 'member', email from auth.users;
insert into public.supporters (user_id, show_in_groups)
select id, true from auth.users where email in ('both', 'founder', 'tipper');

select st.check('holds both seals', st.run('00000000-0000-0000-0000-000000000001', $q$(select founder and supporter from public.my_supporter_seals())$q$) = 'true');
select st.check('a Founder holds only gold', st.run('00000000-0000-0000-0000-000000000002', $q$(select founder and not supporter from public.my_supporter_seals())$q$) = 'true');
select st.check('nobody chose yet', st.run('00000000-0000-0000-0000-000000000001', $q$(select coalesce(shown_seal, 'none') from public.my_supporter_seals())$q$) = 'none');
select st.check('until chosen, both show, gold first', st.seals('00000000-0000-0000-0000-000000000004', '10000000-0000-0000-0000-000000000001')
  = 'both:founder,both:supporter,founder:founder,tipper:supporter', st.seals('00000000-0000-0000-0000-000000000004', '10000000-0000-0000-0000-000000000001'));
select st.check('choose gold', st.run('00000000-0000-0000-0000-000000000001', $q$public.set_supporter_seal('founder')$q$) = '');
select st.check('gold only', st.seals('00000000-0000-0000-0000-000000000004', '10000000-0000-0000-0000-000000000001') like 'both:founder,founder:%');
select st.check('choose copper', st.run('00000000-0000-0000-0000-000000000001', $q$public.set_supporter_seal('supporter')$q$) = '');
select st.check('copper only', st.seals('00000000-0000-0000-0000-000000000004', '10000000-0000-0000-0000-000000000001') like 'both:supporter,founder:%');
select st.check('the choice is read back', st.run('00000000-0000-0000-0000-000000000001', $q$(select shown_seal from public.my_supporter_seals())$q$) = 'supporter');
select st.check('choose both', st.run('00000000-0000-0000-0000-000000000001', $q$public.set_supporter_seal('both')$q$) = '');
select st.check('both again', st.seals('00000000-0000-0000-0000-000000000004', '10000000-0000-0000-0000-000000000001') like 'both:founder,both:supporter,founder:%');
select st.check('a seal not held never shows', st.run('00000000-0000-0000-0000-000000000002', $q$public.set_supporter_seal('supporter')$q$) = ''
  and st.seals('00000000-0000-0000-0000-000000000004', '10000000-0000-0000-0000-000000000001') like '%,founder:founder,%');
select st.check('choices keep the other settings', (select show_in_groups from public.supporters where user_id = '00000000-0000-0000-0000-000000000001'));
select st.check('a bad choice is refused', st.run('00000000-0000-0000-0000-000000000001', $q$public.set_supporter_seal('silver')$q$) like 'ERROR:%');
select st.check('non-supporters cannot choose', st.run('00000000-0000-0000-0000-000000000004', $q$public.set_supporter_seal('both')$q$) like 'ERROR:%');
update public.supporter_purchases set revoked_at = now() where transaction_id = 't1';
select st.check('a refunded tip leaves gold only', st.seals('00000000-0000-0000-0000-000000000004', '10000000-0000-0000-0000-000000000001') like 'both:founder,founder:%');
update public.supporters set show_in_groups = false where user_id = '00000000-0000-0000-0000-000000000003';
select st.check('hidden seals stay hidden', st.seals('00000000-0000-0000-0000-000000000004', '10000000-0000-0000-0000-000000000001') not like '%tipper%');
select st.check('outsiders see nothing', st.seals('00000000-0000-0000-0000-000000000004', '10000000-0000-0000-0000-000000000002') is null);

select case when ok then 'PASS ' else 'FAIL ' end || name || coalesce(' (' || detail || ')', '') from st.results order by n;
do $$ begin if exists (select 1 from st.results where not ok) then raise exception 'supporter tests failed'; end if; end $$;
