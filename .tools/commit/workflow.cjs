'use strict'

const { readStagedFiles } = require('./context.cjs')
const {
    resolveCommitContext,
    createScopeOptions,
    allowedScopeValues,
    scopesForTypeOptions,
    hasScopeOverrideOptions,
} = require('./resolver.cjs')
const { buildAiPrompt } = require('./ai/prompt.cjs')
const { parseAiResponse, normalizeScope } = require('./ai/parser.cjs')

const CONTEXT_ENV = 'CZG_COMMIT_CONTEXT'
const AI_FAST_SKIP_QUESTIONS = [
    'body',
    'markBreaking',
    'breaking',
    'footerPrefix',
    'footer',
]

function readEnvironmentOverrides(env = process.env) {
    const overrides = {
        type: String(env.CZG_TYPE || '').trim(),
        scope: String(env.CZG_SCOPE || '').trim(),
        subject: String(env.CZG_SUBJECT || '').trim(),
        body: String(env.CZG_BODY || '').trim(),
        noRules: env.CZG_NO_RULES === '1',
        scopeMode: env.CZG_SCOPE_MODE,
        aiFast: env.CZG_AI_FAST === '1',
        manualType: env.CZG_AI_MANUAL_TYPE === '1',
    }
    if (env.CZG_MARK_BREAKING === '1') overrides.breaking = true
    if (env.CZG_MARK_BREAKING === '0') overrides.breaking = false
    return overrides
}

function withIssues(context, issues) {
    const value = String(issues || '').trim()
    if (!value) return context

    context.commit.footer = value
    const skip = new Set(context.interaction.skip)
    skip.add('footerPrefix')
    skip.add('footer')
    context.interaction.skip = [...skip]
    return context
}

function prepareContext({
    policy,
    staged,
    files,
    diff = '',
    env = process.env,
}) {
    const stagedFiles = staged
        ? staged.files || []
        : files || readStagedFiles()
    const stagedDiff = staged ? staged.diff || '' : diff
    const context = resolveCommitContext({
        policy,
        files: stagedFiles,
        diff: stagedDiff,
        overrides: readEnvironmentOverrides(env),
    })
    withIssues(context, env.CZG_ISSUES)

    for (const warning of context.interaction.warnings) {
        console.warn(warning)
    }
    return context
}

function serializeContext(context) {
    return JSON.stringify({
        ...context,
        staged: {
            ...context.staged,
            diff: '',
        },
    })
}

function parseContext(value) {
    if (!value || typeof value !== 'string') return null
    try {
        const context = JSON.parse(value)
        if (
            !context ||
            typeof context !== 'object' ||
            !context.commit ||
            typeof context.commit !== 'object' ||
            !context.interaction ||
            typeof context.interaction !== 'object'
        ) {
            return null
        }
        return {
            staged: {
                files: Array.isArray(context.staged && context.staged.files)
                    ? context.staged.files
                    : [],
                diff: '',
            },
            rule: context.rule || {
                matched: [],
                name: '',
                type: '',
                scope: [],
                subject: '',
                breaking: undefined,
            },
            commit: {
                type: context.commit.type || '',
                scope: context.commit.scope || '',
                subject: context.commit.subject || '',
                body: context.commit.body || '',
                breaking: context.commit.breaking,
                footer: context.commit.footer || '',
            },
            interaction: {
                skip: Array.isArray(context.interaction.skip)
                    ? context.interaction.skip
                    : [],
                candidates: context.interaction.candidates || {},
                warnings: Array.isArray(context.interaction.warnings)
                    ? context.interaction.warnings
                    : [],
            },
        }
    } catch {
        return null
    }
}

function contextFromEnvironment(
    env = process.env,
    { policy, staged, files, diff } = {}
) {
    return (
        parseContext(env[CONTEXT_ENV]) ||
        prepareContext({ policy, staged, files, diff, env })
    )
}

function normalizePriority(value) {
    return String(value || 'rule').toLowerCase() === 'ai' ? 'ai' : 'rule'
}

function bilingualEnabled(value) {
    return !['0', 'false', 'no'].includes(
        String(value || '')
            .trim()
            .toLowerCase()
    )
}

function subjectLimit(policy) {
    const value = Number(policy.ai.subjectLimit)
    const threshold = Number(policy.ai.subjectLimitThreshold)
    return !value || value > threshold ? policy.ai.subjectLimit : value
}

async function requestGeneratedCommit({
    policy,
    context,
    diff,
    settings,
    request,
    fixedType = '',
    scopeOptions = null,
    scopeValues = null,
    typePriority = 'rule',
    scopePriority = 'rule',
    env = process.env,
}) {
    const types = fixedType
        ? [fixedType]
        : policy.types.map(({ value }) => value)
    const options =
        scopeOptions ||
        createScopeOptions(
            policy,
            (context.interaction.candidates &&
                context.interaction.candidates.scope) ||
                []
        )
    const scopes = scopeValues || allowedScopeValues(options)
    const separator = policy.scopeEnumSeparator || ','
    const question = buildAiPrompt({
        policy,
        context,
        diff,
        types,
        scopes,
        scopeOverrides: fixedType ? {} : options.scopeOverrides,
        defaultType: fixedType || context.rule.type,
        defaultScope: fixedType
            ? ''
            : context.rule.scope.join(separator),
        maxSubjectLength: subjectLimit(policy),
        bilingual: bilingualEnabled(env.CZG_AI_BILINGUAL),
        typePriority,
        scopePriority,
    })
    const content = await request({ settings, question })
    const result = parseAiResponse(content, types)
    if (!result.subject) throw new Error('AI 返回了空摘要')
    return result
}

