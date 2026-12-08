# AI 提交与规范

![AI-assisted commit and commit conventions](assets/repo-foundry-ai-commit.svg)

repo-foundry 允许 AI 在仓库策略给定的候选中生成建议，并可通过 LeFthook 钩子让 AI 优先
决定 type 和 scope。emoji、允许的 type/scope 和最终校验仍由仓库配置负责；AI 失败时，
普通提交仍然可以完成。

## 提交消息格式

```text
<type>(<scope>): <gitmoji> <subject>
```

示例：

```text
feat(api): ✨ add health endpoint
fix(ui): 🐛 handle empty response
chore(🤖 ci): 🔧 update workflow
docs: 📝 refresh repository guide
```

- `type` 必填，来自 `policy.cjs`。
- `scope` 可选；多个 scope 使用逗号分隔。
- emoji 位于类型之后、subject 之前。
- 破坏性变更在 type 或 scope 后加 `!`，也可以在正文写 `BREAKING CHANGE`。

## AI 摘要如何参与提交

1. `prepare-commit-msg.sh` 通过可选凭据适配器准备模型密钥。
2. `commit.cjs` 读取暂存文件和差异。
3. 路径规则先计算命中的 type、scope 和候选值。
4. `CZG_AI_MANUAL_TYPE=1` 时，在 AI 前展示命中的 type；设置 `CZG_DEBUG=1` 后额外展示
   规则依据。选定后重新解析该 type 的全部规则。
5. 自动模式把路径命中的 type 作为 AI 候选；AI 根据差异建议 type、scope 和 subject。
6. 规则、AI 建议和用户覆盖按优先级合并成统一上下文。
7. czg 展示剩余问题并允许人工确认。
8. commitlint 在 `commit-msg` 阶段做最后一次 policy 校验，包括 type、scope 所有权、
   gitmoji 和 subject 长度。

当前 `.lefthook.yaml` 的 profile 设置 `CZG_NO_AI=1`，因此默认 `git commit` 不请求 AI，
也不加载 Bitwarden；它仍会先让用户确认 type，并在 czg 中保留 scope 选择。把 profile
改为 `CZG_NO_AI=0`，或直接运行 `CZG_NO_AI=0 node .report-foundry/commit/cli/commit.cjs`，
才会进入上面的 AI 流程。

AI 开启后，scope 只能使用最终 type 的菜单，不能借用其他 type 已占用的值。当前 profile
同时设置 `CZG_AI_MANUAL_TYPE=1`，因此 type 会先由前置选择器写入 `CZG_TYPE`；
`CZG_AI_TYPE_PRIORITY=ai` 保留在 profile 中，但不参与这次 type 决策。

AI 输入有差异长度和 subject 长度限制，完整实现位于
`.report-foundry/commit/ai/`。

## 配置 OpenAI 或 ChatGPT 兼容接口

下面的例子使用 OpenAI 的 ChatGPT API（`/v1/chat/completions`）和 `gpt-4o-mini` 模型：

```bash
export OPENAI_API_KEY="sk-..."

czg \
  --api-key="$OPENAI_API_KEY" \
  --api-endpoint="https://api.openai.com/v1" \
  --api-model="gpt-4o-mini"
```

运行一次后，czg 会把 API 参数写入本地配置。仓库的 AI 适配层会读取其中的
`openAIToken`、`apiEndpoint` 和 `apiModel`，因此不需要再维护一份重复配置。

如果只想在本次会话中使用原生 czg AI：

```bash
czg ai -N=3 -M="gpt-4o-mini"
```

`-N` 表示返回多个候选，`-M` 表示本次使用的模型；不带参数时读取本地 czg 配置。

> 不要把真实 API Key 写进 README、提交记录或脚本。命令中使用环境变量，避免密钥出现在
> shell history 和终端截图中。

## 本仓库的 AI 密钥来源

交互式 `git commit` 由 `.report-foundry/commit/cli/prepare-commit-msg.sh` 启动。当 AI 开启
且环境中没有密钥时，它会默认从 Bitwarden 的 `deepseek-key` 条目读取密钥并注入
`CZ_OPENAI_API_KEY`。当前 profile 设置 `CZG_NO_AI=1`，所以默认 `git commit` 会跳过这段
凭据读取。

如果 Bitwarden 未配置、解锁失败或条目不存在，脚本不会阻断提交，而是退回普通 czg 模式。
如果已经提供 `CZ_OPENAI_TOKEN` 或 `CZ_OPENAI_API_KEY`，脚本会跳过 Bitwarden。当前 profile
仍会因 `CZG_NO_AI=1` 跳过 AI；要在不修改 profile 的情况下使用环境中的密钥，可直接运行：

```bash
CZ_OPENAI_API_KEY="$OPENAI_API_KEY" CZG_NO_AI=0 \
  node .report-foundry/commit/cli/commit.cjs
```

如果把 profile 的 `CZG_NO_AI` 改为 `0`，则 `CZ_OPENAI_API_KEY="$OPENAI_API_KEY" git commit`
也会走 AI 流程。

AI 开启时，如果不使用 Bitwarden、但仍希望保留环境变量或 `.czrc` 配置：

```bash
CZG_CREDENTIAL_PROVIDER=none node .report-foundry/commit/cli/commit.cjs
```

此时 `commit.cjs` 会继续读取环境变量或 `.czrc` 中的 AI 配置；没有可用 Key 时退回普通
提交模式。也可以完全绕过钩子中的凭据准备，直接运行：

```bash
node .report-foundry/commit/cli/commit.cjs
```

当前 profile 已关闭 AI。若 profile 改为启用 AI，要临时关闭而不修改钩子，可直接运行：

```bash
CZG_NO_AI=1 node .report-foundry/commit/cli/commit.cjs
```

