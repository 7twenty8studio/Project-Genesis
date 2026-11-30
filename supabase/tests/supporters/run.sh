#!/usr/bin/env bash
# Checks for supporter seals (20261202000000, seal choice 20261203000000) on a throwaway local
# Postgres with Supabase stand-ins. No Docker, no network.
#
#   brew install postgresql@17          # once (Linux: PGBIN=/usr/lib/postgresql/16/bin)
#   supabase/tests/supporters/run.sh
set -euo pipefail
export LC_ALL=C LANG=C
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
MIG="$ROOT/supabase/migrations"
LAST="20261203000000_supporter_seal_choice.sql"
PGBIN="${PGBIN:-/opt/homebrew/opt/postgresql@17/bin}"
PORT="${PORT:-54331}"
WORK="$(mktemp -d /tmp/sppg.XXXXXX)"
cleanup() { "$PGBIN/pg_ctl" -D "$WORK/data" -m immediate stop >/dev/null 2>&1 || true; }
trap cleanup EXIT

"$PGBIN/initdb" -D "$WORK/data" -A trust -E UTF8 --locale=C -U gw_super >/dev/null
"$PGBIN/pg_ctl" -D "$WORK/data" -o "-k $WORK -p $PORT -c listen_addresses=''" -l "$WORK/pg.log" start >/dev/null
"$PGBIN/createdb" -h "$WORK" -p "$PORT" -U gw_super dvtest
SUPER_URL="postgresql://gw_super@/dvtest?host=$WORK&port=$PORT"
PG_URL="postgresql://postgres@/dvtest?host=$WORK&port=$PORT"
psql() { "$PGBIN/psql" -X -q -v ON_ERROR_STOP=1 -d "$SUPER_URL" "$@"; }
as_postgres() { "$PGBIN/psql" -X -q -v ON_ERROR_STOP=1 -d "$PG_URL" "$@"; }

psql -f "$ROOT/supabase/tests/daily_verse/supabase_stubs.sql" >/dev/null
psql -c "alter default privileges for role postgres in schema public grant all on tables to anon, authenticated, service_role;
         alter default privileges for role postgres in schema public grant execute on functions to anon, authenticated, service_role;" >/dev/null

echo "== Versely migrations up to the seal choice (as postgres)"
for f in "$MIG"/*.sql; do
  [[ "$(basename "$f")" > "$LAST" ]] && continue
  sed -E '/create extension if not exists (pg_cron|pg_net)/d' "$f" | as_postgres -f - >/dev/null 2>"$WORK/err" \
    || { echo "FAILED: $(basename "$f")"; cat "$WORK/err"; exit 1; }
done
echo "== Tests"
psql -At -f "$HERE/tests.sql"
echo "== Migration again (must apply cleanly)"
as_postgres -f "$MIG/$LAST" >/dev/null
