'use strict'

const ISSUE_PREFIX_PATTERN = /(?:^|\n)\s*([^\s#]\S*)\s+(?=#\d)/
const ISSUE_SEPARATOR_PATTERN = /(#\d+)(?:[,;]\s*|\s+)(?=#\d)/g

function stripAnsi(value) {
    return String(value || '').replace(/\x1b\[[0-9;]*m/g, '')
}

function getTypeEmoji(policy, type) {
    const selected = policy.types.find(({ value }) => value === type)
    return policy.useEmoji && selected ? selected.emoji : ''
}

function findIssuePrefix(footer) {
    const plain = stripAnsi(footer)
    const match = plain.match(ISSUE_PREFIX_PATTERN)
    return match ? match[1] : ''
}

function repeatIssuePrefixes(footer, prefix) {
    if (!prefix) return footer
    return footer.replace(ISSUE_SEPARATOR_PATTERN, `$1, ${prefix} `)
}

function normalizeIssueFooter(footer, fallback = '') {
    const source =
        footer || (fallback ? `\n\n${String(fallback).trim()}` : '')
    if (!source) return ''
    return repeatIssuePrefixes(source, findIssuePrefix(source))
}

function subjectMessage(policy, context, answers = {}) {
    const separator = policy.scopeEnumSeparator || ','
    const type = context.commit.type || answers.type
    const scope = context.commit.scope || answers.scope
    const typeLabel = stripAnsi(type).trim()
    const scopeLabel = (
        Array.isArray(scope)
            ? scope.map((value) => stripAnsi(value).trim())
            : [stripAnsi(scope)]
    )
        .filter(Boolean)
        .join(separator)

    if (!typeLabel) return '简要描述本次变更（使用祈使句）：\n'

    const emoji = getTypeEmoji(policy, typeLabel)
    const typeWithEmoji = emoji ? `${emoji} ${typeLabel}` : typeLabel
    const header = `${typeWithEmoji}${scopeLabel ? `(${scopeLabel})` : ''}`
    return `${header}: 简要描述本次变更（使用祈使句）：\n`
}

function composeCommitMessage({ header, subject, body, breaking, footer }) {
    let message = `${header}${subject || ''}`
    if (body) message += `\n\n${body}`
    if (breaking) message += `\n\nBREAKING CHANGE: ${breaking}`
    if (footer) message += footer
    return message
}

function formatMessage(
    {
        defaultMessage,
        footer,
        type,
        scope,
        markBreaking,
        subject,
        body,
        breaking,
    } = {},
    { policy, context }
) {
    const resolvedSubject = subject || context.commit.subject
    const resolvedBody =
        body ||
        (context.interaction.skip.includes('body') ? context.commit.body : '')
    if (!defaultMessage || !resolvedSubject) return defaultMessage

    const resolvedType = stripAnsi(type).trim() || context.commit.type
    const resolvedScope = stripAnsi(scope).trim() || context.commit.scope
    const resolvedBreaking =
        typeof context.commit.breaking === 'boolean'
            ? context.commit.breaking
            : stripAnsi(markBreaking).trim() !== ''
    if (!resolvedType) return defaultMessage

    const emoji = getTypeEmoji(policy, resolvedType)
    const scopePart = resolvedScope ? `(${resolvedScope})` : ''
    const header = `${resolvedType}${scopePart}${resolvedBreaking ? '!' : ''}: ${
        emoji ? `${emoji} ` : ''
    }`
    return composeCommitMessage({
        header,
        subject: resolvedSubject,
        body: resolvedBody,
        breaking,
        footer: normalizeIssueFooter(footer, context.commit.footer),
    })
}

module.exports = {
    stripAnsi,
    getTypeEmoji,
    normalizeIssueFooter,
    subjectMessage,
    composeCommitMessage,
    formatMessage,
}
