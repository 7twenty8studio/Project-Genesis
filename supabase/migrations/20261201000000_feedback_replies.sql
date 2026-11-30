-- VRS-25: replies to in-app feedback (Settings › Send Feedback).
--
-- The owner answers a feedback item from Studio OS (ops-dashboard's "reply"
-- action, service role). The person reads the reply in Versely
-- (Settings › Replies to Your Feedback, and a card on Home) through
-- my_feedback_replies(), which finds their feedback by account, or by the
-- random reply key the device sent with it (signed-out senders).
--
-- Run once in the Supabase dashboard (SQL Editor) or with the migration tool.
-- Safe to re-run: it only adds what is missing.

-- A random id the app makes once per device and sends with each message, so a
-- signed-out sender can read replies too. Nobody can look it up.
alter table public.app_feedback add column if not exists reply_key uuid;
-- The sender allowed a notification for a reply (Settings › Notifications ›
-- Replies to Your Feedback, at the time they sent it). Push needs an account.
alter table public.app_feedback add column if not exists notify boolean not null default false;

create index if not exists app_feedback_reply_key_idx on public.app_feedback (reply_key) where reply_key is not null;
create index if not exists app_feedback_user_idx on public.app_feedback (user_id) where user_id is not null;

create table if not exists public.app_feedback_replies (
  id uuid primary key default gen_random_uuid(),
  feedback_id uuid not null references public.app_feedback (id) on delete cascade,
  created_at timestamptz not null default now(),
  message text not null check (char_length(message) between 1 and 2000),
  -- The ops admin who wrote it (never shown in the app).
  sent_by text check (sent_by is null or char_length(sent_by) <= 320),
  pushed_at timestamptz,
  emailed_at timestamptz
);

create index if not exists app_feedback_replies_feedback_idx on public.app_feedback_replies (feedback_id, created_at);

-- No policies: nobody reads or writes the table through the API. The app
-- reads through my_feedback_replies(); ops-dashboard writes with the service role.
alter table public.app_feedback_replies enable row level security;

-- Replies to the caller's feedback: sent while signed in to this account, or
-- from a device holding this reply key. Newest first, at most 100.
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
  where (f.user_id is not null and f.user_id = (select auth.uid()))
     or (p_reply_key is not null and f.reply_key = p_reply_key)
  order by r.created_at desc
  limit 100;
$$;

revoke all on function public.my_feedback_replies(uuid) from public;
grant execute on function public.my_feedback_replies(uuid) to anon, authenticated;