`CZG_NO_AI=0 git commit` 或 `CZG_NO_AI=1 git commit` 都不会覆盖 LeFthook 的硬编码值。

Git 本身不认识 `--no-ai`；需要交给 `commit.cjs` 的参数时，应直接运行
`node .report-foundry/commit/cli/commit.cjs --no-ai`，而不是把该参数传给 `git commit`。

## type 与 emoji

类型和 emoji 的唯一事实来源是
[.report-foundry/commit/policy.cjs](../.report-foundry/commit/policy.cjs)。

| type       | emoji | 用途                         |
| ---------- | ----- | ---------------------------- |
| `feat`     | ✨    | 新增功能                     |
| `fix`      | 🐛    | 修复缺陷                     |
| `docs`     | 📝    | 文档变更                     |
| `perf`     | ⚡️    | 性能优化                     |
| `refactor` | 💡    | 重构，不修复缺陷也不新增功能 |
| `style`    | 💄    | 不影响逻辑的格式调整         |
| `revert`   | ⏪    | 回滚之前的提交               |
| `test`     | ✅    | 新增或修正测试               |
| `chore`    | 🔧    | 杂项维护                     |

## scope

通用 scope：

| scope   | 用途            |
| ------- | --------------- |
| `api`   | API、接口或协议 |
| `ui`    | 界面和交互      |
| `utils` | 通用工具        |

按类型提供的补充 scope：

| type    | scope                                                          |
| ------- | -------------------------------------------------------------- |
| `chore` | `📦 packaging`、`🤖 ci`、`📝 logging`、`📦 deps`、`🔖 version` |
| `test`  | `e2eTest`、`unitTest`                                          |
| `docs`  | 默认不要求 scope                                               |

暂存路径也会参与 scope 计算，例如 `.github/**` 和 `.lefthook.yaml` 会触发
`chore(🤖 ci)`，依赖锁文件会触发 `chore(📦 deps)`。具体规则在 `policy.cjs` 的
`pathRules.rules` 中维护。

## 常用覆盖

```bash
# 手动指定类型和 scope
CZG_TYPE=docs CZG_SCOPE=api git commit

# 预填 subject 和正文
CZG_SUBJECT="更新文档" CZG_BODY="补充详细说明" git commit

# 标记破坏性变更
CZG_MARK_BREAKING=1 git commit

# 关闭路径规则自动填充
CZG_NO_RULES=1 git commit

# 直接运行 commit.cjs 时覆盖 AI 默认策略（此处改为中文）
CZG_AI_TYPE_PRIORITY=rule CZG_AI_SCOPE_PRIORITY=rule \
  CZG_AI_BILINGUAL=1 CZG_AI_MANUAL_TYPE=1 CZG_AI_MANUAL_SCOPE=1 \
  node .report-foundry/commit/cli/commit.cjs
```

通过 `git commit` 提交时，LeFthook 命令中的环境变量会覆盖调用 shell 的同名变量；如需改回
规则优先、切换语言或手动选择 type/scope，应修改 `.lefthook.yaml` 中 `prepare-commit-msg`
的 `env` 配置。

AI 优先确定 type 后，会重新解析该 type 下的全部路径规则，再计算 breaking、footer 和
scope。前置 type 选择器选定后也走同一条重解析流程。因此无论 type 来自 AI 还是用户，
都不会沿用冲突前第一条规则的默认值。

czg 的 scope 候选可以按 type 隔离，但 `defaultScope` 和 `skipQuestions` 都是全局单值。
正常 `commit.cjs` 流程会先固定 type，因此不会依赖 czg 动态重算；如果绕过该入口直接
运行 czg，改选 type 后 scope 菜单会切换，但 breaking/footer 的跳过状态不会重新计算。
完整限制和绕法见
[czg 静态配置限制](../.report-foundry/commit/README.md#czg-静态配置限制)。

其他常用参数：

| 变量                           | 作用                                               |
| ------------------------------ | -------------------------------------------------- |
| `CZG_AI_BILINGUAL=0/1/2`       | 语言模式：0 英文、1 中文、2 中英双语               |
| `CZG_AI_MANUAL_TYPE=1`         | AI 前使用前置 type 选择器，选完再请求 AI           |
| `CZG_AI_MANUAL_SCOPE=1`        | 即使已有 scope，也保留 scope 选择                  |
| `CZG_TYPE_MODE=all`            | 多 type 冲突时显示完整类型列表；单 type 仍自动选用 |
| `CZG_NO_SPINNER=1`             | 关闭等待动画                                       |
| `CZG_ISSUES="closes #12"`      | 预填 Issue 引用                                    |
| `CZG_NO_AI=1`                  | 完全跳过 AI 和凭据适配器                           |
| `CZG_CREDENTIAL_PROVIDER=none` | 只跳过凭据适配器，保留 AI 能力                     |

完整变量表和用法见 [提交环境变量](commit-env-vars.md)。

## 排障

查看当前暂存区解析结果：

```bash
node .commitlintrc.cjs
```

当前 profile 已设置 `CZG_DEBUG=1`，直接运行 `git commit` 即可查看 czg 启动前的规则匹配、
最终默认值和实际跳过项：

```bash
git commit
```

如果 profile 改回紧凑模式，可用
`CZG_DEBUG=1 node .report-foundry/commit/cli/commit.cjs` 做一次性诊断。

该输出会区分纯路径规则结果 `ruleResult` 和叠加 AI/环境变量后的 `final`，并列出每条
规则命中的文件、被排除的文件以及 `czgPrompt.skipQuestions`。

运行提交模块测试：

```bash
node --test .report-foundry/commit/tests
```

更多模块边界和规则字段见
[.report-foundry/commit/README.md](../.report-foundry/commit/README.md)。
