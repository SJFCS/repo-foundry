# 调研 Prek

lefthook 支持 `stage_fixed` 但一直有些小问题
`stage_fixed`: Prek 0.6.0 引入支持 看起来安全性能好一些
Prek 没有 Lefthook 的 interactive: true 配置项，强依赖，所以无法使用这个工具只能观望
Prek 对 Monorepo 支持功能比较多 lefthook 按照目录配置也很清晰，单 Prek 支持 Workspace
Lefthook+mise+pre-commit=Prek ，但显然 Prek 目前无法做到
从配置灵活性上我更喜欢 Lefthook

## 当前用法

项目不再维护独立的 `.pre-commit-config.yaml`。Prek 的内置 Hook 清单内嵌在
`.lefthook.yaml` 的 `PREK_BUILTIN_CONFIG` 中，由 Lefthook 调用一次
`prek run` 执行全部内置 Hook，并通过 `/dev/stdin` 把配置传给 Prek。

手动运行全部内置检查：

```bash
lefthook run pre-commit --command prek
```

由于没有独立的 pre-commit 配置文件，不能直接在仓库根目录裸跑
`prek run end-of-file-fixer`；需要先由 Lefthook 注入 `PREK_BUILTIN_CONFIG`。

| 维度               | Prek 0.6.0                                                      | Lefthook                                       | 长板                     |
| ------------------ | --------------------------------------------------------------- | ---------------------------------------------- | ------------------------ |
| 核心定位           | Hook 框架、工具环境管理器                                       | 通用 Git Hook 编排器                           | 定位不同                 |
| Git Hook 生命周期  | `install`、`uninstall`、多种 stage                              | `install`、`uninstall`、多种 Git Hook          | 基本持平                 |
| 配置格式           | pre-commit YAML、`prek.toml`、`pyproject.toml`、`Cargo.toml`    | YAML、TOML、JSON                               | Prek 更贴近项目 manifest |
| pre-commit 生态    | **原生兼容 pre-commit 配置和 hooks**                            | 不兼容其配置格式，需要迁移                     | Prek                     |
| Hook 工具安装      | **管理 Python、Node、Go、Rust、Ruby、Bun、Deno、mise 等工具链** | 不负责安装这些工具                             | Prek                     |
| Hook 环境复用      | 跨 hooks 共享环境和工具链                                       | 主要负责执行外部命令                           | Prek                     |
| 内置 Hook          | Rust 实现常见 hooks，支持 `repo: builtin`                       | 主要调用外部工具                               | Prek                     |
| 文件筛选           | `files`、`exclude`、glob、目录过滤                              | glob、exclude、file\_types、files              | 各有优势                 |
| 自定义文件列表     | 以候选文件和过滤规则为主                                        | **可执行任意命令生成** `{files}`               | Lefthook                 |
| staged 文件        | 原生支持 staged 文件运行                                        | `{staged_files}`                               | 基本持平                 |
| push 文件          | 有 pre-push stage 和相关文件处理                                | `{push_files}` **可直接获取待推送文件**        | Lefthook                 |
| 并行执行           | Hook priority、workspace 项目并发                               | **命令级 parallel、group 级 parallel**         | Lefthook 编排更灵活      |
| 顺序工作流         | priority、groups                                                | **piped group，可串联命令并传递输出**          | Lefthook                 |
| Monorepo           | **原生 workspace、多项目配置、文件作用域隔离**                  | 可通过 root、配置拆分等方式组织                | Prek                     |
| 自动修复暂存       | `stage_fixed` **有匹配 staged 文件的严格约束**                  | `stage_fixed` 自动对筛选出的文件执行 `git add` | Prek                     |
| 手动运行           | `prek run`、指定 stage、项目、Hook、文件                        | `lefthook run`、指定 Hook                      | 各有侧重                 |
| CI / 非 Git 工作流 | Hook groups 可复用为 lint、CI 等任务组                          | 可直接运行配置中的 Hook 和 jobs                | 都能做                   |
| 脚本执行           | local hooks、shell adapters                                     | **独立 scripts、runner、命令和脚本混合编排**   | Lefthook                 |
| 交互式命令         | 不是主要设计方向                                                | `interactive`**、**`use_stdin`                 | Lefthook                 |
| 配置继承           | 以项目配置和 workspace 组织为主                                 | `extends`**、remote configs 等配置组合能力**   | Lefthook                 |
