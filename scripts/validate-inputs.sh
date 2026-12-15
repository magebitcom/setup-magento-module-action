#!/usr/bin/env bash
# Checks the action inputs and works out the values the later steps need.
# Env in:  PHP_VERSION, MAGENTO_VERSION, MAGENTO_PACKAGE, AUTH_USER, AUTH_PASS,
#          REPOSITORY_URL, MODULE_PATH, PROJECT_PATH
# Outputs: module-name, module-source-path, project-path, composer-hash,
#          repository-url, repository-host, use-auth, scripts-dir, magento-constraint
set -euo pipefail

OFFICIAL_REPOSITORY="https://repo.magento.com/"
PUBLIC_MIRROR="https://mirror.mage-os.org/"
MAGEOS_REPOSITORY="https://repo.mage-os.org/"
MIRROR_PACKAGE="magento/project-community-edition"

fail() {
  echo "::error::$1"
  exit 1
}

[[ -n "${PHP_VERSION:-}" ]] || fail "Input 'php-version' is required (e.g. \"8.3\")"
[[ -n "${MAGENTO_VERSION:-}" ]] || fail "Input 'magento-version' is required (e.g. \"2.4.7-p3\")"
# "2.4.7-latest" means the newest 2.4.7 release, which composer writes as "2.4.7.*"
magento_constraint="$MAGENTO_VERSION"
if [[ "$MAGENTO_VERSION" == "latest" ]]; then
  magento_constraint="*"
elif [[ "$MAGENTO_VERSION" =~ ^([0-9]+(\.[0-9]+){0,2})-latest$ ]]; then
  magento_constraint="${BASH_REMATCH[1]}.*"
elif [[ "$MAGENTO_VERSION" == *latest* ]]; then
  fail "Input 'magento-version' must look like \"2.4.7-latest\", \"2.4-latest\" or \"latest\", got '$MAGENTO_VERSION'"
fi

magento_package="${MAGENTO_PACKAGE:-}"
[[ "$magento_package" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] \
  || fail "Input 'magento-package' must look like vendor/package, got '$magento_package'"
[[ -d "${MODULE_PATH:-}" ]] || fail "Input 'module-path' is not a directory: '${MODULE_PATH:-}'"
[[ -n "${PROJECT_PATH:-}" ]] || fail "Input 'project-path' is required and must not be empty"

auth_user="${AUTH_USER:-}"
auth_pass="${AUTH_PASS:-}"
if [[ -n "$auth_user" && -z "$auth_pass" ]]; then
  fail "Input 'composer-auth-user' is set but 'composer-auth-pass' is empty — set both or neither"
fi
if [[ -z "$auth_user" && -n "$auth_pass" ]]; then
  fail "Input 'composer-auth-pass' is set but 'composer-auth-user' is empty — set both or neither"
fi
use_auth=false
[[ -n "$auth_user" ]] && use_auth=true

# Trim spaces around the url
repository_url="${REPOSITORY_URL:-}"
repository_url="${repository_url#"${repository_url%%[![:space:]]*}"}"
repository_url="${repository_url%"${repository_url##*[![:space:]]}"}"

if [[ -z "$repository_url" ]]; then
  if [[ "$magento_package" == mage-os/* ]]; then
    repository_url="$MAGEOS_REPOSITORY"
  elif [[ "$use_auth" == true ]]; then
    repository_url="$OFFICIAL_REPOSITORY"
  else
    repository_url="$PUBLIC_MIRROR"
    echo "::notice::No repo.magento.com access keys given — installing Magento from the public mirror $PUBLIC_MIRROR"
  fi
fi

[[ "$repository_url" =~ ^https://[^/[:space:]]+(/[^[:space:]]*)?$ ]] \
  || fail "Input 'repository-url' must be an https:// address, got '$repository_url'"
repository_url="${repository_url%/}/"

# Host as composer names it for credentials: no scheme and no path.
# Upper and lower case mean the same in a host name, so lower case is used.
url_rest="${repository_url#https://}"
repository_host=$(tr '[:upper:]' '[:lower:]' <<<"${url_rest%%/*}")
repository_url="https://${repository_host}/${url_rest#*/}"
[[ "$repository_host" != *@* ]] \
  || fail "Input 'repository-url' must not contain a user name or password — use 'composer-auth-user' and 'composer-auth-pass'"

# Plain name for telling known repositories apart: no port and no dot at the end
repository_name="$repository_host"
if [[ "$repository_name" =~ ^(.*):[0-9]+$ ]]; then
  repository_name="${BASH_REMATCH[1]}"
fi
repository_name="${repository_name%.}"

# These public repositories need no login, so never send them somebody's access keys
if [[ "$repository_name" == "mirror.mage-os.org" || "$repository_name" == "repo.mage-os.org" ]]; then
  if [[ "$use_auth" == true ]]; then
    use_auth=false
    echo "::notice::$repository_name needs no login — 'composer-auth-user' and 'composer-auth-pass' are not used"
  fi
fi

if [[ "$repository_name" == "mirror.mage-os.org" && "$magento_package" != "$MIRROR_PACKAGE" ]]; then
  fail "The public mirror only has $MIRROR_PACKAGE — to install '$magento_package' set access keys or 'repository-url'"
fi

if [[ "$repository_name" == "repo.magento.com" && "$use_auth" == false ]]; then
  fail "repo.magento.com needs access keys — set 'composer-auth-user' and 'composer-auth-pass', or leave 'repository-url' empty to use the public mirror"
fi

composer_json="$MODULE_PATH/composer.json"
[[ -f "$composer_json" ]] || fail "No composer.json found in module-path: $composer_json"

module_name=$(jq -r '.name // empty' "$composer_json") || fail "Could not parse $composer_json"
[[ -n "$module_name" ]] || fail "composer.json has no 'name' field: $composer_json"
[[ "$module_name" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] \
  || fail "composer.json 'name' must look like vendor/package, got '$module_name'"

module_source_path=$(realpath "$MODULE_PATH")
project_path=$(realpath -m "$PROJECT_PATH")

case "$project_path" in
  "$module_source_path" | "$module_source_path"/*)
    fail "'project-path' ($project_path) must be outside 'module-path' ($module_source_path) — the path repository would point at a directory containing the project"
    ;;
esac

composer_hash=$(sha256sum "$composer_json" | cut -d' ' -f1)

# Later steps run the other scripts from here
scripts_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

{
  echo "module-name=$module_name"
  echo "module-source-path=$module_source_path"
  echo "project-path=$project_path"
  echo "composer-hash=$composer_hash"
  echo "repository-url=$repository_url"
  echo "repository-host=$repository_host"
  echo "use-auth=$use_auth"
  echo "scripts-dir=$scripts_dir"
  echo "magento-constraint=$magento_constraint"
} >> "$GITHUB_OUTPUT"
