#!/usr/bin/env bash
# Moves the serversideup/php pins in the Dockerfile to the newest published v5
# release. Pinned `-vX.Y.Z` tags are written once per upstream release and never
# rebuilt, so a new upstream release is exactly when the base image needs a bump.
# A newer upstream major is reported but never applied: the app relies on the
# serversideup v5 S6 layout.
#
# Usage: scripts/update-base-images.sh [summary-file]
set -euo pipefail

cd "$(dirname "$0")/.."
summary_file="${1:-/dev/stdout}"

repo="serversideup/php"
hub="https://hub.docker.com/v2/repositories/${repo}/tags"
bases=("8.4-fpm-nginx" "8.5-fpm-nginx" "8.5-frankenphp")

current_pin() {
  grep -oE "${repo}:$1-v[0-9]+\.[0-9]+\.[0-9]+" Dockerfile | head -n1 | sed -E "s#^${repo}:$1-##"
}

published_pins() {
  local base="$1" pattern
  pattern=$(printf '%s' "$base" | sed 's/\./\\./g')
  curl -fsS --retry 3 --retry-delay 5 "${hub}?page_size=100&name=${base}-v" |
    jq -r '.results[].name' |
    grep -E "^${pattern}-v[0-9]+\.[0-9]+\.[0-9]+$" |
    sed -E "s/^${pattern}-//" || true
}

changed=false
highest=""
: >"${summary_file}"
for base in "${bases[@]}"; do
  current=$(current_pin "$base")
  if [ -z "$current" ]; then
    echo "Dockerfile has no pin for ${base}" >&2
    exit 1
  fi

  pins=$(published_pins "$base")
  latest_v5=$(printf '%s\n' "$pins" | grep -E '^v5\.' | sort -V | tail -n1)
  if [ -z "$latest_v5" ]; then
    echo "no v5 release published for ${base}" >&2
    exit 1
  fi

  # v6+ would carry a different S6 layout; v4 and older are just older.
  newer_major=$(printf '%s\n' "$pins" | grep -E '^v([6-9]|[1-9][0-9])\.' | sort -V | tail -n1 || true)
  if [ -n "$newer_major" ]; then
    echo "::warning title=New upstream major::serversideup/php:${base}-${newer_major} exists; staying on v5 until the app moves" >&2
  fi

  # Never downgrade, in case the tag list came back incomplete.
  newest=$(printf '%s\n%s\n' "$current" "$latest_v5" | sort -V | tail -n1)
  highest=$(printf '%s\n%s\n' "$highest" "$newest" | sed '/^$/d' | sort -V | tail -n1)
  if [ "$newest" = "$current" ]; then
    echo "${base}: ${current} (current)" >>"${summary_file}"
    continue
  fi

  sed -i "s#${repo}:${base}-${current}#${repo}:${base}-${newest}#g" Dockerfile
  echo "${base}: ${current} -> ${newest}" >>"${summary_file}"
  changed=true
done

if [ "$changed" = true ]; then
  echo "bumped" >&2
else
  echo "already current" >&2
fi

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  echo "changed=${changed}" >>"${GITHUB_OUTPUT}"
  # Highest pin in play, so the bump branch name can carry it.
  echo "version=${highest}" >>"${GITHUB_OUTPUT}"
fi
