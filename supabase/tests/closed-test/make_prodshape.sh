#!/bin/bash
# 手元の PostgreSQL に「本番の形」のテンプレート DB（prodshape）を作る（本番・検証用には接続しない）
#   使い方: PGHOST=127.0.0.1 PGPORT=5499 PGUSER=postgres supabase/tests/closed-test/make_prodshape.sh
#   できたもの：schema_fingerprint.sql の TOTAL が 148|fb88fd1707282f0d4f81f28b6ca5aadc（2026-11-13 の本番と同じ形）
set -e
D=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$D/../../.." && pwd)
P="psql -X -q -v ON_ERROR_STOP=1"
$P -d postgres -c "drop database if exists prodshape" -c "create database prodshape" >/dev/null
$P -d prodshape -f "$D/supabase_stub.sql" >/dev/null 2>&1
for f in schema.sql security_patch_A.sql security_patch_A_step3.sql security_patch_C.sql security_patch_followers_reports.sql patch_perception_votes.sql; do
  $P -d prodshape -f "$ROOT/supabase/$f" >/dev/null 2>&1
done
# align_with_production.sql は検証用の印がないと動かないので、一時的に印を付けて流し、あとで消す
$P -d prodshape -f "$ROOT/supabase/staging/00_mark_as_staging.sql" >/dev/null
$P -d prodshape -f "$ROOT/supabase/staging/align_with_production.sql" >/dev/null 2>&1
$P -d prodshape -c "drop table public._miri_environment" >/dev/null
psql -X -q -d prodshape -Atc "$(cat "$ROOT/supabase/staging/schema_fingerprint.sql")" | grep '^TOTAL'
