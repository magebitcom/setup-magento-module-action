#!/usr/bin/env bash
# Makes the project download Magento from the chosen repository: the project
# template may still point at repo.magento.com, which needs access keys.
# Usage: set-project-repository.sh <path to composer.json> <repository url>
set -euo pipefail

composer_json="${1:?path to composer.json is required}"
repository_url="${2:?repository url is required}"

[[ -f "$composer_json" ]] || { echo "::error::No composer.json found at $composer_json"; exit 1; }

tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT

jq --indent 4 --arg url "$repository_url" '
  def swap:
    if type == "object" and ((.url // "") | test("^https?://repo\\.magento\\.com/?$"))
    then .url = $url
    else .
    end;
  if has("repositories")
  then .repositories |= (if type == "array" then map(swap) else map_values(swap) end)
  else .
  end
' "$composer_json" > "$tmp"

cat "$tmp" > "$composer_json"
