-- Feedback tickets (VRS-25, second part): every message sent from Settings ›
-- Send Feedback is a ticket the person follows in Versely (Settings ›
-- Feedback & Replies) with one status shared with Studio OS and Versely Ops:
--   open         sent, not looked at yet
--   in_progress  the team is on it (or the person just wrote again)
--   waiting      the team asked the person for more information
--   resolved     closed (by the team, or by the person from their iPhone)
-- The person can reply on their own ticket, mark it resolved, reopen it by
-- replying, or delete it (their message and the whole conversation).
--
-- Everything the app does goes through the functions below, which find the
-- ticket by account, or by the device's random reply key (signed-out
-- senders), exactly as my_feedback_replies() does. The tables keep RLS on
-- with no new policies.
--
-- Safe to re-run: it only adds what is missing.

alter table public.app_feedback add column if not exists status text not null default 'open';
alter table public.app_feedback add column if not exists status_changed_at timestamptz;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'app_feedback_status_check') then
    alter table public.app_feedback add constraint app_feedback_status_check
      check (status in ('open', 'in_progress', 'waiting', 'resolved'));
  end if;
end $$;

-- Existing rows: resolved ones stay resolved; answered ones are in progress.
update public.app_feedback set status = 'resolved' where resolved and status = 'open';
update public.app_feedback f set status = 'in_progress'
where f.status = 'open'
  and exists (select 1 from public.app_feedback_replies r where r.feedback_id = f.id);

-- A message in the conversation written by the person who sent the feedback
-- (false: the Versely team, from Studio OS).
alter table public.app_feedback_replies add column if not exists from_sender boolean not null default false;

-- Is this feedback the caller's? (Their account, or their device's reply key.)
create or replace function public.genesis_owns_feedback(p_feedback_id uuid, p_reply_key uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.app_feedback f
    where f.id = p_feedback_id
      and ((f.user_id is not null and f.user_id = (select auth.uid()))
        or (p_reply_key is not null and f.reply_key = p_reply_key))
  );
$$;

revoke all on function public.genesis_owns_feedback(uuid, uuid) from public;

