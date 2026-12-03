# !/usr/bin/env bash

❯ brew install sponge
mapfile 3.2不支持 4.0支持

BASH_PATH="$(brew --prefix)/bin/bash"
grep -qxF "$BASH_PATH" /etc/shells ||
echo "$BASH_PATH" | sudo tee -a /etc/shells

1. 让 Homebrew Bash 优先
   在 ~/.zshrc 中添加：
   export PATH="$(brew --prefix bash)/bin:$PATH"

无解还是兼容3.2吧

❯ GITHUB_TOKEN="$(gh auth token)" ./tools/changelog-gen-all.sh

| Character | Meaning  |
| --------- | -------- |
| Y         | Yes 撒大 |
| N         | No       |

- 格式化
- aicommit梳理
- 脚本梳理+是否要脚手架安装
- changelog梳理
- readme编写-目的灵感 [](https://github.com/cococonscious/koji?utm_source=chatgpt.com)
- 文档使用编写和架构，变量用法详细编写
- aiagent编写
- 重新git commit
