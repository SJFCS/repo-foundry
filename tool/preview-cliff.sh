#! /bin/bash
# shellcheck disable=SC2016
printf "%s\n" default detailed minimal cocogitto keepachangelog scoped | \
fzf --preview '
  dir=$(mktemp -d)
  (cd "$dir" && git cliff --init {} >/dev/null 2>&1)
  git cliff --config "$dir/cliff.toml" | bat -l md --color=always --style=plain
  rm -rf "$dir"
' --preview-window=right:70%:wrap