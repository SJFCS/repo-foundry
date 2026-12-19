# mise 多环境与工具安装

## 配置分层

| 入口                     | 作用                                           |
| ------------------------ | ---------------------------------------------- |
| `.mise.toml`             | 所有环境共用的工具版本和任务入口               |
| `.mise.devops.toml`      | `devops` 环境补充的工具，例如 Node、Go、Python |
| `-E devops` / `MISE_ENV` | 选择 `devops` 环境并加载对应文件               |

环境文件是主配置的**叠加与覆盖**。选择 `devops` 时，`.mise.toml` 中的基础工具仍然有效，
不会因为切换环境而丢失。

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

## 格式化与检查

仓库级格式化与检查由 mise 任务统一提供，输入范围为已跟踪文件及未被忽略的新增文件：

```bash
mise run format
mise run lint
```

`mise run format` 按文件类型格式化并自动修复可修复问题，`mise run lint` 只检查、不修改文件。
两个入口都按文件类型拆成子任务，可按需单独运行：

```bash
mise run format:markdown
mise run lint:biome
```

Lefthook 的暂存文件钩子复用同一组命令和参数；调整格式化或检查规则时，应同步修改 `.mise.toml`
与 `.lefthook.yaml`。

## Vale 样式同步

Vale 本体由 mise 管理，Elastic 和 TechTerms 包则通过 `vale sync` 安装到 `.vale/styles/`。
`mise run setup` 会自动执行同步；手动更新包时运行：

```bash
mise exec -- vale sync
```

同步生成的包目录不会提交，仓库只保留 `.vale/styles/RepoFoundry/` 中的本地规则和
`.vale/styles/config/vocabularies/Base/` 中的仓库工具名。
