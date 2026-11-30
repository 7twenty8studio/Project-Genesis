-- Feedback tickets (20261204000000). Run by run.sh as a superuser on a throwaway database.
set client_min_messages = warning;
create schema st;
create table st.results (n serial, name text, ok boolean, detail text);

-- Runs `sql` as `who` (null: signed out); its value as text, or 'ERROR: <message>'.
create function st.run(who uuid, sql text) returns text language plpgsql as $$
declare t text;
begin
  perform set_config('request.jwt.claim.sub', coalesce(who::text, ''), true);
  if who is null then set local role anon; else set local role authenticated; end if;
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

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-000000000001', 'reader'),
  ('00000000-0000-0000-0000-000000000002', 'other');
-- Signed in (f1, answered by the team), signed out with a key (f2), someone else's (f3).
insert into public.app_feedback (id, user_id, category, message, reply_key) values
  ('f0000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000001', 'bug', 'Plan resets', null),
  ('f0000000-0000-0000-0000-000000000002', null, 'idea', 'Dark widgets', 'a0000000-0000-0000-0000-00000000000a'),
  ('f0000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000002', 'question', 'Other person', null);
insert into public.app_feedback_replies (feedback_id, message, sent_by) values
  ('f0000000-0000-0000-0000-000000000001', 'Which plan?', 'team@x');
update public.app_feedback set status = 'waiting' where id = 'f0000000-0000-0000-0000-000000000001';

select st.check('my tickets: only mine, with the conversation',
  st.run('00000000-0000-0000-0000-000000000001', $q$(select string_agg(feedback || ':' || status || ':' || jsonb_array_length(messages), ',') from public.my_feedback_tickets())$q$)
  = 'Plan resets:waiting:1');
select st.check('my tickets: unanswered ones too, by reply key',
  st.run(null, $q$(select string_agg(feedback || ':' || status, ',') from public.my_feedback_tickets('a0000000-0000-0000-0000-00000000000a'))$q$)
  = 'Dark widgets:open');
select st.check('tables stay closed to the API',
  st.run('00000000-0000-0000-0000-000000000001', $q$(select count(*) from public.app_feedback_replies)$q$) like 'ERROR%'
  or st.run('00000000-0000-0000-0000-000000000001', $q$(select count(*) from public.app_feedback_replies)$q$) = '0');

-- Replying.
select st.check('reply on my ticket',
  st.run('00000000-0000-0000-0000-000000000001', $q$public.reply_to_my_feedback('f0000000-0000-0000-0000-000000000001', '  Through the Bible in a year  ') is not null$q$) = 'true');
select st.check('reply is from the sender, trimmed, and the ticket is in progress',
  (select string_agg(r.message || ':' || r.from_sender, ',' order by r.created_at) from public.app_feedback_replies r where feedback_id = 'f0000000-0000-0000-0000-000000000001')
  = 'Which plan?:false,Through the Bible in a year:true'
  and (select status from public.app_feedback where id = 'f0000000-0000-0000-0000-000000000001') = 'in_progress');
select st.check('older copies read only the team''s replies',
  st.run('00000000-0000-0000-0000-000000000001', $q$(select string_agg(reply, ',') from public.my_feedback_replies())$q$) = 'Which plan?');
select st.check('a reply makes it new in the inbox',
  (select status from public.ops_items where source = 'feedback' and external_id = 'f0000000-0000-0000-0000-000000000001') = 'new');
select st.check('no reply on someone else''s ticket',
  st.run('00000000-0000-0000-0000-000000000001', $q$public.reply_to_my_feedback('f0000000-0000-0000-0000-000000000003', 'hi')$q$) like 'ERROR: Not your feedback%');
select st.check('no reply with the wrong key',
  st.run(null, $q$public.reply_to_my_feedback('f0000000-0000-0000-0000-000000000002', 'hi', 'b0000000-0000-0000-0000-00000000000b')$q$) like 'ERROR: Not your feedback%');
select st.check('signed-out reply with the key',
  st.run(null, $q$public.reply_to_my_feedback('f0000000-0000-0000-0000-000000000002', 'Also the lock screen', 'a0000000-0000-0000-0000-00000000000a') is not null$q$) = 'true');
select st.check('empty replies refused',
  st.run('00000000-0000-0000-0000-000000000001', $q$public.reply_to_my_feedback('f0000000-0000-0000-0000-000000000001', '   ')$q$) like 'ERROR: Write between%');
select st.check('replies over 2000 characters refused',
  st.run('00000000-0000-0000-0000-000000000001', $q$public.reply_to_my_feedback('f0000000-0000-0000-0000-000000000001', repeat('a', 2001))$q$) like 'ERROR: Write between%');
do $$ begin
  for i in 1..19 loop
    perform st.run('00000000-0000-0000-0000-000000000001', $q$public.reply_to_my_feedback('f0000000-0000-0000-0000-000000000001', 'more')$q$);
  end loop;
end $$;
select st.check('at most 20 replies a day per ticket',
  st.run('00000000-0000-0000-0000-000000000001', $q$public.reply_to_my_feedback('f0000000-0000-0000-0000-000000000001', 'one too many')$q$) like 'ERROR: Too many replies%');

-- Resolving and reopening.
select st.check('mark my ticket resolved',
  st.run(null, $q$public.set_my_feedback_resolved('f0000000-0000-0000-0000-000000000002', true, 'a0000000-0000-0000-0000-00000000000a')$q$) not like 'ERROR%');
select st.check('resolved everywhere',
  (select status || ':' || resolved from public.app_feedback where id = 'f0000000-0000-0000-0000-000000000002') = 'resolved:true'
  and (select status from public.ops_items where source = 'feedback' and external_id = 'f0000000-0000-0000-0000-000000000002') = 'resolved');
select st.check('reopen it',
  st.run(null, $q$public.set_my_feedback_resolved('f0000000-0000-0000-0000-000000000002', false, 'a0000000-0000-0000-0000-00000000000a')$q$) not like 'ERROR%');
select st.check('open again',
  (select status || ':' || resolved from public.app_feedback where id = 'f0000000-0000-0000-0000-000000000002') = 'open:false');
select st.check('cannot resolve someone else''s',
  st.run('00000000-0000-0000-0000-000000000001', $q$public.set_my_feedback_resolved('f0000000-0000-0000-0000-000000000003', true)$q$) like 'ERROR: Not your feedback%');

-- Deleting.
select st.check('cannot delete someone else''s',
  st.run('00000000-0000-0000-0000-000000000001', $q$public.delete_my_feedback('f0000000-0000-0000-0000-000000000003')$q$) like 'ERROR: Not your feedback%'
  and exists (select 1 from public.app_feedback where id = 'f0000000-0000-0000-0000-000000000003'));
select st.check('delete my ticket',
  st.run('00000000-0000-0000-0000-000000000001', $q$public.delete_my_feedback('f0000000-0000-0000-0000-000000000001')$q$) not like 'ERROR%');
select st.check('message, replies and triage gone',
  not exists (select 1 from public.app_feedback where id = 'f0000000-0000-0000-0000-000000000001')
  and not exists (select 1 from public.app_feedback_replies where feedback_id = 'f0000000-0000-0000-0000-000000000001')
  and not exists (select 1 from public.ops_items where external_id = 'f0000000-0000-0000-0000-000000000001'));

select case when ok then 'PASS ' else 'FAIL ' end || name || coalesce(' (' || detail || ')', '') from st.results order by n;
do $$ begin if exists (select 1 from st.results where not ok) then raise exception 'feedback tests failed'; end if; end $$;
