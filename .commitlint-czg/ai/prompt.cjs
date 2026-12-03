'use strict'

function typeValues(types) {
    return [
        ...new Set(
            types
                .map((item) =>
                    typeof item === 'string' ? item : item && item.value
                )
                .map((value) => String(value || '').trim())
                .filter(Boolean)
        ),
    ]
}

function scopeValues(value) {
    if (Array.isArray(value)) {
        return value.flatMap(scopeValues)
    }
    if (value && typeof value === 'object') {
        return scopeValues(value.value || value.name)
    }
    const text = String(value || '').trim()
    return text ? [text] : []
}

/**
 * 根据统一上下文生成 AI 请求。Prompt 只消费 policy 和 context，不读取
 * commitlint 的 prompt 生命周期字段。
 */
function buildAiPrompt({
    policy,
    context,
    diff = '',
    types = policy.types.map(({ value }) => value),
    scopes = [],
    scopeOverrides = policy.defaultScopeOverrides,
    defaultType = context.rule.type,
    defaultScope = context.rule.scope.join(policy.scopeEnumSeparator || ','),
    maxSubjectLength = policy.ai.subjectLimit,
    bilingual = true,
    typePriority = 'rule',
    scopePriority = 'rule',
} = {}) {
    const availableTypes = typeValues(types)
    const availableScopes = scopeValues(scopes)
    const typeList = availableTypes.length
        ? availableTypes.join(', ')
        : '(none)'
    const scopeList = availableScopes.length
        ? availableScopes.join(', ')
        : '(none)'
    const overrideLines = Object.entries(scopeOverrides || {})
        .map(([type, values]) => {
            const list = scopeValues(values)
            return `  - ${type}: ${list.length ? list.join(', ') : '(none)'}`
        })
        .join('\n')
    const languageInstruction = bilingual
        ? [
              'Use Chinese + English for both subject and body; never omit either language.',
              'Subject format: "English title (中文标题)".',
              'Body format: English explanation first, followed by "\\n\\n中文：<中文说明>".',
          ].join('\n')
        : 'Use Chinese for subject and body.'
    const typeInstruction =
        defaultType && typePriority !== 'ai'
            ? `The type is fixed to "${defaultType}"; return it unchanged.`
            : 'Choose the most suitable type from the available types.'
    const scopeInstruction =
        defaultScope && scopePriority !== 'ai'
            ? `The scope is fixed to "${defaultScope}"; return it unchanged, or return an empty scope if it is invalid for the chosen type.`
            : availableScopes.length
              ? 'Choose exactly one available scope that best matches the diff; do not return an empty scope or invent a scope.'
              : 'Return an empty scope because no scopes are available.'
    const scopeExample = availableScopes.length
        ? '<one available scope>'
        : '<empty string>'

    return `Analyze the following Git diff and produce one commit message.
Available types: ${typeList}
Available scopes: ${scopeList}
Current rule-selected type: ${defaultType || '(none)'}
Current rule-selected scope: ${defaultScope || '(none)'}
${overrideLines ? `Type-specific scopes:\n${overrideLines}\n` : ''}
Return only one JSON object, without Markdown fences:
{"type":"<one available type>","scope":"${scopeExample}","subject":"<concise imperative subject, no type/scope prefix, at most ${maxSubjectLength} characters>","body":"<detailed explanation; do not repeat the subject>"}

${typeInstruction}
${scopeInstruction}
${languageInstruction}

Git diff:
\`\`\`diff
${diff}
\`\`\``
}

module.exports = {
    buildAiPrompt,
}
