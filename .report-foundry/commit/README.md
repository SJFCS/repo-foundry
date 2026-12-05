# czg 与 commitlint

相关文档：

- [AI 提交摘要](../../README.md#ai-提交摘要可选)
- [Lefthook 提交钩子](../../docs/lefthook.md)

## 分层

提交逻辑按四层拆分，业务规则只维护一份：

| 层       | 位置                                                                                           | 职责                                                |
| -------- | ---------------------------------------------------------------------------------------------- | --------------------------------------------------- |
| Policy   | `.report-foundry/commit/policy.cjs`                                                            | types、emoji、scopes、Issue 前缀、路径规则、AI 策略 |
| Core     | `.report-foundry/commit/context.cjs`、`.report-foundry/commit/resolver.cjs`                    | 读取 staged 文件、路径匹配、scope 合并、默认值      |
| Workflow | `.report-foundry/commit/workflow.cjs`                                                          | 环境变量输入、AI 优先级、失败回退、统一上下文       |
| Adapter  | `.commitlintrc.cjs`、`.report-foundry/commit/czg.cjs`、`.report-foundry/commit/commitlint.cjs` | 转换 cz-git 配置并执行 commitlint 校验              |

`.report-foundry/commit/prepare-commit-msg.sh` 负责准备 Bitwarden 环境并显示等待动画，
`.report-foundry/commit/commit.cjs` 负责 AI 摘要与 czg 交互。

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
    skip: [],
    candidates: {},
    warnings: []
  }
}
```

AI 子进程通过单一 `CZG_COMMIT_CONTEXT` 环境变量把最终上下文交给 czg。用户覆盖仍使用
稳定、可读的 `CZG_*` 变量，但内部模块不再靠多个变量互相猜测状态。

## 修改规则

- 类型、emoji、默认 scope、Issue 前缀：`.report-foundry/commit/policy.cjs`
- 暂存路径自动填充：`.report-foundry/commit/policy.cjs` 的 `pathRules.rules`
- 路径匹配或 scope 合并：`.report-foundry/commit/resolver.cjs`
- AI Prompt：`.report-foundry/commit/ai/prompt.cjs`
- AI 返回校验：`.report-foundry/commit/ai/parser.cjs`
- AI、规则和用户覆盖的优先级：`.report-foundry/commit/workflow.cjs`
- czg 提示文案或 commitlint rules：`.report-foundry/commit/czg.cjs`、`.report-foundry/commit/commitlint.cjs`

路径规则字段：

- `files`：glob 字符串或数组，`!` 前缀表示排除。
- `mode`：`all` 要求全部暂存文件命中，`any` 允许任意文件命中。
- `type` / `scope`：自动填入并跳过对应问题。
- `markBreaking`：`true` / `false` 自动回答破坏性变更。
- `defaultSubject`：描述输入框预置值。
- `skip`：额外跳过 `body`、`breaking`、`footer` 等问题。
- `scopeMode`：`candidates`、`first` 或 `join`，控制多条规则命中时的 scope 行为。

## 常用覆盖

```bash
CZG_TYPE=docs CZG_SCOPE=api git commit
CZG_SUBJECT="更新文档" CZG_BODY="补充详细说明" git commit
CZG_MARK_BREAKING=1 git commit
CZG_NO_RULES=1 git commit
CZG_SCOPE_MODE=first git commit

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
