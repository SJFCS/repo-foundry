❯ brew install sponge 

mapfile 3.2不支持 4.0支持
#!/usr/bin/env bash



BASH_PATH="$(brew --prefix)/bin/bash"
grep -qxF "$BASH_PATH" /etc/shells ||
  echo "$BASH_PATH" | sudo tee -a /etc/shells

1. 让 Homebrew Bash 优先
在 ~/.zshrc 中添加：
export PATH="$(brew --prefix bash)/bin:$PATH"

无解还是兼容3.2吧

❯ GITHUB_TOKEN="$(gh auth token)"  ./tools/changelog-gen-all.sh 