#!/usr/bin/env bash
# Thin entrypoint for the modular release console.

set -euo pipefail

# macOS 自动切换 Homebrew Bash；保留原有兼容行为。
if [[ "$(uname -s)" == "Darwin" ]] && command -v brew >/dev/null 2>&1; then
  BREW_BASH="$(brew --prefix bash)/bin/bash"
  if [[ -x "$BREW_BASH" && "$BASH" != "$BREW_BASH" ]]; then
    exec "$BREW_BASH" "$0" "$@"
  fi
fi

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=release/main.sh
source "$SCRIPT_DIR/release/main.sh"

main "$@"
