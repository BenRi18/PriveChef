#!/usr/bin/env bash
# Rebuilds a throwaway database and runs every migration, the seed (twice, to
# prove it's re-runnable), the demo data and the tests.
# Usage: PGHOST=... PGPORT=... ./supabase/local-test/run.sh
set -euo pipefail
PSQL="psql -h ${PGHOST:-/home/claude/pg} -p ${PGPORT:-54329} -U ${PGUSER:-postgres} -v ON_ERROR_STOP=1 -q"
DIR="$(cd "$(dirname "$0")/.." && pwd)"
$PSQL -d postgres -c "drop database if exists prive_test" -c "create database prive_test"
$PSQL -d prive_test -f "$DIR/local-test/stubs.sql"
for f in "$DIR"/migrations/*.sql; do echo "→ $(basename "$f")"; $PSQL -d prive_test -f "$f"; done
$PSQL -d prive_test -f "$DIR/seed.sql"
$PSQL -d prive_test -f "$DIR/seed.sql"
$PSQL -d prive_test -f "$DIR/local-test/demo.sql"
$PSQL -d prive_test -f "$DIR/local-test/tests.sql"
