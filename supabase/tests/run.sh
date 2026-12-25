#!/usr/bin/env bash
# يشغّل الملفات والاختبارات على Postgres محلي (بدون Supabase).
# الاستخدام: supabase/tests/run.sh   (يحتاج psql و createdb، والمستخدم postgres)
set -euo pipefail
cd "$(dirname "$0")/../.."
DB=${DB:-muttasa_test}
dropdb --if-exists "$DB" && createdb "$DB"
psql -q -v ON_ERROR_STOP=1 -d "$DB" -f supabase/tests/supabase_stub.sql
for f in supabase/migrations/*.sql; do psql -q -v ON_ERROR_STOP=1 -d "$DB" -f "$f" >/dev/null; done
psql -q -v ON_ERROR_STOP=1 -d "$DB" -f supabase/tests/rls_test.sql 2>&1 | grep -E "ok - |FAIL|ERROR|ALL TESTS"
