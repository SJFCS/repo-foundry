"use strict";

/**
 * 提交规范的唯一事实来源。
 *
 * 这里只描述规则，不读取 Git、不解析环境变量、不调用 AI，也不依赖 czg 或
 * commitlint。交互适配器负责把本文件转换成对应工具的配置。
 */

// -----------------------------------------------------------------------------
// 类型与 emoji
// -----------------------------------------------------------------------------
// 类型列表同时用于 czg 选择菜单、commitlint type-enum 和最终 emoji。
// value 是机器可读的约定；name 是交互菜单文案；emoji 由 message 模块写入 subject。
// https://github.com/ericrisco/rsc-harness/blob/2b316aab8a3d179e4e12db8cbd6f35c2e8f2c73b/skills/git-workflow/references/gitmoji.md
const types = [
  { value: "feat", name: "✨ feat:     新增功能", emoji: "✨" },
  { value: "fix", name: "🐛 fix:      修复缺陷", emoji: "🐛" },
  { value: "docs", name: "📝 docs:     文档变更", emoji: "📝" },
  { value: "perf", name: "⚡️ perf:     性能优化", emoji: "⚡️" },
  { value: "refactor", name: "💡 refactor: 重构代码，功能无关", emoji: "💡" },
  { value: "style", name: "💄 style:    不影响逻辑的格式调整", emoji: "💄" },
  { value: "revert", name: "⏪ revert:   回滚之前的提交", emoji: "⏪" },
  { value: "test", name: "✅ test:     新增或修正测试", emoji: "✅" },
  { value: "chore", name: "🔧 chore:    琐碎操作，杂项维护", emoji: "🔧" },
];

// -----------------------------------------------------------------------------
// Issue 与 scope 默认值
// -----------------------------------------------------------------------------
// issuePrefixHint 在 czg prompt 中使用；不要在适配器中重复拼接前缀列表。
const issuePrefixes = [
  { value: "closes", name: "closes:   关闭相关 ISSUE" },
  { value: "refs", name: "refs:     引用相关 ISSUE" },
];

const defaultScopes = [""];
// scopeOverrides 表示某些 type 下的专属 scope；值为空数组表示该 type 不接受 scope。
const defaultScopeOverrides = {
  chore: ["📦 packaging", "🤖 ci", "📝 logging", "📦 deps", "🔖 version"],
  test: ["e2eTest", "unitTest"],
  docs: ["design", "readme", "docs", "blogs", "changelog"],
};

/**
 * 按暂存区路径自动填充答案或跳过问题。
 *
 * files: 路径 glob，可写字符串或数组；! 开头表示排除
 * mode: all = 所有暂存文件都匹配；any = 任意一个文件匹配
 * type/scope: 自动填入答案，并跳过对应问题
 * markBreaking: true/false 自动回答破坏性变更
 * defaultSubject: subject 输入框的预置值
 */

// skip: 额外跳过的问题:
// - footerPrefix：关联动作，比如 closes、refs。
// - footer：具体的 Issue 内容，比如 #31, #34，或者完整的 closes #31, refs #34

// prefix 和 footer 是 Issue 引用的两个组成部分：
// closes  #31   ,  refs  #34
// └──┬─┘ └─┬─┘     └┬─┘ └─┬─┘
//  prefix footer  prefix footer

// skip: ["scope", "breaking", "footerPrefix", "footer"],

const pathRules = {
  // scopeMode 仅在至少两条同 type 规则提供 scope 时生效：
  // first 取第一个候选；join 自动合并；candidates 恢复 scope 问题，由用户手动选择。
  scopeMode: "candidates",
  rules: [
    {
      name: "docs",
      files: ["docs/**"],
      mode: "any",
      type: "docs",
      scope: "docs",
      defaultSubject: "更新文档",
      markBreaking: false,
      skip: ["scope", "breaking"],
    },
    {
      name: "changelog",
      files: ["CHANGELOG/**"],
      mode: "any",
      type: "docs",
      scope: "changelog",
      defaultSubject: "🎉 bump to <tag>",
      markBreaking: false,
      skip: ["scope", "footerPrefix"],
    },
    {
      name: "dependencies",
      files: [
        "package.json",
        "package-lock.json",
        "npm-shrinkwrap.json",
        "pnpm-lock.yaml",
        "yarn.lock",
        "bun.lock",
        "bun.lockb",
      ],
      mode: "all",
      type: "chore",
      scope: "📦 deps",
      defaultSubject: "更新依赖",
      markBreaking: false,
      skip: ["breaking"],
    },
    {
      name: "ci",
      files: [".github/**", ".lefthook.yaml"],
      mode: "all",
      type: "chore",
      scope: "🤖 ci",
      defaultSubject: "更新 CI 配置",
      markBreaking: false,
      skip: ["breaking"],
    },
    {
      // 覆盖 commitlint 入口及 .report-foundry/commit/ 下的提交模块。
      name: "commit-config",
      files: [".commitlintrc.cjs", ".report-foundry/commit/**"],
      mode: "all",
      type: "fix",
    },
  ],
};

module.exports = {
  types,
  issuePrefixes,
  issuePrefixHint: issuePrefixes.map(({ value }) => value).join(" / "),
  useEmoji: true,
  scopeEnumSeparator: ",",
  defaultScopes,
  defaultScopeOverrides,
  pathRules,
  // AI 配置只描述请求契约，真正的凭据读取和 HTTP 调用在 ai/ 与 workflow 中完成。
  ai: {
    diffLimit: 7800,
    subjectLimit: 65,
    subjectLimitThreshold: 90,
    defaultEndpoint: "https://api.openai.com/v1",
    defaultModel: "gpt-4o-mini",
    ignore: [],
  },
};
