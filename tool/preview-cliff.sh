#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

render_current() {
  if command -v bat >/dev/null 2>&1; then
    git -C "$root" cliff --config "$root/cliff.toml" |
      bat -l md --color=always --style=plain
  else
    git -C "$root" cliff --config "$root/cliff.toml"
  fi
}

if ! command -v fzf >/dev/null 2>&1; then
  render_current
  exit 0
fi

export CLIFF_ROOT="$root"

# shellcheck disable=SC2016
printf "%s\n" default detailed minimal cocogitto keepachangelog scoped | \
fzf --preview '
  dir=$(mktemp -d)
  (cd "$dir" && git cliff --init {} >/dev/null 2>&1)
  if command -v bat >/dev/null 2>&1; then
    git -C "$CLIFF_ROOT" cliff --config "$dir/cliff.toml" |
      bat -l md --color=always --style=plain
  else
    git -C "$CLIFF_ROOT" cliff --config "$dir/cliff.toml"
  fi
  rm -rf "$dir"
' --preview-window=right:70%:wrap
