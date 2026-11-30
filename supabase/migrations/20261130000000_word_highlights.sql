-- Versely: highlights on part of a verse (VRS-20), synced like highlights.
--
-- Run once in the Supabase dashboard: SQL Editor -> New query -> paste -> Run.
-- Safe to re-run: it only creates what is missing. Ran 30 November 2026
-- (owner's OK), so `WordHighlight.syncs` (iOS) and `WordHighlights.SYNCS`
-- (Android) are on.
--
-- Each row is some words of one verse in one Bible, by position: the first
-- and last word (counted from 0, both included; words are the runs of
-- characters between white space, the same count on iPhone and Android).
-- Word positions only, never the words: the text comes from the Bible on
-- the device. A word highlight belongs to the Bible it was made in. A
-- selection across verses is saved as one row per verse it covers.

create table if not exists public.word_highlights (
  id uuid primary key,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  verse integer not null check (verse > 1000000),
  translation text not null check (char_length(translation) between 1 and 32),
  first_word integer not null check (first_word >= 0),
  last_word integer not null check (last_word >= first_word and last_word < 2000),
  color text not null check (color in ('yellow', 'blue', 'green', 'purple', 'pink', 'orange')),
  created_at timestamptz not null,
  updated_at timestamptz not null,
  deleted_at timestamptz,
  server_updated_at timestamptz not null default now()
);

alter table public.word_highlights enable row level security;

create index if not exists word_highlights_sync_idx on public.word_highlights (user_id, server_updated_at);
create or replace trigger genesis_touch before insert or update on public.word_highlights
  for each row execute function public.genesis_touch_server_updated_at();

do $$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'word_highlights' and policyname = 'Owner can read') then
    create policy "Owner can read" on public.word_highlights for select to authenticated using (user_id = (select auth.uid()));
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'word_highlights' and policyname = 'Owner can insert') then
    create policy "Owner can insert" on public.word_highlights for insert to authenticated with check (user_id = (select auth.uid()));
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'word_highlights' and policyname = 'Owner can update') then
    create policy "Owner can update" on public.word_highlights for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'word_highlights' and policyname = 'Owner can delete') then
    create policy "Owner can delete" on public.word_highlights for delete to authenticated using (user_id = (select auth.uid()));
  end if;
end;
$$;
