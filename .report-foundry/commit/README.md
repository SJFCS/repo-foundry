# czg 与 commitlint

相关文档：

- [AI 提交与规范](../../docs/ai-commit.md)
- [提交环境变量](../../docs/commit-env-vars.md)

## 分层

提交逻辑按职责拆分，业务规则只维护一份：

| 层           | 位置                                                                                                             | 职责                                                 |
| ------------ | ---------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------- |
| Policy       | `.report-foundry/commit/policy.cjs`                                                                              | types、emoji、scopes、Issue 前缀、路径规则、AI 策略  |
| Core         | `.report-foundry/commit/core/context.cjs`、`.report-foundry/commit/core/resolver.cjs`                            | 读取 staged 文件、路径匹配、scope 合并、默认值       |
| Workflow     | `.report-foundry/commit/core/workflow.cjs`                                                                       | 环境变量输入、AI 优先级、失败回退、统一上下文        |
| Adapter      | `.commitlintrc.cjs`、`.report-foundry/commit/adapters/czg.cjs`、`.report-foundry/commit/adapters/commitlint.cjs` | 转换 cz-git 配置并执行 commitlint 校验               |
| Presentation | `.report-foundry/commit/core/message.cjs`、`.report-foundry/commit/core/spinner.cjs`                             | 组合最终提交消息、输出终端状态                       |
| Entry        | `.report-foundry/commit/cli/prepare-commit-msg.sh`、`.report-foundry/commit/cli/commit.cjs`                      | Git 钩子衔接、Bitwarden 凭据、生成 AI 摘要、启动 czg |
| Helper       | `.report-foundry/commit/cli/issue-github-czg.sh`                                                                 | 从 GitHub 选择 Issue 并写入 `CZG_ISSUES`             |

`.report-foundry/commit/cli/prepare-commit-msg.sh` 负责 Git 钩子衔接和读取 Bitwarden Key，
`.report-foundry/commit/cli/commit.cjs` 负责 AI 摘要与 czg 交互。

### 目录结构

```text
.report-foundry/commit/
├── README.md
├── policy.cjs
├── ai/
│   ├── client.cjs
│   ├── parser.cjs
│   └── prompt.cjs
├── core/
│   ├── context.cjs
│   ├── debug.cjs
│   ├── message.cjs
│   ├── resolver.cjs
│   ├── spinner.cjs
│   └── workflow.cjs
├── adapters/
│   ├── commitlint.cjs
│   └── czg.cjs
├── cli/
│   ├── commit.cjs
│   ├── issue-github-czg.sh
│   └── prepare-commit-msg.sh
└── tests/
    ├── ai/
    ├── core/
    ├── commitlint.test.cjs
    └── workflow.test.cjs
```

## 统一上下文

规则解析和 AI 生成都消费同一个对象：

```js
{
  staged: { files: [], diff: '' },
  rule: {
    matched: [],
    type: '',
    scope: [],
    subject: '',
    breaking: undefined
  },
  commit: {
    type: '',
    scope: '',
    subject: '',
    body: '',
    breaking: undefined,
    footer: ''
  },
  interaction: {
    typeInteractive: false,
    typeMode: 'matched',
    skip: [],
    candidates: {
      type: [],
      scope: [],
      scopeByType: {}
    },
    warnings: []
  }
}
```

AI 子进程通过单一 `CZG_COMMIT_CONTEXT` 环境变量把最终上下文交给 czg。用户覆盖仍使用
稳定、可读的 `CZG_*` 变量，但内部模块不再靠多个变量互相猜测状态。

## 修改规则

- 类型、emoji、默认 scope、Issue 前缀：`.report-foundry/commit/policy.cjs`
- 暂存路径自动填充：`.report-foundry/commit/policy.cjs` 的 `pathRules.rules`
- 路径匹配或 scope 合并：`.report-foundry/commit/core/resolver.cjs`
- AI Prompt：`.report-foundry/commit/ai/prompt.cjs`
- AI 返回校验：`.report-foundry/commit/ai/parser.cjs`
- AI、规则和用户覆盖的优先级：`.report-foundry/commit/core/workflow.cjs`
- czg 提示文案或 commitlint rules：`.report-foundry/commit/adapters/czg.cjs`、`.report-foundry/commit/adapters/commitlint.cjs`

