#!/usr/bin/env bash
# Test harness for scripts/validate-inputs.sh — plain bash, no dependencies beyond jq.
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/validate-inputs.sh"
PASS=0
FAIL=0

# Runs the script with AUTH_USER/AUTH_PASS/MODULE_PATH/PROJECT_PATH from the
# caller's env prefix. Captures combined output in $OUTPUT, exit code in
# $STATUS, and the GITHUB_OUTPUT file content in $GH_OUTPUT.
run_script() {
  local gh_out
  gh_out=$(mktemp)
  OUTPUT=$(GITHUB_OUTPUT="$gh_out" bash "$SCRIPT" 2>&1)
  STATUS=$?
  GH_OUTPUT=$(cat "$gh_out")
  rm -f "$gh_out"
}

assert() {
  local desc="$1" cond="$2"
  if eval "$cond"; then
    PASS=$((PASS + 1)); echo "ok   - $desc"
  else
    FAIL=$((FAIL + 1)); echo "FAIL - $desc"
    echo "       status: $STATUS"
    echo "       output: $OUTPUT"
  fi
}

make_module() { # <dir> [composer.json content]
  mkdir -p "$1"
  printf '%s' "${2:-{\"name\":\"magebit/test-module\"}}" > "$1/composer.json"
}

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
make_module "$TMP/module"

AUTH_USER="" AUTH_PASS=y MODULE_PATH="$TMP/module" PROJECT_PATH="$TMP/project" run_script
assert "missing auth user exits 1" '[ "$STATUS" -eq 1 ]'
assert "missing auth user names the input" 'grep -q "composer-auth-user" <<<"$OUTPUT"'

AUTH_USER=x AUTH_PASS="" MODULE_PATH="$TMP/module" PROJECT_PATH="$TMP/project" run_script
assert "missing auth pass exits 1" '[ "$STATUS" -eq 1 ]'
assert "missing auth pass names the input" 'grep -q "composer-auth-pass" <<<"$OUTPUT"'

AUTH_USER=x AUTH_PASS=y MODULE_PATH="$TMP/nonexistent" PROJECT_PATH="$TMP/project" run_script
assert "nonexistent module-path exits 1" '[ "$STATUS" -eq 1 ]'

mkdir -p "$TMP/no-composer"
AUTH_USER=x AUTH_PASS=y MODULE_PATH="$TMP/no-composer" PROJECT_PATH="$TMP/project" run_script
assert "module-path without composer.json exits 1" '[ "$STATUS" -eq 1 ]'

make_module "$TMP/nameless" '{}'
AUTH_USER=x AUTH_PASS=y MODULE_PATH="$TMP/nameless" PROJECT_PATH="$TMP/project" run_script
assert "composer.json without name exits 1" '[ "$STATUS" -eq 1 ]'

AUTH_USER=x AUTH_PASS=y MODULE_PATH="$TMP/module" PROJECT_PATH="$TMP/module/build" run_script
assert "project-path inside module-path exits 1" '[ "$STATUS" -eq 1 ]'

AUTH_USER=x AUTH_PASS=y MODULE_PATH="$TMP/module" PROJECT_PATH="" run_script
assert "empty project-path exits 1" '[ "$STATUS" -eq 1 ]'
assert "empty project-path emits ::error::" 'grep -q "::error::" <<<"$OUTPUT"'

AUTH_USER=x AUTH_PASS=y MODULE_PATH="$TMP/module" PROJECT_PATH="$TMP/project" run_script
assert "happy path exits 0" '[ "$STATUS" -eq 0 ]'
assert "emits module-name" 'grep -q "^module-name=magebit/test-module$" <<<"$GH_OUTPUT"'
assert "emits absolute module-source-path" 'grep -q "^module-source-path=/" <<<"$GH_OUTPUT"'
assert "emits absolute project-path" 'grep -q "^project-path=/" <<<"$GH_OUTPUT"'
assert "emits 64-hex composer-hash" 'grep -qE "^composer-hash=[0-9a-f]{64}$" <<<"$GH_OUTPUT"'

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
