#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
config="$root/cliff.toml"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/cliff-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

git -C "$root" cliff --config "$config" --offline >"$tmp/offline.md"
# shellcheck disable=SC2016
if grep -Eq '\$REPO|cocogitto/cocogitto' "$tmp/offline.md"; then
  echo "offline output contains a stale repository URL" >&2
  exit 1
fi
if ! grep -Fq 'https://github.com/SJFCS/repo_template/commit/' "$tmp/offline.md"; then
  echo "offline output is missing repository commit links" >&2
  exit 1
fi

git -C "$root" cliff --config "$config" --offline --context >"$tmp/context.json"
jq '
  .[0].github.contributors = [
    {
      "username": "alice",
      "pr_author": null,
      "pr_title": "First contribution",
      "pr_number": 42,
      "pr_numbers": [42],
      "pr_labels": [],
      "is_first_time": true
    }
  ]
  | .[0].commits[0].remote = {
      "username": "alice",
      "pr_author": "alice",
      "pr_title": "First contribution",
      "pr_number": 42,
      "pr_numbers": [42],
      "pr_labels": [],
      "is_first_time": true
    }
' "$tmp/context.json" >"$tmp/context-github.json"

git -C "$root" cliff \
  --config "$config" \
  --offline \
  --github-repo SJFCS/repo_template \
  --from-context "$tmp/context-github.json" >"$tmp/github.md"

for expected in \
  'https://github.com/SJFCS/repo_template/commit/' \
  'https://github.com/SJFCS/repo_template/pull/42' \
  'https://github.com/alice' \
  '### New Contributors'; do
  if ! grep -Fq "$expected" "$tmp/github.md"; then
    echo "missing expected output: $expected" >&2
    exit 1
  fi
done

echo "cliff template smoke test passed"
