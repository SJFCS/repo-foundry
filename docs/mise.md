# mise 多环境与工具安装

repo-foundry 用 mise 固定工具版本，并把环境初始化集中到 `mise run setup`。开发者不需要
分别安装 Node、czg、git-cliff、Lefthook 等命令，也不需要维护另一份安装清单。

## 安装 mise

macOS：

```bash
brew install mise
```

Linux 或没有 Homebrew 的 macOS：

```bash
curl https://mise.run | sh
```

重新打开终端，确认安装成功：

```bash
mise --version
```

## 初始化项目

进入仓库后执行：

```bash
mise trust
mise run setup
```

`mise run setup` 的实际步骤来自 `.mise.toml`：

```text
mise install
mise -E devops install
bash .report-foundry/setup/shell.sh
lefthook install
```

第一次命令安装基础工具，第二次命令叠加 `devops` 环境。随后 `shell.sh` 会向
`${ZDOTDIR:-$HOME}/.zshrc` 写入 mise 激活和 `menv` 函数，最后注册本地 Git 钩子。

完成后重新打开终端，或执行：

```bash
exec zsh
```

这样终端里可以直接找到 mise 安装的 `lefthook`、`czg`、`prek` 等命令，不必在每个项目
里重复配置 PATH。

## Shell 集成

`mise run setup` 只会修改一个带边界标记的区块：

```zsh
# >>> repo-foundry mise shell integration >>>
# ...
# <<< repo-foundry mise shell integration <<<
```

重复运行 setup 会替换旧区块，不会重复追加。卸载时删除这两行标记之间的内容，再重新打开
终端即可。

区块中的 `menv` 会通过 `fzf` 列出当前目录下的 `.mise.*.toml`，选择后进入对应环境的
子 shell。`fzf` 已列入 `.mise.toml`，会由 setup 一并安装：

```bash
menv
```

例如选择 `.mise.devops.toml` 后，等价于在当前项目进入 `devops` 环境；退出该子 shell
即可回到原环境。

## 配置分层

| 入口                     | 作用                                           |
| ------------------------ | ---------------------------------------------- |
| `.mise.toml`             | 所有环境共用的工具版本和任务入口               |
| `.mise.devops.toml`      | `devops` 环境补充的工具，例如 Node、Go、Python |
| `-E devops` / `MISE_ENV` | 选择 `devops` 环境并加载对应文件               |

环境文件是主配置的**叠加与覆盖**。选择 `devops` 时，`.mise.toml` 中的基础工具仍然有效，
不会因为切换环境而丢失。

当前 `devops` 环境提供：

| 工具    | 版本策略 | 用途                           |
| ------- | -------- | ------------------------------ |
| Node.js | `22`     | 运行 czg、commitlint、Biome 等 |
| Go      | `latest` | Go 项目和 goimports            |
| Python  | `3.13`   | Python 项目与 Ruff             |
| Dive    | `latest` | 查看容器镜像层                 |

## 使用环境

安装指定环境：

```bash
mise -E devops install
```

在指定环境中运行任务或命令：

```bash
mise -E devops run setup
mise -E devops exec -- node --version
```

只查看当前环境解析出的工具路径：

```bash
mise env
mise which node
```

## 常用维护

列出仓库任务：

```bash
mise tasks
```

查看某个工具来自哪份配置：

```bash
mise ls
mise doctor
```

更新工具时先修改 `.mise.toml` 或 `.mise.devops.toml`，再执行：

```bash
mise install
mise -E devops install
```

不建议直接修改 mise 的全局安装目录来修正项目版本；项目需要的版本应写进仓库配置。

## 清理本地缓存

只在确认需要重置本地 mise 状态时执行：

```bash
rm -rf ~/.cache/mise
```

工具安装目录和用户配置也会影响其他项目。除非明确要删除全部 mise 环境，否则不要直接删除
`~/.local/share/mise` 或 `~/.config/mise`。
