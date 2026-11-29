const { defineConfig, definePrompt } = require('cz-git')

const selectedIssues = (process.env.CZG_ISSUES || '').trim()
const skipScope = process.env.CZG_SKIP_SCOPE === '1'

function repeatIssuePrefix({ defaultMessage, footer }) {
    if (!defaultMessage) return defaultMessage

    const issueFooter =
        footer || (selectedIssues ? `\n\n${selectedIssues.trim()}` : '')
    if (!issueFooter) return defaultMessage

    const plain = issueFooter.replace(/\x1b\[[0-9;]*m/g, '')
    const match = plain.match(/(?:^|\n)\s*([^\s#]\S*)\s+(?=#\d)/)
    if (!match) {
        return footer ? defaultMessage : `${defaultMessage}${issueFooter}`
    }

    const prefix = match[1]
    const updatedFooter = issueFooter.replace(
        /(#\d+)(?:[,;]\s*|\s+)(?=#\d)/g,
        `$1, ${prefix} `
    )
    if (footer) {
        return updatedFooter === footer
            ? defaultMessage
            : defaultMessage.replace(footer, updatedFooter)
    }
    return `${defaultMessage}${updatedFooter}`
}

// https://github.com/ericrisco/rsc-harness/blob/2b316aab8a3d179e4e12db8cbd6f35c2e8f2c73b/skills/git-workflow/references/gitmoji.md
const types = [
    { value: 'feat', name: '✨ feat:     新增功能', emoji: '✨' },
    { value: 'fix', name: '🐛 fix:      修复缺陷', emoji: '🐛' },
    { value: 'docs', name: '📝 docs:     文档变更', emoji: '📝' },
    { value: 'perf', name: '⚡️ perf:     性能优化', emoji: '⚡️' },
    { value: 'refactor', name: '💡 refactor: 重构代码，既不修复缺陷也不新增功能', emoji: '💡' },
    { value: 'style', name: '💄 style:    不影响逻辑的格式调整', emoji: '💄' },
    { value: 'revert', name: '⏪ revert:   回滚之前的提交', emoji: '⏪' },
    { value: 'test', name: '✅ test:     新增或修正测试', emoji: '✅' },
    { value: 'chore', name: '🔧 chore:    琐碎操作，杂项维护', emoji: '🔧' },
]

const issuePrefixes = [
    { value: 'closes', name: 'closes:   关闭相关 ISSUE' },
    { value: 'refs', name: 'refs:     引用相关 ISSUE' },
]
const issuePrefixHint = issuePrefixes.map(({ value }) => value).join(' / ')

const prompt = definePrompt({
    alias: { fd: 'docs: fix typos' },
    messages: {
        type: '选择本次提交的变更类型：',
        scope: '选择本次变更的组件/范围（可选）：',
        customScope: '输入本次变更的组件/范围：',
        subject: '简要描述本次变更（使用祈使句）：\n',
        body: '补充详细的变更说明（可选），使用 "|" 换行：\n',
        markBreaking: '是否包含破坏性变更？（在 Commit Header 中添加 !，默认 N）',
        breaking: '请列出破坏性变更（可选），使用 "|" 换行：\n',
        footerPrefixesSelect: `选择关联的 ISSUE 前缀（可选，比如：${issuePrefixHint}）：`,
        customFooterPrefix: '输入 ISSUE 前缀：',
        footer: '关联的 ISSUE（可选，格式如 closes #31支持多个, refs #34；留空跳过）：\n',
        generatingByAI: '正在通过 AI 生成提交描述...',
        generatedSelectByAI: '选择 AI 生成的提交描述：',
        confirmCommit: '确认使用以上提交信息吗？',
    },
    types,
    useEmoji: true,
    emojiAlign: 'center',
    useAI: false,
    aiNumber: 1,
    themeColorCode: '',
    scopes: ["api", "ui", "utils"],
    scopeOverrides: {
        chore: ["📦 packaging", "🤖 ci", "📝 logging", "📦 deps", "🔖 version"],
        test: ["e2eTest", "unitTest"],
        docs: [],
        // feat、fix 等未在此定义的 type，仍使用上面的通用 scopes
    },
    enableMultipleScopes: true,
    scopeEnumSeparator: ',',
    allowCustomScopes: true,
    allowEmptyScopes: true,
    customScopesAlign: 'top',
    customScopesAlias: '自定义',
    emptyScopesAlias: '跳过',
    upperCaseSubject: null,
    markBreakingChangeMode: true,
    // 不再根据 commit type 强制显示描述问题
    allowBreakingChanges: [],
    // allowBreakingChanges: ['feat', 'fix'],
    // allowMarkBreaking: ['feat', 'fix'], // https://github.com/Zhengqbbb/cz-git/issues/269
    breaklineNumber: 100,
    breaklineChar: '|',
    skipQuestions: [
        ...(skipScope ? ['scope'] : []),
        ...(selectedIssues ? ['footerPrefix', 'footer'] : []),
    ],
    issuePrefixes,
    customIssuePrefixAlign: 'top',
    emptyIssuePrefixAlias: '跳过',
    customIssuePrefixAlias: '自定义',
    allowCustomIssuePrefix: true,
    allowEmptyIssuePrefix: true,
    confirmColorize: true,
    maxHeaderLength: Infinity,
    maxSubjectLength: Infinity,
    minSubjectLength: 0,
    defaultBody: '',
    defaultIssues: selectedIssues,
    defaultScope: '',
    defaultSubject: '',
    formatMessageCB: repeatIssuePrefix,
})

module.exports = defineConfig({
    rules: {
        'type-enum': [2, 'always', types.map(({ value }) => value)],
        'type-empty': [2, 'never'],
        'subject-empty': [2, 'never'],
    },
    prompt,
})
