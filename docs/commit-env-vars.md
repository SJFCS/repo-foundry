# 提交环境变量

本文列出 `.report-foundry/commit` 提交流程会读取的环境变量、默认值和常见用法。实现入口是
`.report-foundry/commit/cli/prepare-commit-msg.sh` 和
`.report-foundry/commit/cli/commit.cjs`。

## 覆盖顺序

理解变量作用前，先确认覆盖顺序：

1. 显式 `CZG_TYPE`、`CZG_SCOPE`、`CZG_SUBJECT`、`CZG_BODY` 优先级最高。
2. `CZG_AI_*_PRIORITY=ai` 时，允许 AI 覆盖路径规则给出的 type/scope。
3. 否则路径规则优先；没有有效结果时再使用 AI 结果。
4. `CZG_AI_MANUAL_TYPE=1` 会在 AI 前选定 type，再按该 type 重新解析规则；显式 `CZG_TYPE`
   仍然优先。
5. `CZG_AI_MANUAL_SCOPE=1` 不会清空当前 scope，只会重新打开 scope 问题并保留当前默认值。
6. 最终消息仍由 commitlint 校验，任何变量都不能绕过 type、scope 所有权、gitmoji 和
   subject 长度检查。

> **LeFthook 注意**：`.lefthook.yaml` 的 `prepare-commit-msg.env` 会覆盖调用 shell 中的
> 同名变量。当前钩子固定设置了 `CZG_AI_TYPE_PRIORITY`、`CZG_AI_SCOPE_PRIORITY`、
> `CZG_AI_BILINGUAL`、`CZG_AI_MANUAL_TYPE`、`CZG_AI_MANUAL_SCOPE`、`CZG_DEBUG` 和
> `CZG_NO_AI`。当前值为 `CZG_NO_AI=1`、`CZG_DEBUG=1`、type/scope 优先级均为 `ai`、
> 语言模式为中文，并启用手动 type/scope。要修改 `git commit` 的默认值应编辑
> `.lefthook.yaml`；一次性覆盖可直接运行 `commit.cjs`。

## 基础字段

| 变量                | 默认值       | 取值                               | 作用                                                  |
| ------------------- | ------------ | ---------------------------------- | ----------------------------------------------------- |
| `CZG_TYPE`          | 未设置       | `policy.types` 中的 type           | 显式指定 type，优先于 AI 和路径规则                   |
| `CZG_SCOPE`         | 未设置       | 单个 scope，或逗号分隔的多个 scope | 显式指定 scope，优先于 AI 和路径规则                  |
| `CZG_SUBJECT`       | 未设置       | 任意单行文本                       | 显式指定 subject；设置后会跳过 AI 生成                |
| `CZG_BODY`          | 未设置       | 任意多行文本                       | 显式指定正文；AI 仍可运行，但不会覆盖这里提供的正文   |
| `CZG_MARK_BREAKING` | 未设置       | `0` / `1`                          | `1` 标记破坏性变更，`0` 明确不标记                    |
| `CZG_ISSUES`        | 未设置       | 例如 `closes #12`、`refs #34`      | 预填 Issue footer，并跳过 footer 相关重复问题         |
| `CZG_NO_RULES`      | `0`          | `0` / `1`                          | `1` 禁用路径规则自动填充                              |
| `CZG_TYPE_MODE`     | `matched`    | `matched` / `all`                  | 多个不同 type 冲突时显示命中类型或完整类型列表        |
| `CZG_SCOPE_MODE`    | `candidates` | `candidates` / `first` / `join`    | 同 type 多规则都提供 scope 时，恢复候选、取首个或合并 |

## AI 行为

| 变量                    | 代码默认 | 当前 LeFthook | 取值            | 作用                                             |
| ----------------------- | -------- | ------------- | --------------- | ------------------------------------------------ |
| `CZG_AI_TYPE_PRIORITY`  | `rule`   | `ai`          | `ai` / `rule`   | `ai` 时优先采用 AI 选择的 type                   |
| `CZG_AI_SCOPE_PRIORITY` | `rule`   | `ai`          | `ai` / `rule`   | `ai` 时优先采用 AI 选择的 scope                  |
| `CZG_AI_MANUAL_TYPE`    | `0`      | `1`           | `0` / `1`       | `1` 时在 AI 前使用前置 type 选择器并重新解析规则 |
| `CZG_AI_MANUAL_SCOPE`   | `0`      | `1`           | `0` / `1`       | `1` 时即使已有 scope 也保留 scope 选择           |
| `CZG_AI_BILINGUAL`      | `2`      | `1`           | `0` / `1` / `2` | 语言模式：`0` 英文、`1` 中文、`2` 中英双语       |
| `CZG_NO_AI`             | `0`      | `1`           | `0` / `1`       | `1` 完全跳过 AI 和凭据适配器                     |
| `CZ_ALL_CHANGE_MODE`    | `0`      | 未设置        | `0` / `1`       | `1` 把工作区变更也纳入 AI diff，而非只看暂存区   |

补充说明：

