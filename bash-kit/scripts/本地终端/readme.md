
```bash
# 字体
# - JetBrainsMono.tar.xz ：<https://github.com/ryanoasis/nerd-fonts/releases>
# - [Maple Mono](https://font.subf.dev/zh-cn/download/)
brew install --cask font-jetbrains-mono-nerd-font font-symbols-only-nerd-font font-maple-mono font-maple-mono-nf font-maple-mono-nf-cn
# 命令 cd cat ls find  df du ps top
brew install zoxide bat eza fd duf dua-cli procs btop htop
brew install yazi ffmpeg sevenzip jq yq poppler ripgrep fzf fzf-tab
# 1. 安装 yazi（顺带安装常用预览依赖：ffmpeg 预览视频、jq 预览 JSON、poppler 预览 PDF、fd/ripgrep 用于搜索、fzf 用于跳转、zoxide 用于目录记忆）

# 终端
# - <https://starship.ndl.au/>
# - <https://configurator.fyi/starship/>
brew install bash zsh grc vivid starship carapace olets/tap/zsh-transient-prompt zsh-autosuggestions zsh-transient-prompt zsh-history-substring-search zsh-syntax-highlighting overflowy/tap/zhist

# 注意：Atuin 已经集成了 autosuggestions 的历史预测策略，因此不必同时重复实现历史预测。
# zsh-completions 用carapace代替，遇到 Carapace 不支持的命令时再补充原生补全。
# zsh-autosuggestions 用deja代替
# atuin 更好的历史记录 但是用fzf代替了 最新已用deja代替

# brew install deja && deja import && (grep -qF 'deja/init.zsh' ~/.zshrc 2>/dev/null || echo 'if [[ -r "$HOME/.local/share/deja/init.zsh" ]]; then source "$HOME/.local/share/deja/init.zsh"; else eval "$(deja init zsh)"; fi' >> ~/.zshrc) && exec zsh

# git 高亮
brew install git-delta 
# 指定 Git 的默认分页器为 delta。 默认情况下，Git 通常使用 less 展示较长的输出
git config --global core.pager delta
git config --global interactive.diffFilter 'delta --color-only'
git config --global delta.navigate true
git config --global delta.side-by-side true
git config --global delta.line-numbers true
# 以下都能得到更好的彩色差异视图。
# git diff
# git show
# git log -p


# 工具
fastfetch column tput
brew install lazygit lazydocker k9s mise smartmontools
# mise  Node/Go/Python 版本管理 brew install mise
brew install git nvim chezmoi zellij yazelix 
# k8s
# kubie kubeconform
# mac-gun:

## ai henass

<https://www.aionui.com/zh-CN/>

## 不要鼠标了全部键盘操控电脑
```

brew install stellar-cli

## Starship 预设实时预览

脚本：`本地终端/starship-preset.sh`

```bash
# 在仓库根目录执行
chmod +x 本地终端/starship-preset.sh

# 可选：放进 PATH，后续直接使用 starship-preset
mkdir -p ~/.local/bin
ln -sf "$PWD/本地终端/starship-preset.sh" ~/.local/bin/starship-preset

# 下载官方预设 + 第三方样式
starship-preset sync

# 打开 fzf：上方 3 行实时预览，Enter 应用并自动备份旧配置
starship-preset
```

常用命令：

```bash
starship-preset list                 # 查看内置/已下载预设
starship-preset preview tokyo-night  # 终端内单独预览
starship-preset apply pure-preset    # 直接应用
starship-preset sources              # 查看第三方源清单
starship-preset import theme.toml    # 导入单个 TOML
starship-preset doctor               # 检查 starship/fzf/curl/jq
```

默认第三方源：

| 来源 | 内容 |
| --- | --- |
| `nicklambourne/starship-prompt-builder` | 6 个 Powerlevel10k Lean/Classic/Rainbow 风格 |
| `catppuccin/starship` | Catppuccin |
| `dracula/starship` | Dracula |
| `rose-pine/starship` | Rosé Pine / Moon / Dawn |

也就是 `starship.ndl.au` 里那批官方预设之外的样式。同步后会显示为
`第三方:p10k`、`第三方:catppuccin` 等。

`starship-preset list` 第一列是真实 ID，可直接用于 `preview/apply`；
第三方样式也可以直接用列表里的展示名。

自定义源清单在 `~/.config/starship-preset/sources.list`，格式：

```text
# source|owner/repo|ref|glob|license
mytheme|owner/repo|main|themes/*.toml|MIT
```

完整的多仓库示例见
[`starship-preset-sources.example`](./starship-preset-sources.example)，包含社区合集、
单文件主题和自己的 dotfiles 仓库写法。

也可以直接追加：

```bash
starship-preset sources add mytheme owner/repo main 'themes/*.toml' MIT
```

如果清单放在 dotfiles 仓库里，可以这样固定使用：

```bash
export STARSHIP_PRESET_SOURCES="$HOME/dotfiles/starship/sources.list"
```

`sync` 会先用 GitHub API 找文件，API 不可用或没装 `jq` 时自动退回 `git clone --depth 1`。

说明：

- 预览使用 `starship prompt` 真实渲染，并模拟 `~/Projects/terminal`、Git 分支、修改状态和语言版本。
- 预览同时显示 `right_format`，方便比较带右侧耗时/任务数的主题。
- 下载版本优先于 `starship` 二进制内置版本；自定义 TOML 放到 `~/.config/starship-preset/custom/` 后也会出现在列表中。
- 默认写入 `~/.config/starship.toml`，旧文件备份为 `starship.toml.bak.时间.PID`；尊重已有的 `STARSHIP_CONFIG`。
- 预览窗默认 `up:3:wrap`，可用 `STARSHIP_PRESET_WINDOW=up:40%:wrap` 调整；fzf 窗口高度用 `STARSHIP_PRESET_HEIGHT=80%` 调整。
- 应用后下一次命令即可看到新提示符；想立即刷新可执行 `exec zsh`。
- `sync` 需要 `curl`；第三方源优先用 `jq + GitHub API`，失败时用 `git clone` 回退。
- 只添加可信仓库。Starship 的 `custom` 模块可以执行命令，预览第三方配置也有执行风险。
