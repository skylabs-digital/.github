#!/usr/bin/env bash
# `check && pass || fail` is intended: pass never fails.
# shellcheck disable=SC2015
# Behaviour tests for the regression reusables: the verdict is green in three
# cases and red in every other one, `env-json` cannot reach the harness or the
# runner, and an empty argument list never runs the suite.
# shellcheck source=scripts/tests/lib.sh
source "$(dirname "$0")/lib.sh"

WORK_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/regression-test.XXXXXX")"
trap 'rm -rf "${WORK_ROOT}"' EXIT
extract_step regression-pr.yml verdict decide > "${WORK_ROOT}/verdict.sh"
extract_step regression-run.yml slice "Export the app environment" > "${WORK_ROOT}/env.sh"
extract_step regression-run.yml slice "Run the regression slice" > "${WORK_ROOT}/slice.sh"

CURRENT_TEST="verdict: the whole truth table"
wrong=0; greens=0; total=0
for select in success failure cancelled skipped ""; do
  for none in true false ""; do
    for full in true false ""; do
      for run in success failure cancelled skipped ""; do
        for full_run in success failure cancelled skipped ""; do
          want=red
          if [ "$select" = success ]; then
            if [ "$none" = true ]; then
              [ "$run" = skipped ] && [ "$full_run" = skipped ] && want=green
            elif [ "$full" = true ]; then
              [ "$full_run" = success ] && want=green
            else
              [ "$run" = success ] && want=green
            fi
          fi
          got=red
          SELECT_RESULT="$select" NONE="$none" FULL="$full" RUN_RESULT="$run" FULL_RESULT="$full_run" \
            run_step "${WORK_ROOT}/verdict.sh" > /dev/null 2>&1 && got=green
          total=$((total + 1))
          [ "$got" = green ] && greens=$((greens + 1))
          if [ "$got" != "$want" ]; then
            wrong=$((wrong + 1))
            fail "select=$select none=$none full=$full run=$run full-run=$full_run: $got, want $want"
          fi
        done
      done
    done
  done
done
[ "$wrong" -eq 0 ] && pass "${total} combinations, ${greens} green"

# export_env <json>: the exit code; what was exported is in $WORK_ROOT/genv.
export_env() {
  : > "${WORK_ROOT}/genv"
  APP_ENV_JSON="$1" GITHUB_ENV="${WORK_ROOT}/genv" run_step "${WORK_ROOT}/env.sh" > "${WORK_ROOT}/log" 2>&1
}

CURRENT_TEST="env-json: plain variables are exported"
export_env '{"NODE_ENV":"test","A_URL":"http://127.0.0.1:3105?a=b"}' || fail "$(cat "${WORK_ROOT}/log")"
[ "$(cat "${WORK_ROOT}/genv")" = $'NODE_ENV=test\nA_URL=http://127.0.0.1:3105?a=b' ] && pass "both" || fail "$(cat "${WORK_ROOT}/genv")"
export_env '{}' && [ ! -s "${WORK_ROOT}/genv" ] && pass "none by default" || fail "$(cat "${WORK_ROOT}/log")"

CURRENT_TEST="env-json: refused, and nothing is exported"
for bad in '{"A":"1","REGRESSION_PG_URL":"x"}' '{"GITHUB_TOKEN":"x"}' '{"NODE_OPTIONS":"x"}' '{"PATH":"x"}' \
  '{"A":"1\nB=2"}' '{"a b":"1"}' '{"A":1}' '["A"]' 'null' 'A=1' ''; do
  if export_env "$bad"; then fail "accepted: $bad"; continue; fi
  [ -s "${WORK_ROOT}/genv" ] && fail "exported before failing: $bad" || pass "refused: $bad"
done

CURRENT_TEST="slice: the arguments reach yarn as one argv, an empty list never runs"
if ((BASH_VERSINFO[0] < 4)); then
  echo "  skip [${CURRENT_TEST}]: bash ${BASH_VERSION} has no mapfile (CI runs it)"
else
  mkdir -p "${WORK_ROOT}/bin"
  printf '#!/bin/sh\nprintf "<%%s>" "$@" >> "%s/yarn.log"\n' "${WORK_ROOT}" > "${WORK_ROOT}/bin/yarn"
  chmod +x "${WORK_ROOT}/bin/yarn"
  # shellcheck disable=SC2016 # the text is a hostile file name, not an expansion
  REGRESSION_ARGS_JSON='["--files","a b.test.ts,$(id).test.ts"]' PATH="${WORK_ROOT}/bin:$PATH" run_step "${WORK_ROOT}/slice.sh" \
    && [ "$(cat "${WORK_ROOT}/yarn.log")" = '<regression><--files><a b.test.ts,$(id).test.ts><--report-dir><regression-out/job>' ] \
    && pass "verbatim" || fail "$(cat "${WORK_ROOT}/yarn.log" 2>/dev/null)"
  for bad in '[]' '' 'null'; do
    rm -f "${WORK_ROOT}/yarn.log"
    REGRESSION_ARGS_JSON="$bad" PATH="${WORK_ROOT}/bin:$PATH" run_step "${WORK_ROOT}/slice.sh" > /dev/null 2>&1 \
      && fail "green with args '$bad'" || pass "red with args '$bad'"
    [ -e "${WORK_ROOT}/yarn.log" ] && fail "yarn ran with args '$bad'" || true
  done
fi

finish