- type 的最终顺序是：`CZG_TYPE` > AI（仅 `CZG_AI_TYPE_PRIORITY=ai`）> 路径规则 > AI 回退。
- 自动 AI 模式下，只要路径规则命中了 type，AI 的候选就限制在命中 type 内；只有完全
  没有规则命中时才回退到完整 `policy.types`。
- scope 的最终顺序是：`CZG_SCOPE` > AI（仅 `CZG_AI_SCOPE_PRIORITY=ai`）> 路径规则 > AI 回退。
- `CZG_AI_MANUAL_TYPE=1` 会先展示路径规则命中的 type；设置 `CZG_DEBUG=1` 后额外展示
  规则、scope、breaking 和文件依据。选中后把 type 固定下来，再按该 type 重新解析
  scope/breaking/footer，最后才请求 AI 和启动 czg。显式 `CZG_TYPE` 仍优先，不会弹
  前置选择器。
- `CZG_AI_MANUAL_SCOPE=1` 只恢复 scope 交互问题，不会丢弃已经选出的值。
- `CZG_AI_BILINGUAL` 同时兼容 `en` / `english`、`zh` / `chinese`、`bilingual`。
- 当前 LeFthook profile 设置了 `CZG_NO_AI=1`，因此 AI 请求和凭据适配器都会跳过；
  `CZG_AI_TYPE_PRIORITY`、`CZG_AI_SCOPE_PRIORITY` 和 `CZG_AI_BILINGUAL` 虽然仍在
  `env` 中，但不会生效。`CZG_AI_MANUAL_TYPE` 和 `CZG_AI_MANUAL_SCOPE` 仍会控制交互。
- `CZG_AI_MANUAL_TYPE=1` 会先把选择结果写入 `CZG_TYPE`；显式 type 优先于
  `CZG_AI_TYPE_PRIORITY`，所以启用手动 type 时，AI type 优先级不参与最终 type 决策。
- AI subject 的字符上限来自 `policy.ai.subjectLimit`，当前为 65。双语模式会明确告诉模型：
  英文标题、中文标题、空格和标点的总长度都不能超过该上限。最终 commitlint 会再次检查，
  并忽略 subject 前面的 gitmoji 后计算长度。

### 前置 type 选择

`CZG_AI_MANUAL_TYPE=1` 且未设置 `CZG_TYPE` 时，`commit.cjs` 会在请求 AI 和启动 czg 前
绘制 type 选择器：

- 候选项默认来自当前暂存区命中的路径规则；没有规则命中或发生完整列表冲突时展示全部
  policy type。
- 默认紧凑模式只展示 type；设置 `CZG_DEBUG=1` 后才展示规则名、scope、breaking 行为以及
  命中文件。
- 使用 `↑` / `↓` 或 `j` / `k` 移动，`1`–`9` 快速定位，Enter 确认，Esc 或 Ctrl-C 取消。
- 选中结果写入内部 `CZG_TYPE`，随后重新解析该 type 的 scope、breaking、footer 和 skip。
- 显式设置 `CZG_TYPE` 时不再弹出选择器。
- 非 TTY 环境无法接收方向键，会采用当前默认 type，并输出 `[commit-type]` 提示，避免提交
  钩子挂起。

## 凭据与 Bitwarden

| 变量                      | 默认值           | 取值                 | 作用                                          |
| ------------------------- | ---------------- | -------------------- | --------------------------------------------- |
| `CZ_OPENAI_TOKEN`         | 未设置           | API Token            | 最高优先级的 AI 凭据                          |
| `CZ_OPENAI_API_KEY`       | 未设置           | API Key              | AI 凭据；`CZ_OPENAI_TOKEN` 未设置时使用       |
| `CZG_CREDENTIAL_PROVIDER` | `bitwarden`      | `bitwarden` / `none` | 选择本地凭据适配器；`none` 只跳过 Bitwarden   |
| `CZG_BITWARDEN_ACCOUNT`   | `$USER`          | Keychain account     | Bitwarden 主密码对应的 macOS Keychain account |
| `CZG_BITWARDEN_SERVICE`   | `bw-duriantouch` | Keychain service     | Bitwarden 主密码对应的 macOS Keychain service |
| `CZG_BITWARDEN_ITEM`      | `deepseek-key`   | 条目名称             | 从 Bitwarden 读取 AI Key 的条目名             |
| `CZG_BITWARDEN_FIELD`     | `key`            | 自定义字段名         | 从 Bitwarden 条目中读取的字段名               |

环境变量中已有 `CZ_OPENAI_TOKEN` 或 `CZ_OPENAI_API_KEY` 时，不会读取 Bitwarden。没有环境密钥
且未设置 `CZG_NO_AI=1` 时，默认尝试从 Bitwarden 读取；读取失败只会回退到普通 czg，不会阻断
提交。仓库本地 `.czrc` 的 `openAIToken` 也可以作为兜底来源。

## 终端、调试与内部变量

