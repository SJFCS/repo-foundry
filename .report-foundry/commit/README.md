# czg 与 commitlint

相关文档：

- [AI 提交与规范](../../docs/ai-commit.md)

## 分层

提交逻辑按职责拆分，业务规则只维护一份：

| 层           | 位置                                                                                                             | 职责                                                |
| ------------ | ---------------------------------------------------------------------------------------------------------------- | --------------------------------------------------- |
| Policy       | `.report-foundry/commit/policy.cjs`                                                                              | types、emoji、scopes、Issue 前缀、路径规则、AI 策略 |
| Core         | `.report-foundry/commit/core/context.cjs`、`.report-foundry/commit/core/resolver.cjs`                            | 读取 staged 文件、路径匹配、scope 合并、默认值      |
| Workflow     | `.report-foundry/commit/core/workflow.cjs`                                                                       | 环境变量输入、AI 优先级、失败回退、统一上下文       |
| Adapter      | `.commitlintrc.cjs`、`.report-foundry/commit/adapters/czg.cjs`、`.report-foundry/commit/adapters/commitlint.cjs` | 转换 cz-git 配置并执行 commitlint 校验              |
| Presentation | `.report-foundry/commit/core/message.cjs`、`.report-foundry/commit/cli/spinner.cjs`                              | 组合最终提交消息、输出终端状态                      |
| Entry        | `.report-foundry/commit/cli/prepare-commit-msg.sh`、`.report-foundry/commit/cli/commit.cjs`                      | Git 钩子衔接、生成 AI 摘要、启动 czg                |
| Credential   | `.report-foundry/commit/cli/bitwarden.sh`                                                                        | 可选 Bitwarden 凭据适配器                           |
| Helper       | `.report-foundry/commit/cli/issue-github-czg.sh`                                                                 | 从 GitHub 选择 Issue 并写入 `CZG_ISSUES`            |

`.report-foundry/commit/cli/prepare-commit-msg.sh` 负责 Git 钩子衔接和选择凭据适配器，
`.report-foundry/commit/cli/bitwarden.sh` 负责读取 Bitwarden Key，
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
│   ├── message.cjs
│   ├── resolver.cjs
│   └── workflow.cjs
├── adapters/
│   ├── commitlint.cjs
│   └── czg.cjs
├── cli/
│   ├── bitwarden.sh
│   ├── commit.cjs
│   ├── issue-github-czg.sh
│   ├── prepare-commit-msg.sh
│   └── spinner.cjs
└── tests/
    ├── ai/
    ├── core/
    ├── commitlint.test.cjs
    ├── spinner.test.cjs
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
- `markBreaking`：`true` / `false` 自动回答破坏性变更。
- `defaultSubject`：描述输入框预置值。
- `skip`：额外跳过 `body`、`breaking`、`footer` 等问题。
- `typeMode`：`matched` 仅在多个不同 type 同时命中时询问并只显示命中 type；
  `all` 在同一冲突场景下显示完整类型列表。两者都不会让单 type 变成手动选择；
  显式 `CZG_TYPE` 仍然优先，`CZG_AI_MANUAL_TYPE=1` 可强制重新选择。
- `scopeMode`：`candidates`、`first` 或 `join`。多条同 type 规则都提供 scope 时生效；
  `first` 取第一个，`join` 自动合并，`candidates` 恢复 scope 问题并由用户选择。
- 多个不同 `type` 的规则同时命中时，第一条规则只提供默认 type，`type` 问题仍会显示；
  `CZG_TYPE` 可以显式跳过该选择。此时 subject 和自动 scope 不会跨 type 预填，各 type
  的 scope 候选分别保存到 `candidates.scopeByType`，切换 type 后只显示该 type 的 scope。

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

CZG_AI_TYPE_PRIORITY=ai git commit
CZG_AI_SCOPE_PRIORITY=ai git commit
CZG_AI_BILINGUAL=0 git commit
CZG_AI_FAST=0 git commit
CZG_AI_MANUAL_TYPE=1 git commit
CZG_NO_SPINNER=1 git commit
```

等待动画只在 TTY 中启用；重定向、CI 或设置 `CZG_NO_SPINNER=1` 时自动输出普通文字。

查看当前暂存区解析结果：

```bash
node .commitlintrc.cjs
```

运行测试：

```bash
node --test .report-foundry/commit/tests
```