async function enrichWithAi({
    policy,
    context,
    diff,
    settings,
    request,
    env = process.env,
}) {
    const separator = policy.scopeEnumSeparator || ','
    const typePriority = normalizePriority(env.CZG_AI_TYPE_PRIORITY)
    const scopePriority = normalizePriority(env.CZG_AI_SCOPE_PRIORITY)
    const ruleType = String(context.rule.type || '').trim()
    const ruleScope = context.rule.scope.join(separator)
    const scopeOptions = createScopeOptions(
        policy,
        (context.interaction.candidates &&
            context.interaction.candidates.scope) ||
            []
    )
    const availableScopes = [
        ...new Set([
            ...allowedScopeValues(scopeOptions),
            ...context.commit.scope
                .split(separator)
                .map((value) => value.trim())
                .filter(Boolean),
        ]),
    ]
    const generated = await requestGeneratedCommit({
        policy,
        context,
        diff,
        settings,
        request,
        scopeOptions,
        scopeValues: availableScopes,
        typePriority,
        scopePriority,
        env,
    })
    const resolvedType =
        String(env.CZG_TYPE || '').trim() ||
        (typePriority === 'ai' ? generated.type : '') ||
        ruleType ||
        generated.type
    const typeScopes = hasScopeOverrideOptions(
        scopeOptions,
        resolvedType
    )
        ? scopesForTypeOptions(scopeOptions, resolvedType)
        : availableScopes
    const aiScope = parseAiScope(
        policy,
        generated.scope,
        typeScopes,
        resolvedType,
        scopeOptions
    )
    const ruleScopeForType = parseRuleScope(
        policy,
        ruleScope,
        typeScopes
    )
    let retriedScope = aiScope
    if (
        !retriedScope &&
        !ruleScopeForType &&
        resolvedType &&
        typeScopes.length > 0
    ) {
        try {
            const scopeResult = await requestGeneratedCommit({
                policy,
                context,
                diff,
                settings,
                request,
                fixedType: resolvedType,
                scopeOptions,
                scopeValues: typeScopes,
                typePriority: 'rule',
                scopePriority: 'ai',
                env,
            })
            retriedScope = parseAiScope(
                policy,
                scopeResult.scope,
                typeScopes,
                resolvedType,
                scopeOptions
            )
        } catch {
            // 保留手动选择作为最终回退。
        }
    }
    const resolvedScope =
        String(env.CZG_SCOPE || '').trim() ||
        (scopePriority === 'ai' ? retriedScope : '') ||
        ruleScopeForType ||
        retriedScope
    const next = {
        ...context,
        staged: {
            ...context.staged,
            diff,
        },
        commit: {
            ...context.commit,
            type: resolvedType,
            scope: resolvedScope,
            subject: generated.subject,
            body:
                !env.CZG_BODY && generated.body
                    ? generated.body
                    : context.commit.body,
        },
        interaction: {
            ...context.interaction,
            skip: [...context.interaction.skip],
            warnings: [...(context.interaction.warnings || [])],
        },
    }

    const aiFast =
        env.CZG_AI_FAST === undefined
            ? true
            : env.CZG_AI_FAST === '1'
    const skip = new Set(next.interaction.skip)
    if (aiFast) {
        for (const question of AI_FAST_SKIP_QUESTIONS) skip.add(question)
        if (next.commit.subject) skip.add('subject')
    }
    if (next.commit.type) skip.add('type')
    if (next.commit.scope) skip.add('scope')
    if (env.CZG_AI_MANUAL_TYPE === '1') skip.delete('type')
    next.interaction.skip = [...skip]

    if (!resolvedScope && typeScopes.length > 0) {
        next.interaction.warnings.push(
            `[czg-ai] AI 已选择 type=${resolvedType}，但未返回有效 scope，请手动选择。`
        )
    }
    return next
}

function parseAiScope(policy, value, scopes, type, scopeOptions) {
    return normalizeScope(
        value,
        scopes,
        policy.scopeEnumSeparator || ',',
        !hasScopeOverrideOptions(scopeOptions, type)
    )
}

function parseRuleScope(policy, value, scopes) {
    return normalizeScope(
        value,
        scopes,
        policy.scopeEnumSeparator || ',',
        false
    )
}

module.exports = {
    CONTEXT_ENV,
    readEnvironmentOverrides,
    prepareContext,
    contextFromEnvironment,
    serializeContext,
    parseContext,
    enrichWithAi,
    normalizePriority,
    bilingualEnabled,
}
