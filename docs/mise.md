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
