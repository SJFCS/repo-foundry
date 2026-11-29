const { defineConfig, definePrompt } = require('cz-git')
const {
    resolvePromptConfig,
    stripAnsi,
} = require('./tool/commit-prompt-rules.js')

const selectedIssues = (process.env.CZG_ISSUES || '').trim()
const promptConfig = resolvePromptConfig(
    require('./commit-prompt.config.js')
)
const useEmoji = true
const scopeEnumSeparator = ','
const defaultScopes = ['api', 'ui', 'utils']
const defaultScopeOverrides = {
    chore: ['📦 packaging', '🤖 ci', '📝 logging', '📦 deps', '🔖 version'],
    test: ['e2eTest', 'unitTest'],
    docs: [],
}
const scopeChoices = promptConfig.scopeCandidates.map(
    ({ name, description }) => ({
        name: description ? `${name} — ${description}` : name,
        value: name,
    })
)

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
const emojiByType = new Map(types.map(({ value, emoji }) => [value, emoji]))

function subjectMessage(answers = {}) {
    const type = promptConfig.type || answers.type
    const scope = promptConfig.scope || answers.scope
    const typeLabel = stripAnsi(type).trim()
    const scopeLabel = (
        Array.isArray(scope)
            ? scope.map((value) => stripAnsi(value).trim())
            : [stripAnsi(scope)]
    )
        .filter(Boolean)
        .join(scopeEnumSeparator)

    if (!typeLabel) return '简要描述本次变更（使用祈使句）：\n'

    const emoji = useEmoji ? emojiByType.get(typeLabel) || '' : ''
    const typeWithEmoji = emoji ? `${emoji} ${typeLabel}` : typeLabel
    const header = `${typeWithEmoji}${scopeLabel ? `(${scopeLabel})` : ''}`
    return `${header}: 简要描述本次变更（使用祈使句）：\n`
}

function formatMessage({ defaultMessage, footer, type, scope, markBreaking }) {
    if (!defaultMessage) return defaultMessage

    const plainType = stripAnsi(type).trim()
    const plainScope = stripAnsi(scope).trim()
    const answeredBreaking = stripAnsi(markBreaking).trim() !== ''
    const effectiveType = promptConfig.type || plainType
    const effectiveScope = promptConfig.scope || plainScope
    const effectiveBreaking =
        typeof promptConfig.markBreaking === 'boolean'
            ? promptConfig.markBreaking
            : answeredBreaking
    const rewriteHeader =
        Boolean(promptConfig.type || promptConfig.scope) ||
        promptConfig.markBreaking === true

    if (!rewriteHeader || !effectiveType) {
        return repeatIssuePrefix({ defaultMessage, footer })
    }

    const ansiPrefix = defaultMessage.match(/^(?:\x1b\[[0-9;]*m)*/)[0]
    const plainMessage = defaultMessage.slice(ansiPrefix.length)
    const separator = plainMessage.indexOf(': ')
    if (separator === -1) {
        return repeatIssuePrefix({ defaultMessage, footer })
    }

    const emoji = useEmoji ? emojiByType.get(effectiveType) || '' : ''
    const scopePart = effectiveScope ? `(${effectiveScope})` : ''
    const breakingPart = effectiveBreaking ? '!' : ''
    const header = `${effectiveType}${scopePart}${breakingPart}: ${emoji ? `${emoji} ` : ''}`
    const message = `${ansiPrefix}${header}${plainMessage.slice(separator + 2)}`
    return repeatIssuePrefix({ defaultMessage: message, footer })
}

const prompt = definePrompt({
    alias: { fd: 'docs: fix typos' },
    messages: {
        type: '选择本次提交的变更类型：',
        scope: '选择本次变更的组件/范围（可选）：',
        customScope: '输入本次变更的组件/范围：',
        subject: subjectMessage,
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
    useEmoji,
    emojiAlign: 'center',
    useAI: false,
    aiNumber: 1,
    themeColorCode: '',
    scopes: scopeChoices.length > 1 ? scopeChoices : defaultScopes,
    scopeOverrides: scopeChoices.length > 1 ? {} : defaultScopeOverrides,
    enableMultipleScopes: true,
    scopeEnumSeparator,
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
        ...new Set([
            ...promptConfig.skip,
            ...(selectedIssues ? ['footerPrefix', 'footer'] : []),
        ]),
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
    defaultType: promptConfig.type,
    defaultScope: promptConfig.scope,
    defaultSubject: '',
    formatMessageCB: formatMessage,
})

module.exports = defineConfig({
    rules: {
        'type-enum': [2, 'always', types.map(({ value }) => value)],
        'type-empty': [2, 'never'],
        'subject-empty': [2, 'never'],
    },
    prompt,
})
