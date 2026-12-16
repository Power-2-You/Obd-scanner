#!/usr/bin/env bash
# Apply every migration to a THROWAWAY local Postgres and run rls_test.sql.
# Never touches a remote Supabase project. Exits non-zero if any test fails.
#
#   backend/supabase/tests/run_rls_tests.sh
#
# Backend selection (RLS_DB):
#   docker  - supabase/postgres image (has real auth schema and roles)
#   local   - a temporary cluster from the local PostgreSQL install, with a
#             shim for Supabase's auth schema, roles and default grants
#   auto    - docker if the image is present or can be pulled, else local (default)
set -euo pipefail
export PGOPTIONS="${PGOPTIONS:-} -c client_min_messages=warning"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MIGRATIONS="$HERE/../migrations"
TEST_SQL="$HERE/rls_test.sql"
IMAGE="${SUPABASE_PG_IMAGE:-supabase/postgres:15.8.1.085}"
PORT="${RLS_PORT:-54329}"
MODE="${RLS_DB:-auto}"
NAME="rls-test-$$"
TMP=""

cleanup() {
  if [[ "$MODE" == docker ]]; then
    docker rm -f "$NAME" >/dev/null 2>&1 || true
  elif [[ -n "$TMP" ]]; then
    as_pg "$PGBIN/pg_ctl" -D "$TMP/data" -m immediate stop >/dev/null 2>&1 || true
    rm -rf "$TMP"
  fi
}
trap cleanup EXIT

as_pg() { if [[ $(id -u) -eq 0 ]]; then runuser -u postgres -- "$@"; else "$@"; fi; }

if [[ "$MODE" == auto ]]; then
  if command -v docker >/dev/null && { docker image inspect "$IMAGE" >/dev/null 2>&1 \
       || docker pull "$IMAGE" >/dev/null 2>&1; }; then MODE=docker; else MODE=local; fi
fi
echo "== backend: $MODE"

SHIM=""
if [[ "$MODE" == docker ]]; then
  docker run -d --name "$NAME" -e POSTGRES_PASSWORD=postgres -p "127.0.0.1:$PORT:5432" "$IMAGE" >/dev/null
  export PGPASSWORD=postgres
  PSQL=(psql -X -q -v ON_ERROR_STOP=1 -h 127.0.0.1 -p "$PORT" -U postgres -d postgres)
else
  PGBIN="${PGBIN:-$(ls -d /usr/lib/postgresql/*/bin 2>/dev/null | sort -V | tail -1)}"
  TMP="$(mktemp -d /tmp/rls-test.XXXXXX)"
  [[ $(id -u) -eq 0 ]] && chown postgres "$TMP"
  as_pg "$PGBIN/initdb" -D "$TMP/data" -U postgres -A trust >/dev/null
  as_pg "$PGBIN/pg_ctl" -D "$TMP/data" -l "$TMP/log" \
    -o "-p $PORT -k $TMP -c listen_addresses=''" -w start >/dev/null
  PSQL=(psql -X -q -v ON_ERROR_STOP=1 -h "$TMP" -p "$PORT" -U postgres -d postgres)
  # Minimal stand-in for what Supabase provisions before any migration runs.
  SHIM=$(cat <<'SQL'
create role anon nologin noinherit;
create role authenticated nologin noinherit;
create role service_role nologin noinherit bypassrls;
create schema auth;
create table auth.users (id uuid primary key, email text);
create function auth.uid() returns uuid language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''),
                  (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'))::uuid
$$;
grant usage on schema auth to anon, authenticated, service_role;
grant execute on function auth.uid() to anon, authenticated, service_role;
grant usage on schema public to anon, authenticated, service_role;
alter default privileges in schema public grant all on tables    to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
SQL
)
fi

for _ in $(seq 1 60); do "${PSQL[@]}" -c 'select 1' >/dev/null 2>&1 && break; sleep 1; done
[[ -n "$SHIM" ]] && "${PSQL[@]}" -c "$SHIM"

for f in $(ls "$MIGRATIONS"/*.sql | sort); do
  echo "== applying $(basename "$f")"
  "${PSQL[@]}" -f "$f"
done

echo "== running $(basename "$TEST_SQL")"
"${PSQL[@]}" -f "$TEST_SQL"