| 变量                 | 代码默认 | 当前 LeFthook | 作用                                                      |
| -------------------- | -------- | ------------- | --------------------------------------------------------- |
| `CZG_NO_SPINNER`     | `0`      | 未设置        | `1` 禁用等待动画，改为普通状态行                          |
| `NO_COLOR`           | 未设置   | 未设置        | 只要存在就禁用状态行 ANSI 颜色                            |
| `TERM=dumb`          | 未设置   | 未设置        | 禁用终端动画和控制序列                                    |
| `CZG_DEBUG`          | 未设置   | `1`           | `1` 时在每次启动 czg 前输出规则匹配和最终上下文诊断       |
| `COMMITLINT_DEBUG`   | 未设置   | 未设置        | `1` 时让 `.commitlintrc.cjs` 输出精简的提交上下文诊断信息 |
| `CZG_COMMIT_CONTEXT` | 内部生成 | 内部生成      | AI 流程传给 czg 的序列化统一上下文；普通用户不应手动设置  |

### czg 启动前诊断

`.report-foundry/commit/cli/commit.cjs` 会在 `CZG_DEBUG=1` 时，于真正启动 czg 前把诊断
快照写入 stderr。当前 LeFthook profile 已设置 `CZG_DEBUG=1`，直接运行 `git commit` 即可
看到诊断：

```bash
git commit
```

如果需要关闭诊断，应编辑 `.lefthook.yaml` 的 `env`，或直接运行
`CZG_DEBUG=0 node .report-foundry/commit/cli/commit.cjs`。LeFthook 的 `env` 会覆盖调用
shell 中的同名变量，因此 `CZG_DEBUG=0 git commit` 不会覆盖当前 profile。

主要字段：

- `phase`：启动时走到了哪条路径，例如 `no-ai-flag`、`rules-no-key`、
  `rules-empty-diff`、`rules-ai-error` 或 `ai-enriched`。
- `environment`：本次实际生效的 `CZG_*` 提交变量白名单；不会输出 AI Key、Bitwarden
  会话、完整内部上下文或 diff。
- `rules`：每条路径规则是否命中、命中的文件、被排除的文件、include/exclude glob 和规则
  默认值。
- `ruleResult`：完全不考虑环境变量和 AI 时，纯路径规则得到的 type/scope/subject。
- `final`：叠加显式变量和 AI 后，真正交给 czg 的默认提交字段。
- `interaction`：type/scope 候选、是否需要人工选择以及内部 skip 集合。
- `czgPrompt.skipQuestions`：最终生效的跳过问题列表，包含 footer 自动跳过项。

如果仍看到不该出现的 breaking 问题，先在该输出中确认 `czgPrompt.markBreaking`、
`final.breaking` 和
`czgPrompt.skipQuestions`，再对照 `rules[].skip` 与 `rules[].markBreaking` 定位来源。

## 常用示例

### 显式指定字段

```bash
CZG_TYPE=docs CZG_SCOPE=docs CZG_SUBJECT="更新文档" git commit
```

如果同时提供 `CZG_BODY`，正文也会直接使用该值：

```bash
CZG_SUBJECT="更新文档" CZG_BODY="补充迁移步骤" git commit
```

### 关闭 AI 或凭据适配

当前 LeFthook profile 已设置 `CZG_NO_AI=1`，所以 `git commit` 默认已跳过 AI 和凭据
适配器。若要在不改钩子的情况下显式关闭 AI，可直接运行：

```bash
CZG_NO_AI=1 node .report-foundry/commit/cli/commit.cjs
```

当 AI 开启时，如果不读取 Bitwarden、但仍允许从环境变量或 `.czrc` 读取 AI 配置：

```bash
CZG_CREDENTIAL_PROVIDER=none node .report-foundry/commit/cli/commit.cjs
```

### 直接运行 commit.cjs，一次性覆盖 AI 默认策略

```bash
CZG_AI_TYPE_PRIORITY=ai \
CZG_AI_SCOPE_PRIORITY=ai \
CZG_AI_MANUAL_TYPE=1 \
CZG_AI_MANUAL_SCOPE=1 \
CZG_AI_BILINGUAL=1 \
node .report-foundry/commit/cli/commit.cjs
```

上例会优先采用 AI 建议，但 type 和 scope 都保留人工确认，并使用中文输出。

### 修改 `git commit` 的默认行为

编辑 `.lefthook.yaml` 的 `prepare-commit-msg.env`：

```yaml
env:
  # 0：紧凑模式；1：启动前诊断并展示 type 选择详情
  CZG_DEBUG: "1"
  # 0：启用 AI；1：完全跳过 AI 和凭据适配器
  CZG_NO_AI: "1"
  # ai：优先采用 AI；rule：优先采用路径规则
  CZG_AI_TYPE_PRIORITY: ai
  CZG_AI_SCOPE_PRIORITY: ai
  # 0：英文；1：中文；2：中英双语
  CZG_AI_BILINGUAL: "1"
  # 1：AI 前使用前置选择器人工确认 type
  CZG_AI_MANUAL_TYPE: "1"
  # 1：保留 scope 人工选择
  CZG_AI_MANUAL_SCOPE: "1"
```

上例与当前 profile 一致。修改后，后续交互式 `git commit` 都会使用新的钩子默认值；
只要 `CZG_NO_AI` 仍为 `"1"`，AI 优先级和语言设置就不会生效。