-- Copies before tickets (1.0.10) read only the team's replies: the person's
-- own answers would otherwise show there as if the team wrote them.
create or replace function public.my_feedback_replies(p_reply_key uuid default null)
returns table (
  reply_id uuid,
  feedback_id uuid,
  replied_at timestamptz,
  reply text,
  category text,
  feedback text,
  sent_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select r.id, f.id, r.created_at, r.message, f.category, f.message, f.created_at
  from public.app_feedback_replies r
  join public.app_feedback f on f.id = r.feedback_id
  where not r.from_sender
    and ((f.user_id is not null and f.user_id = (select auth.uid()))
     or (p_reply_key is not null and f.reply_key = p_reply_key))
  order by r.created_at desc
  limit 100;
$$;

revoke all on function public.my_feedback_replies(uuid) from public;
grant execute on function public.my_feedback_replies(uuid) to anon, authenticated;

-- The caller's tickets, newest activity first, at most 100, each with its
-- whole conversation (oldest first) as JSON:
--   [{ "id", "at", "message", "fromSender" }]
create or replace function public.my_feedback_tickets(p_reply_key uuid default null)
returns table (
  feedback_id uuid,
  category text,
  feedback text,
  sent_at timestamptz,
  status text,
  status_changed_at timestamptz,
  messages jsonb
)
language sql
stable
security definer
set search_path = ''
as $$
  select f.id, f.category, f.message, f.created_at, f.status, f.status_changed_at,
    coalesce((
      select jsonb_agg(jsonb_build_object('id', r.id, 'at', r.created_at, 'message', r.message, 'fromSender', r.from_sender) order by r.created_at)
      from public.app_feedback_replies r where r.feedback_id = f.id
    ), '[]'::jsonb)
  from public.app_feedback f
  where (f.user_id is not null and f.user_id = (select auth.uid()))
     or (p_reply_key is not null and f.reply_key = p_reply_key)
  order by greatest(f.created_at, coalesce((select max(r.created_at) from public.app_feedback_replies r where r.feedback_id = f.id), f.created_at)) desc
  limit 100;
$$;

revoke all on function public.my_feedback_tickets(uuid) from public;
grant execute on function public.my_feedback_tickets(uuid) to anon, authenticated;

-- The person writes again on their own ticket. It goes back to "in progress"
-- and shows as new in Studio OS. At most 20 a day per ticket, 2,000
-- characters each. Returns the new message's id.
create or replace function public.reply_to_my_feedback(p_feedback_id uuid, p_message text, p_reply_key uuid default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_message text := btrim(coalesce(p_message, ''));
  v_id uuid;
begin
  if not public.genesis_owns_feedback(p_feedback_id, p_reply_key) then
    raise exception 'Not your feedback.' using errcode = '42501';
  end if;
  if char_length(v_message) < 1 or char_length(v_message) > 2000 then
    raise exception 'Write between 1 and 2000 characters.' using errcode = '22023';
  end if;
  if (select count(*) from public.app_feedback_replies r
      where r.feedback_id = p_feedback_id and r.from_sender and r.created_at > now() - interval '1 day') >= 20 then
    raise exception 'Too many replies today. Try again tomorrow.' using errcode = 'P0001';
  end if;
  insert into public.app_feedback_replies (feedback_id, message, from_sender)
  values (p_feedback_id, v_message, true)
  returning id into v_id;
  update public.app_feedback
  set status = 'in_progress', resolved = false, status_changed_at = now()
  where id = p_feedback_id;
  -- New in the Studio OS Inbox and Versely Ops again.
  insert into public.ops_items (source, external_id, status, updated_at)
  values ('feedback', p_feedback_id::text, 'new', now())
  on conflict (source, external_id) do update set status = 'new', alerted_at = null, updated_at = now();
  return v_id;
end;
$$;

revoke all on function public.reply_to_my_feedback(uuid, text, uuid) from public;
grant execute on function public.reply_to_my_feedback(uuid, text, uuid) to anon, authenticated;

-- The person marks their ticket resolved (true) or opens it again (false).
create or replace function public.set_my_feedback_resolved(p_feedback_id uuid, p_resolved boolean, p_reply_key uuid default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.genesis_owns_feedback(p_feedback_id, p_reply_key) then
    raise exception 'Not your feedback.' using errcode = '42501';
  end if;
  update public.app_feedback
  set status = case when p_resolved then 'resolved' else 'open' end,
      resolved = p_resolved,
      status_changed_at = now()
  where id = p_feedback_id;
  insert into public.ops_items (source, external_id, status, updated_at)
  values ('feedback', p_feedback_id::text, case when p_resolved then 'resolved' else 'new' end, now())
  on conflict (source, external_id) do update
    set status = case when p_resolved then 'resolved' else 'new' end, updated_at = now();
end;
$$;

revoke all on function public.set_my_feedback_resolved(uuid, boolean, uuid) from public;
grant execute on function public.set_my_feedback_resolved(uuid, boolean, uuid) to anon, authenticated;

-- The person deletes their ticket: their message, every reply and its
-- triage row, for good.
create or replace function public.delete_my_feedback(p_feedback_id uuid, p_reply_key uuid default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.genesis_owns_feedback(p_feedback_id, p_reply_key) then
    raise exception 'Not your feedback.' using errcode = '42501';
  end if;
  delete from public.ops_items where source = 'feedback' and external_id = p_feedback_id::text;
  delete from public.app_feedback where id = p_feedback_id;
end;
$$;

revoke all on function public.delete_my_feedback(uuid, uuid) from public;
grant execute on function public.delete_my_feedback(uuid, uuid) to anon, authenticated;