路径规则字段：

- `files`：glob 字符串或数组，`!` 前缀表示排除。
- 规则匹配：任意一个暂存文件命中 `files` 且未被 `!` 排除，该规则就算命中，并参与
  type 和 scope 解析。
- `type` / `scope`：自动填入并跳过对应问题。
- `scope` 可以使用 `defaultScopeOverrides` 之外的自定义值；该映射只是默认菜单，
  不是强制白名单。
- `markBreaking`：同 type 的所有显式值一致时自动回答；同时出现 `true/false` 时恢复询问。
  `true` 默认保留破坏性说明问题，除非所有声明 `true` 的规则都跳过 `breaking`。
- `defaultSubject`：描述输入框预置值。
- `skip`：同 type 规则取并集；但 `markBreaking: false` 会同时跳过两个 breaking 问题。
- `typeMode`：`matched` 仅在多个不同 type 同时命中时询问并只显示命中 type；
  `all` 在同一冲突场景下显示完整类型列表。两者都不会让单 type 变成手动选择；
  显式 `CZG_TYPE` 仍然优先，`CZG_AI_MANUAL_TYPE=1` 可强制重新选择。
- `scopeMode`：`candidates`、`first` 或 `join`。多条同 type 规则都提供 scope 时生效；
  `first` 取第一个，`join` 自动合并，`candidates` 恢复 scope 问题并由用户选择。
- 多个不同 `type` 的规则同时命中时，第一阶段不采用任何 type 专属的 breaking/subject/scope
  默认值。最终 type 确定后会重新解析该 type 下的全部规则，因此 AI type 优先、显式
  `CZG_TYPE` 和普通唯一 type 都能得到正确的 breaking/footer 状态。
- 如果最终 type 仍需用户选择，则不会猜 breaking/footer 默认值，相关问题上交人工确认。

排除规则的完整示例：

```js
{
  name: "frontend",
  files: ["src/**", "!src/generated/**"],
  type: "feat",
  scope: "ui"
}
```

只要存在一个暂存文件命中 `src/**` 且不在 `src/generated/**`，规则就命中。仅暂存
`src/generated/**` 下的文件不会命中；同时暂存普通源码和生成文件时仍然命中。

## 常用覆盖

```bash
CZG_TYPE=docs CZG_SCOPE=api git commit
CZG_SUBJECT="更新文档" CZG_BODY="补充详细说明" git commit
CZG_MARK_BREAKING=1 git commit
CZG_NO_RULES=1 git commit
CZG_SCOPE_MODE=first git commit
CZG_TYPE_MODE=all git commit

CZG_NO_SPINNER=1 git commit
```

AI 优先级已由 `.lefthook.yaml` 的 `prepare-commit-msg` 命令默认启用，type 和 scope
均为 `ai`，同时默认启用中英双语并直接采用 AI 选择的 type。直接运行 `commit.cjs` 时可
按需覆盖这些策略：

```bash
# 规则优先、中文、手动选择 type/scope
CZG_AI_TYPE_PRIORITY=rule CZG_AI_SCOPE_PRIORITY=rule \
  CZG_AI_BILINGUAL=1 CZG_AI_MANUAL_TYPE=1 CZG_AI_MANUAL_SCOPE=1 \
  node .report-foundry/commit/cli/commit.cjs
```

通过 `git commit` 提交时，LeFthook 命令中的环境变量会覆盖调用 shell 的同名变量；如需改回
规则优先、切换语言或手动选择 type/scope，应修改 `.lefthook.yaml` 中 `prepare-commit-msg`
的 `env` 配置。

等待动画只在 TTY 中启用；重定向、CI 或设置 `CZG_NO_SPINNER=1` 时自动输出普通文字。

查看当前暂存区解析结果：

```bash
node .commitlintrc.cjs
```

查看 czg 启动前的规则命中与最终上下文：

```bash
CZG_DEBUG=1 git commit
```

调试输出写入 stderr，包含每条规则命中和排除的文件、纯规则结果、AI/环境变量覆盖后的
最终值、交互 skip 以及实际 `czgPrompt.skipQuestions`。输出不会包含 diff、AI Key、
Bitwarden 会话或完整内部上下文。

运行测试：

```bash
node --test .report-foundry/commit/tests
```
