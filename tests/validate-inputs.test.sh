#!/usr/bin/env bash
# Test harness for scripts/validate-inputs.sh — plain bash, no dependencies beyond jq.
# shellcheck disable=SC2016,SC2034 # checks are passed as text and run later by assert
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/validate-inputs.sh"
PASS=0
FAIL=0

# Runs the script with the defaults below, plus any NAME=value pairs given as
# arguments. Captures combined output in $OUTPUT, exit code in $STATUS, and
# the GITHUB_OUTPUT file content in $GH_OUTPUT.
run_script() {
  local gh_out
  gh_out=$(mktemp)
  OUTPUT=$(env \
    PHP_VERSION=8.3 MAGENTO_VERSION=2.4.7-p3 MAGENTO_PACKAGE=magento/project-community-edition \
    AUTH_USER=x AUTH_PASS=y REPOSITORY_URL="" \
    MODULE_PATH="$TMP/module" PROJECT_PATH="$TMP/project" \
    "$@" GITHUB_OUTPUT="$gh_out" bash "$SCRIPT" 2>&1)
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

run_script PHP_VERSION=""
assert "missing php-version exits 1" '[ "$STATUS" -eq 1 ]'
assert "missing php-version names the input" 'grep -q "php-version" <<<"$OUTPUT"'

run_script MAGENTO_VERSION=""
assert "missing magento-version exits 1" '[ "$STATUS" -eq 1 ]'
assert "missing magento-version names the input" 'grep -q "magento-version" <<<"$OUTPUT"'

run_script AUTH_USER=""
assert "auth pass without user exits 1" '[ "$STATUS" -eq 1 ]'
assert "auth pass without user names the input" 'grep -q "composer-auth-user" <<<"$OUTPUT"'

run_script AUTH_PASS=""
assert "auth user without pass exits 1" '[ "$STATUS" -eq 1 ]'
assert "auth user without pass names the input" 'grep -q "composer-auth-pass" <<<"$OUTPUT"'

run_script MODULE_PATH="$TMP/nonexistent"
assert "nonexistent module-path exits 1" '[ "$STATUS" -eq 1 ]'

mkdir -p "$TMP/no-composer"
run_script MODULE_PATH="$TMP/no-composer"
assert "module-path without composer.json exits 1" '[ "$STATUS" -eq 1 ]'

make_module "$TMP/nameless" '{}'
run_script MODULE_PATH="$TMP/nameless"
assert "composer.json without name exits 1" '[ "$STATUS" -eq 1 ]'

make_module "$TMP/badname" '{"name":"magebit/test\nmodule-name=evil/pkg"}'
run_script MODULE_PATH="$TMP/badname"
assert "composer.json name with a line break exits 1" '[ "$STATUS" -eq 1 ]'
assert "bad name writes no outputs" '[ -z "$GH_OUTPUT" ]'

run_script PROJECT_PATH="$TMP/module/build"
assert "project-path inside module-path exits 1" '[ "$STATUS" -eq 1 ]'

run_script PROJECT_PATH=""
assert "empty project-path exits 1" '[ "$STATUS" -eq 1 ]'
assert "empty project-path emits ::error::" 'grep -q "::error::" <<<"$OUTPUT"'

run_script
assert "happy path exits 0" '[ "$STATUS" -eq 0 ]'
assert "emits module-name" 'grep -q "^module-name=magebit/test-module$" <<<"$GH_OUTPUT"'
assert "emits absolute module-source-path" 'grep -q "^module-source-path=/" <<<"$GH_OUTPUT"'
assert "emits absolute project-path" 'grep -q "^project-path=/" <<<"$GH_OUTPUT"'
assert "emits 64-hex composer-hash" 'grep -qE "^composer-hash=[0-9a-f]{64}$" <<<"$GH_OUTPUT"'
assert "emits scripts-dir holding the scripts" 'grep -q "^scripts-dir=$(dirname "$SCRIPT")$" <<<"$GH_OUTPUT"'
assert "keys without url use repo.magento.com" 'grep -q "^repository-url=https://repo.magento.com/$" <<<"$GH_OUTPUT"'
assert "keys without url emit the host" 'grep -q "^repository-host=repo.magento.com$" <<<"$GH_OUTPUT"'
assert "keys turn auth on" 'grep -q "^use-auth=true$" <<<"$GH_OUTPUT"'

run_script AUTH_USER="" AUTH_PASS=""
assert "no keys exits 0" '[ "$STATUS" -eq 0 ]'
assert "no keys fall back to the public mirror" 'grep -q "^repository-url=https://mirror.mage-os.org/$" <<<"$GH_OUTPUT"'
assert "no keys emit the mirror host" 'grep -q "^repository-host=mirror.mage-os.org$" <<<"$GH_OUTPUT"'
assert "no keys turn auth off" 'grep -q "^use-auth=false$" <<<"$GH_OUTPUT"'
assert "no keys print a notice" 'grep -q "::notice::" <<<"$OUTPUT"'

run_script REPOSITORY_URL="  https://repo.example.com/magento  "
assert "custom url exits 0" '[ "$STATUS" -eq 0 ]'
assert "custom url is trimmed and ends with a slash" 'grep -q "^repository-url=https://repo.example.com/magento/$" <<<"$GH_OUTPUT"'
assert "custom url emits its host" 'grep -q "^repository-host=repo.example.com$" <<<"$GH_OUTPUT"'
assert "custom url with keys turns auth on" 'grep -q "^use-auth=true$" <<<"$GH_OUTPUT"'

run_script REPOSITORY_URL="https://repo.example.com:8443/" AUTH_USER="" AUTH_PASS=""
assert "custom url without keys exits 0" '[ "$STATUS" -eq 0 ]'
assert "custom url keeps the port in the host" 'grep -q "^repository-host=repo.example.com:8443$" <<<"$GH_OUTPUT"'
assert "custom url without keys turns auth off" 'grep -q "^use-auth=false$" <<<"$GH_OUTPUT"'
assert "custom url prints no mirror notice" '! grep -q "::notice::" <<<"$OUTPUT"'

run_script REPOSITORY_URL="https://mirror.mage-os.org"
assert "mirror url with keys exits 0" '[ "$STATUS" -eq 0 ]'
assert "mirror url with keys keeps the keys away from the mirror" 'grep -q "^use-auth=false$" <<<"$GH_OUTPUT"'
assert "mirror url with keys says the keys are not used" 'grep -q "::notice::.*not used" <<<"$OUTPUT"'

run_script REPOSITORY_URL="https://mirror.mage-os.org:443/"
assert "mirror url with a port exits 0" '[ "$STATUS" -eq 0 ]'
assert "mirror url with a port keeps the keys away" 'grep -q "^use-auth=false$" <<<"$GH_OUTPUT"'

run_script REPOSITORY_URL="https://Mirror.Mage-OS.org/Some/Path"
assert "mirror url in upper case exits 0" '[ "$STATUS" -eq 0 ]'
assert "mirror url in upper case keeps the keys away" 'grep -q "^use-auth=false$" <<<"$GH_OUTPUT"'
assert "host is made lower case, the path is kept" 'grep -q "^repository-url=https://mirror.mage-os.org/Some/Path/$" <<<"$GH_OUTPUT"'
assert "host output is lower case" 'grep -q "^repository-host=mirror.mage-os.org$" <<<"$GH_OUTPUT"'

run_script REPOSITORY_URL="https://repo.mage-os.org.:443/" MAGENTO_PACKAGE=mage-os/project-community-edition
assert "mage-os url with a dot and a port exits 0" '[ "$STATUS" -eq 0 ]'
assert "mage-os url with a dot and a port keeps the keys away" 'grep -q "^use-auth=false$" <<<"$GH_OUTPUT"'

run_script REPOSITORY_URL="https://REPO.magento.com:443/" AUTH_USER="" AUTH_PASS=""
assert "repo.magento.com with a port and no keys exits 1" '[ "$STATUS" -eq 1 ]'

run_script REPOSITORY_URL="https://mirror.mage-os.org:443/" MAGENTO_PACKAGE=magento/project-enterprise-edition
assert "commerce on the mirror with a port exits 1" '[ "$STATUS" -eq 1 ]'

run_script
assert "exact version is passed on unchanged" 'grep -q "^magento-constraint=2.4.7-p3$" <<<"$GH_OUTPUT"'

run_script MAGENTO_VERSION=2.4.7-latest
assert "2.4.7-latest exits 0" '[ "$STATUS" -eq 0 ]'
assert "2.4.7-latest means any 2.4.7 release" 'grep -qF "magento-constraint=2.4.7.*" <<<"$GH_OUTPUT"'

run_script MAGENTO_VERSION=2.4-latest
assert "2.4-latest means any 2.4 release" 'grep -qF "magento-constraint=2.4.*" <<<"$GH_OUTPUT"'

run_script MAGENTO_VERSION=4-latest MAGENTO_PACKAGE=mage-os/project-community-edition
assert "4-latest means any 4 release" 'grep -qF "magento-constraint=4.*" <<<"$GH_OUTPUT"'

run_script MAGENTO_VERSION=latest
assert "latest exits 0" '[ "$STATUS" -eq 0 ]'
assert "latest means any release" 'grep -qxF "magento-constraint=*" <<<"$GH_OUTPUT"'

run_script MAGENTO_VERSION=2.4.7-p3-latest
assert "latest after a patch number exits 1" '[ "$STATUS" -eq 1 ]'
assert "latest after a patch number names the input" 'grep -q "magento-version" <<<"$OUTPUT"'

run_script MAGENTO_VERSION=2.4.7.1-latest
assert "latest after four numbers exits 1" '[ "$STATUS" -eq 1 ]'

run_script MAGENTO_VERSION="^2.4.7"
assert "a composer version rule is passed on unchanged" 'grep -qF "magento-constraint=^2.4.7" <<<"$GH_OUTPUT"'

run_script MAGENTO_PACKAGE=""
assert "empty magento-package exits 1" '[ "$STATUS" -eq 1 ]'
assert "empty magento-package names the input" 'grep -q "magento-package" <<<"$OUTPUT"'

run_script MAGENTO_PACKAGE="not a package"
assert "magento-package without a vendor exits 1" '[ "$STATUS" -eq 1 ]'

run_script MAGENTO_PACKAGE=magento/project-enterprise-edition
assert "commerce with keys exits 0" '[ "$STATUS" -eq 0 ]'
assert "commerce with keys uses repo.magento.com" 'grep -q "^repository-url=https://repo.magento.com/$" <<<"$GH_OUTPUT"'

run_script MAGENTO_PACKAGE=magento/project-enterprise-edition AUTH_USER="" AUTH_PASS=""
assert "commerce without keys exits 1" '[ "$STATUS" -eq 1 ]'
assert "commerce without keys explains the mirror limit" 'grep -q "public mirror only has" <<<"$OUTPUT"'

run_script MAGENTO_PACKAGE=mage-os/project-community-edition AUTH_USER="" AUTH_PASS=""
assert "mage-os package exits 0" '[ "$STATUS" -eq 0 ]'
assert "mage-os package uses the mage-os repository" 'grep -q "^repository-url=https://repo.mage-os.org/$" <<<"$GH_OUTPUT"'
assert "mage-os package turns auth off" 'grep -q "^use-auth=false$" <<<"$GH_OUTPUT"'
assert "mage-os package prints no notice" '! grep -q "::notice::" <<<"$OUTPUT"'

run_script MAGENTO_PACKAGE=mage-os/project-community-edition
assert "mage-os package with keys exits 0" '[ "$STATUS" -eq 0 ]'
assert "mage-os package with keys keeps the keys away" 'grep -q "^use-auth=false$" <<<"$GH_OUTPUT"'

run_script MAGENTO_PACKAGE=mage-os/project-community-edition REPOSITORY_URL="https://repo.example.com/"
assert "mage-os package with its own url exits 0" '[ "$STATUS" -eq 0 ]'
assert "mage-os package with its own url uses that url" 'grep -q "^repository-url=https://repo.example.com/$" <<<"$GH_OUTPUT"'
assert "mage-os package with its own url uses the keys there" 'grep -q "^use-auth=true$" <<<"$GH_OUTPUT"'

run_script REPOSITORY_URL="https://repo.magento.com/" AUTH_USER="" AUTH_PASS=""
assert "repo.magento.com without keys exits 1" '[ "$STATUS" -eq 1 ]'
assert "repo.magento.com without keys explains why" 'grep -q "needs access keys" <<<"$OUTPUT"'

run_script REPOSITORY_URL="http://repo.example.com/"
assert "plain http url exits 1" '[ "$STATUS" -eq 1 ]'

run_script REPOSITORY_URL="repo.example.com"
assert "url without https:// exits 1" '[ "$STATUS" -eq 1 ]'

run_script REPOSITORY_URL="https://user:secret@repo.example.com/"
assert "url with a password inside exits 1" '[ "$STATUS" -eq 1 ]'
assert "url with a password inside names the right inputs" 'grep -q "composer-auth-user" <<<"$OUTPUT"'

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
