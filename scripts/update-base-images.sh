#!/usr/bin/env bash
# Moves the serversideup/php pins in the Dockerfile to one shared v5 release.
#
# Pinned `-vX.Y.Z` tags are written once per upstream release and never rebuilt,
# so a new upstream release is exactly when the base image needs to bump.
#
# All three images move together, to the same pin, and 8.5-fpm-nginx sets it.
# Letting each base float on its own newest release makes the nightly test a
# matrix no user runs, and splits the PHP patch level by image type: a security
# fix in PHP would then ship to one image and leave the others vulnerable while
# the PR still looked green. The pin is serversideup's release, which is
# independent of the PHP minor, so 8.4-fpm-nginx keeps 8.4 and only follows the
# same `vX.Y.Z`. If any of the three has no tag for that release, that is an
# error, not a silent skip: a half-bumped matrix is worse than no bump.
#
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
clock_base="8.5-fpm-nginx"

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

declare -A pins current latest_v5
for base in "${bases[@]}"; do
  current[$base]=$(current_pin "$base")
  if [ -z "${current[$base]}" ]; then
    echo "Dockerfile has no pin for ${base}" >&2
    exit 1
  fi

  pins[$base]=$(published_pins "$base")
  latest_v5[$base]=$(printf '%s\n' "${pins[$base]}" | grep -E '^v5\.' | sort -V | tail -n1)
  if [ -z "${latest_v5[$base]}" ]; then
    echo "no v5 release published for ${base}" >&2
    exit 1
  fi

  # v6+ would carry a different S6 layout; v4 and older are just older.
  newer_major=$(printf '%s\n' "${pins[$base]}" | grep -E '^v([6-9]|[1-9][0-9])\.' | sort -V | tail -n1 || true)
  if [ -n "$newer_major" ]; then
    echo "::warning title=New upstream major::${repo}:${base}-${newer_major} exists; staying on v5 until the app moves" >&2
  fi
done

# 8.5-fpm-nginx sets the pace; every other image follows the same release.
target=${latest_v5[$clock_base]}

# A pin ahead of the pace means a tag list is inconsistent, or someone bumped
# by hand. Bumping would have to downgrade an image, so refuse instead.
for base in "${bases[@]}"; do
  if [ "$(printf '%s\n%s\n' "${current[$base]}" "$target" | sort -V | tail -n1)" != "$target" ]; then
    echo "::error title=Pin ahead of ${clock_base}::${repo}:${base} is pinned at ${current[$base]}, but ${clock_base} is at ${target}" >&2
    echo "Refusing to bump: an image would have to move backwards." >&2
    exit 1
  fi
done

# Every image must exist for the shared target; fail loudly instead of opening
# a PR that only bumps part of the matrix.
missing=()
for base in "${bases[@]}"; do
  if ! printf '%s\n' "${pins[$base]}" | grep -qx "$target"; then
    missing+=("${repo}:${base}-${target}")
  fi
done
if [ "${#missing[@]}" -gt 0 ]; then
  echo "::error title=Missing base image::No published tag for the shared pin ${target}: ${missing[*]}" >&2
  echo "Refusing to bump: every image in the matrix must move to ${target} together." >&2
  exit 1
fi

changed=false
: >"${summary_file}"
for base in "${bases[@]}"; do
  if [ "${current[$base]}" = "$target" ]; then
    echo "${base}: ${target} (current)" >>"${summary_file}"
    continue
  fi

  sed -i "s#${repo}:${base}-${current[$base]}#${repo}:${base}-${target}#g" Dockerfile
  echo "${base}: ${current[$base]} -> ${target}" >>"${summary_file}"
  changed=true
done

if [ "$changed" = true ]; then
  echo "bumped to ${target}" >&2
else
  echo "already current at ${target}" >&2
fi

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  echo "changed=${changed}" >>"${GITHUB_OUTPUT}"
  # Shared pin, so the bump branch name carries it.
  echo "version=${target}" >>"${GITHUB_OUTPUT}"
fi
