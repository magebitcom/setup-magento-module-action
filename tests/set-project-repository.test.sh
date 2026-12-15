#!/usr/bin/env bash
# Test harness for scripts/set-project-repository.sh — plain bash, no dependencies beyond jq.
# shellcheck disable=SC2016,SC2034 # checks are passed as text and run later by assert
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/set-project-repository.sh"
PASS=0
FAIL=0
MIRROR="https://mirror.mage-os.org/"

assert() {
  local desc="$1" cond="$2"
  if eval "$cond"; then
    PASS=$((PASS + 1)); echo "ok   - $desc"
  else
    FAIL=$((FAIL + 1)); echo "FAIL - $desc"
    echo "       status: $STATUS"
    echo "       output: $OUTPUT"
    echo "       file:   $(cat "$FILE" 2>/dev/null)"
  fi
}

# Writes <content> to a fresh composer.json, then runs the script on it with <url>
run_script() { # <content> <url>
  FILE="$TMP/composer.json"
  printf '%s' "$1" > "$FILE"
  OUTPUT=$(bash "$SCRIPT" "$FILE" "$2" 2>&1)
  STATUS=$?
}

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

run_script '{"name":"a/b","repositories":[{"type":"composer","url":"https://repo.magento.com/"}]}' "$MIRROR"
assert "list form exits 0" '[ "$STATUS" -eq 0 ]'
assert "list form points at the new url" '[ "$(jq -r ".repositories[0].url" "$FILE")" = "$MIRROR" ]'
assert "list form keeps the repository type" '[ "$(jq -r ".repositories[0].type" "$FILE")" = "composer" ]'
assert "other fields are kept" '[ "$(jq -r ".name" "$FILE")" = "a/b" ]'

run_script '{"repositories":{"magento":{"type":"composer","url":"https://repo.magento.com"},"local":{"type":"path","url":"../module"}}}' "$MIRROR"
assert "named form exits 0" '[ "$STATUS" -eq 0 ]'
assert "named form points at the new url" '[ "$(jq -r ".repositories.magento.url" "$FILE")" = "$MIRROR" ]'
assert "other repositories are left alone" '[ "$(jq -r ".repositories.local.url" "$FILE")" = "../module" ]'

run_script '{"repositories":[{"packagist.org":false},{"type":"composer","url":"https://repo.example.com/"}]}' "$MIRROR"
assert "unrelated repositories exit 0" '[ "$STATUS" -eq 0 ]'
assert "unrelated url is left alone" '[ "$(jq -r ".repositories[1].url" "$FILE")" = "https://repo.example.com/" ]'
assert "entries without a url are left alone" '[ "$(jq -c ".repositories[0]" "$FILE")" = "{\"packagist.org\":false}" ]'

run_script '{"repositories":[{"type":"composer","url":"https://repo.mage-os.org/"}]}' "https://repo.example.com/"
assert "mage-os template exits 0" '[ "$STATUS" -eq 0 ]'
assert "mage-os template points at the chosen url" '[ "$(jq -r ".repositories[0].url" "$FILE")" = "https://repo.example.com/" ]'

run_script '{"repositories":[{"type":"composer","url":"https://Mirror.Mage-OS.org:443"}]}' "https://repo.example.com/"
assert "mirror template exits 0" '[ "$STATUS" -eq 0 ]'
assert "mirror template points at the chosen url" '[ "$(jq -r ".repositories[0].url" "$FILE")" = "https://repo.example.com/" ]'

run_script '{"repositories":[{"type":"composer","url":"https://repo.mage-os.org/extra/"}]}' "https://repo.example.com/"
assert "known host with another path is left alone" '[ "$(jq -r ".repositories[0].url" "$FILE")" = "https://repo.mage-os.org/extra/" ]'

run_script '{"name":"a/b"}' "$MIRROR"
assert "no repositories exits 0" '[ "$STATUS" -eq 0 ]'
assert "no repositories adds none" '[ "$(jq "has(\"repositories\")" "$FILE")" = "false" ]'

run_script '{"repositories":[{"type":"composer","url":"https://repo.magento.com/"}]}' "https://repo.magento.com/"
assert "same url exits 0" '[ "$STATUS" -eq 0 ]'
assert "same url stays the same" '[ "$(jq -r ".repositories[0].url" "$FILE")" = "https://repo.magento.com/" ]'

run_script 'not json' "$MIRROR"
assert "broken composer.json exits non-zero" '[ "$STATUS" -ne 0 ]'
assert "broken composer.json is not emptied" '[ "$(cat "$FILE")" = "not json" ]'

FILE="$TMP/missing.json"
OUTPUT=$(bash "$SCRIPT" "$FILE" "$MIRROR" 2>&1); STATUS=$?
assert "missing composer.json exits 1" '[ "$STATUS" -eq 1 ]'

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
