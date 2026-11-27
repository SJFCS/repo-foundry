#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
config="$root/cliff.toml"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/cliff-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

git -C "$root" cliff --config "$config" \
  --with-commit $'fix(cliff): issue links\n\nrefs #101, closed #102, fixes #103, #104\n#201, #202\nclosed:#203\nclosed #204,#205,#206' \
  >"$tmp/local.md"
# shellcheck disable=SC2016
if grep -Eq '\$REPO|cocogitto/cocogitto' "$tmp/local.md"; then
  echo "local output contains a stale repository URL" >&2
  exit 1
fi
if ! grep -Fq 'https://github.com/SJFCS/repo_template/commit/' "$tmp/local.md"; then
  echo "local output is missing repository commit links" >&2
  exit 1
fi
if grep -Fq '### New Contributors' "$tmp/local.md"; then
  echo "local output must not contain API-backed New Contributors" >&2
  exit 1
fi

for expected in \
  '[refs #101](https://github.com/SJFCS/repo_template/issues/101)' \
  '[closed #102](https://github.com/SJFCS/repo_template/issues/102)' \
  '[fixes #103](https://github.com/SJFCS/repo_template/issues/103)' \
  '[#104](https://github.com/SJFCS/repo_template/issues/104)' \
  '[#201](https://github.com/SJFCS/repo_template/issues/201)' \
  '[#202](https://github.com/SJFCS/repo_template/issues/202)' \
  '[closed #203](https://github.com/SJFCS/repo_template/issues/203)' \
  '[closed #204](https://github.com/SJFCS/repo_template/issues/204)' \
  '[#205](https://github.com/SJFCS/repo_template/issues/205)' \
  '[#206](https://github.com/SJFCS/repo_template/issues/206)'; do
  if ! grep -Fq "$expected" "$tmp/local.md"; then
    echo "missing expected issue link: $expected" >&2
    exit 1
  fi
done

git -C "$root" cliff --config "$config" --context >"$tmp/context.json"
jq '
  .[0].version = "v1.0.0"
  | .[0].timestamp = 1700000000
  | .[0].previous = (.[0] | .version = "v0.9.0" | .timestamp = 1690000000)
' "$tmp/context.json" >"$tmp/context-versions.json"

git -C "$root" cliff \
  --config "$config" \
  --from-context "$tmp/context-versions.json" >"$tmp/versions.md"

for expected in \
  'https://github.com/SJFCS/repo_template/compare/v0.9.0..v1.0.0' \
  'https://github.com/SJFCS/repo_template/commit/'; do
  if ! grep -Fq "$expected" "$tmp/versions.md"; then
    echo "missing expected output: $expected" >&2
    exit 1
  fi
done

echo "local cliff template smoke test passed"
