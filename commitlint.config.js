const { defineConfig, definePrompt } = require('cz-git')

const selectedIssues = process.env.CZG_ISSUES || ''

function repeatIssuePrefix({ defaultMessage, footer }) {
    if (!footer || !defaultMessage) return defaultMessage

    const plain = footer.replace(/\x1b\[[0-9;]*m/g, '')
    const match = plain.match(/(?:^|\n)\s*([^\s#]\S*)\s+(?=#\d)/)
    if (!match) return defaultMessage

    const prefix = match[1]
    const updatedFooter = footer.replace(/([,;])(\s*)(?=#\d)/g, `$1 ${prefix} `)
    return updatedFooter === footer
        ? defaultMessage
        : defaultMessage.replace(footer, updatedFooter)
}

// https://github.com/ericrisco/rsc-harness/blob/2b316aab8a3d179e4e12db8cbd6f35c2e8f2c73b/skills/git-workflow/references/gitmoji.md
const types = [
    { value: 'feat', name: '✨ feat:     新功能', emoji: '✨' },
    { value: 'fix', name: '🐛 fix:      修复缺陷', emoji: '🐛' },
    { value: 'docs', name: '📝 docs:     仅文档变更', emoji: '📝' },
    { value: 'refactor', name: '💡 refactor: 重构，既不修复缺陷也不新增功能', emoji: '💡' },
    { value: 'test', name: '✅ test:     新增或修正测试', emoji: '✅' },
    { value: 'chore', name: '🔧 chore:    琐碎操作，对代码功能没有任何影响，如日志注释等', emoji: '🔧' },
    { value: 'perf', name: '⚡️ perf:     性能优化', emoji: '⚡️' },
    { value: 'ci', name: '👷 ci:       CI 配置或脚本变更', emoji: '👷' },
    { value: 'style', name: '💄 style:    不影响代码含义的格式变更', emoji: '💄' },
    { value: 'revert', name: '⏪ revert:   回滚之前的提交', emoji: '⏪' },
]

const prompt = definePrompt({
    alias: { fd: 'docs: fix typos' },
    messages: {
        type: '选择本次提交的变更类型：',
        scope: '选择本次变更的组件/范围（可选）：',
        customScope: '输入本次变更的组件/范围：',
        subject: '简要描述本次变更（使用祈使句）：\n',
        body: '补充详细的变更说明（可选），使用 "|" 换行：\n',
        breaking: '列出破坏性变更（可选），使用 "|" 换行：\n',
        footerPrefixesSelect: '选择关联的 ISSUE 类型（可选）：',
        customFooterPrefix: '输入 ISSUE 前缀：',
        footer: '关联的 ISSUE 编号，可填写多个，例如：#31, #34：\n',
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
    scopes: ['tool', 'commitlint', 'lefthook', 'cliff'],
    enableMultipleScopes: true,
    scopeEnumSeparator: ',',
    allowCustomScopes: true,
    allowEmptyScopes: true,
    customScopesAlign: 'bottom',
    customScopesAlias: '自定义',
    emptyScopesAlias: '不填',
    upperCaseSubject: null,
    markBreakingChangeMode: false,
    allowBreakingChanges: ['feat', 'fix'],
    breaklineNumber: 100,
    breaklineChar: '|',
    skipQuestions: selectedIssues ? ['footerPrefix'] : [],
    issuePrefixes: [
        { value: 'closed', name: 'closed:   已处理相关 ISSUE' },
        { value: 'fixes', name: 'fixes:    修复相关 ISSUE' },
        { value: 'refs', name: 'refs:     引用相关 ISSUE' },
    ],
    customIssuePrefixAlign: 'top',
    emptyIssuePrefixAlias: '跳过',
    customIssuePrefixAlias: '自定义',
    allowCustomIssuePrefix: true,
    allowEmptyIssuePrefix: true,
    confirmColorize: true,
    maxHeaderLength: Infinity,
    maxSubjectLength: Infinity,
    minSubjectLength: 0,
    scopeOverrides: undefined,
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
