#!/usr/bin/env bash
# Validates action inputs and resolves the module identity and absolute paths
# consumed by every later step of action.yml.
# Env in:  AUTH_USER, AUTH_PASS, MODULE_PATH, PROJECT_PATH
# Outputs: module-name, module-source-path, project-path, composer-hash
set -euo pipefail

fail() {
  echo "::error::$1"
  exit 1
}

[[ -n "${AUTH_USER:-}" ]] || fail "Input 'composer-auth-user' is required (repo.magento.com public key)"
[[ -n "${AUTH_PASS:-}" ]] || fail "Input 'composer-auth-pass' is required (repo.magento.com private key)"
[[ -d "${MODULE_PATH:-}" ]] || fail "Input 'module-path' is not a directory: '${MODULE_PATH:-}'"
[[ -n "${PROJECT_PATH:-}" ]] || fail "Input 'project-path' is required and must not be empty"

composer_json="$MODULE_PATH/composer.json"
[[ -f "$composer_json" ]] || fail "No composer.json found in module-path: $composer_json"

module_name=$(jq -r '.name // empty' "$composer_json") || fail "Could not parse $composer_json"
[[ -n "$module_name" ]] || fail "composer.json has no 'name' field: $composer_json"

module_source_path=$(realpath "$MODULE_PATH")
project_path=$(realpath -m "$PROJECT_PATH")

case "$project_path" in
  "$module_source_path" | "$module_source_path"/*)
    fail "'project-path' ($project_path) must be outside 'module-path' ($module_source_path) — the path repository would point at a directory containing the project"
    ;;
esac

composer_hash=$(sha256sum "$composer_json" | cut -d' ' -f1)

{
  echo "module-name=$module_name"
  echo "module-source-path=$module_source_path"
  echo "project-path=$project_path"
  echo "composer-hash=$composer_hash"
} >> "$GITHUB_OUTPUT"
