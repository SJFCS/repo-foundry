'use strict'

const path = require('node:path')

/**
 * 纯规则解析层：输入暂存文件和显式覆盖项，输出统一的提交上下文。
 *
 * 这里不读取 process.env、不执行 Git，也不依赖 czg 或 commitlint，便于单元测试。
 */

function asArray(value) {
    if (Array.isArray(value)) return value.filter(Boolean)
    return value ? [value] : []
}

function toList(value) {
    if (Array.isArray(value)) return value.filter(Boolean)
    return String(value || '')
        .split(',')
        .map((item) => item.trim())
        .filter(Boolean)
}

function collectScopes(value, values = new Set()) {
    if (Array.isArray(value)) {
        value.forEach((item) => collectScopes(item, values))
        return values
    }
    if (value && typeof value === 'object') {
        return collectScopes(value.value || value.name, values)
    }
    const text = String(value || '').trim()
    if (text) values.add(text)
    return values
}

function createScopeOptions(policy, candidates = []) {
    const choices = candidates.map(({ name, description }) => ({
        name: description ? `${name} — ${description}` : name,
        value: name,
    }))
    if (choices.length > 1) {
        return { scopes: choices, scopeOverrides: {} }
    }
    return {
        scopes: policy.defaultScopes,
        scopeOverrides: policy.defaultScopeOverrides,
    }
}

function allowedScopeValues(options) {
    const values = collectScopes(options.scopes)
    for (const scopes of Object.values(options.scopeOverrides || {})) {
        collectScopes(scopes, values)
    }
    return [...values]
}

function scopesForTypeOptions(options, type) {
    const overrides = options.scopeOverrides || {}
    if (type && Object.prototype.hasOwnProperty.call(overrides, type)) {
        return [...collectScopes(overrides[type])]
    }
    return allowedScopeValues(options)
}

function hasScopeOverrideOptions(options, type) {
    return Boolean(
        type &&
            Object.prototype.hasOwnProperty.call(
                options.scopeOverrides || {},
                type
            )
    )
}

function globToRegExp(pattern) {
    let source = '^'
    for (let index = 0; index < pattern.length; index += 1) {
        const char = pattern[index]
        if (char === '*') {
            if (pattern[index + 1] === '*') {
                index += 1
                if (pattern[index + 1] === '/') {
                    index += 1
                    source += '(?:.*/)?'
                } else {
                    source += '.*'
                }
            } else {
                source += '[^/]*'
            }
        } else if (char === '?') {
            source += '[^/]'
        } else {
            source += char.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
        }
    }
    return new RegExp(`${source}$`)
}

function matchesPattern(file, pattern) {
    try {
        if (typeof path.matchesGlob === 'function') {
            return path.matchesGlob(file, pattern)
        }
        const normalizedFile = file
            .replace(/\\/g, '/')
            .replace(/^\.?\//, '')
        const normalizedPattern = pattern
            .replace(/\\/g, '/')
            .replace(/^\.?\//, '')
        return globToRegExp(normalizedPattern).test(normalizedFile)
    } catch {
        return false
    }
}

function matchesGlobList(file, patterns) {
    const values = [file, `/${file}`]
    return asArray(patterns).some((pattern) =>
        values.some((value) => matchesPattern(value, pattern))
    )
}

function matchesRule(rule, files) {
    const patterns = asArray(rule.files)
    const includes = patterns.filter((pattern) => !pattern.startsWith('!'))
    const excludes = patterns
        .filter((pattern) => pattern.startsWith('!'))
        .map((pattern) => pattern.slice(1))
    if (files.length === 0 || includes.length === 0) return false

    const mode = String(rule.mode || 'all').toLowerCase()
    const matched = (file) =>
        matchesGlobList(file, includes) && !matchesGlobList(file, excludes)
    return mode === 'any' ? files.some(matched) : files.every(matched)
}

function matchesRuleAny(rule, files) {
    return matchesRule({ ...rule, mode: 'any' }, files)
}

function findRule(rules, files, disabled = false) {
    if (disabled || files.length === 0) return undefined
    return rules.find((rule) => matchesRule(rule, files))
}

function detectRuleMatches(rules, files, disabled = false) {
    if (disabled || files.length === 0) return []

    return rules
        .filter((rule) => rule && matchesRuleAny(rule, files))
        .map((rule) => ({
            name: rule.name || '',
            type: String(rule.type || '').trim(),
            description: rule.description || '',
            defaultSubject: String(rule.defaultSubject || '').trim(),
            scopes: asArray(rule.scope)
                .map((value) => String(value || '').trim())
                .filter(Boolean),
        }))
}

function sharedScopeType(matches) {
    const matchedTypes = matches.map(({ type }) => type)
    if (matchedTypes.length === 0 || matchedTypes.some((type) => !type)) {
        return ''
    }
    return new Set(matchedTypes).size === 1 ? matchedTypes[0] : ''
}

function selectScopes(matches, scopeMode) {
    if (!Array.isArray(matches) || matches.length === 0) {
        return {
            scope: '',
            type: '',
            scopeCandidates: [],
            skipScope: false,
        }
    }

    const sharedType = sharedScopeType(matches)
    const names = matches.map(({ name }) => name)

    if (matches.length === 1 || scopeMode === 'first') {
        return {
            scope: names[0],
            type: sharedType,
            scopeCandidates: [],
            skipScope: true,
        }
    }

    if (scopeMode === 'join' || sharedType) {
        return {
            scope: names.join(','),
            type: sharedType,
            scopeCandidates: [],
            skipScope: true,
        }
    }

    return {
        scope: '',
        type: '',
        scopeCandidates: matches,
        skipScope: false,
    }
}

function applyScopeSelection(state, selection) {
    if (!state.type && selection.type) {
        state.type = selection.type
        state.skip.add('type')
    }

    if (selection.skipScope) {
        state.scope = selection.scope
        state.skip.add('scope')
    } else {
        state.scopeCandidates = selection.scopeCandidates
    }
}

function createInitialState({ policy, rule = {}, overrides = {} }) {
    const separator = policy.scopeEnumSeparator || ','
    const skip = new Set(toList(rule.skip))
    const type = String(overrides.type || rule.type || '').trim()
    const rawScope = overrides.scope || rule.scope
    const scope = Array.isArray(rawScope)
        ? rawScope.join(separator)
        : String(rawScope || '').trim()
    const body = String(
        overrides.body || policy.defaultBody || ''
    ).trim()
    let markBreaking = rule.markBreaking

    if (typeof overrides.breaking === 'boolean') {
        markBreaking = overrides.breaking
    }

    if (type) skip.add('type')
    if (scope) skip.add('scope')
    if (typeof markBreaking === 'boolean') skip.add('markBreaking')

    if (overrides.aiFast === true) {
        for (const question of [
            'body',
            'markBreaking',
            'breaking',
            'footerPrefix',
            'footer',
        ]) {
            skip.add(question)
        }
    }

    if (overrides.manualType === true) {
        skip.delete('type')
    }

    return {
        type,
        scope,
        body,
        defaultSubject: '',
        markBreaking,
        skip,
        scopeCandidates: [],
    }
}

function resolveScopes(state, { scopeMode, ruleMatches }) {
    if (state.skip.has('scope')) return

    const ruleScopeMatches = ruleMatches.flatMap(
        ({ scopes, description, type, name }) =>
            scopes.map((scopeName) => ({
                name: scopeName,
                rule: name,
                description,
                type,
            }))
    )
    const ruleTypes = new Set(
        ruleMatches.map(({ type }) => type).filter(Boolean)
    )
    const ruleScopeType = ruleTypes.size === 1 ? [...ruleTypes][0] : ''
    const useRuleScopes =
        Boolean(ruleScopeType) &&
        ruleScopeMatches.length > 1 &&
        ruleScopeMatches.every(({ type }) => type === ruleScopeType) &&
        (!state.type || state.type === ruleScopeType)

    if (useRuleScopes) {
        applyScopeSelection(state, selectScopes(ruleScopeMatches, scopeMode))
    }
}

function resolveDefaultSubject({ policy, rule, type, ruleMatches }) {
    const candidates = ruleMatches
        .filter(({ scopes }) => scopes.length > 0)
        .map(({ type: scopeType, defaultSubject }) => ({
            type: scopeType,
            defaultSubject,
        }))
        .filter(({ type: scopeType }) => type && scopeType === type)

    const subjects = [
        ...new Set(
            candidates
                .map(({ defaultSubject }) => defaultSubject)
                .filter(Boolean)
        ),
    ]
    if (
        candidates.length > 1 &&
        candidates.every(({ defaultSubject }) => defaultSubject) &&
        subjects.length > 0
    ) {
        return subjects.join('；')
    }

    return (
        rule.defaultSubject || policy.defaultSubject || subjects[0] || ''
    ).trim()
}

function ensureTypeSelectionAvailable(state) {
    if (!state.skip.has('type') || state.type) return ''
    state.skip.delete('type')
    return '[commit-prompt] 跳过 type 但未提供 type，已恢复 type 提问。'
}

function resolveState({
    policy,
    files,
    overrides = {},
    scopeMode = policy.pathRules.scopeMode,
}) {
    const rules = policy.pathRules.rules || []
    const disabled = overrides.noRules === true
    const rule = findRule(rules, files, disabled) || {}
    const ruleMatches = detectRuleMatches(rules, files, disabled)
    const state = createInitialState({ policy, rule, overrides })

    resolveScopes(state, { scopeMode, ruleMatches })
    const warnings = []
    const warning = ensureTypeSelectionAvailable(state)
    if (warning) warnings.push(warning)

    state.defaultSubject = overrides.subject || resolveDefaultSubject({
        policy,
        rule,
        type: state.type,
        ruleMatches,
    })

    if (overrides.aiFast === true && state.defaultSubject) {
        state.skip.add('subject')
    }

    return {
        rule,
        ruleMatches,
        state,
        warnings,
    }
}

function normalizeScopeMode(value, fallback) {
    const mode = String(value || fallback || 'candidates').toLowerCase()
    return ['first', 'join', 'candidates'].includes(mode) ? mode : 'candidates'
}

function scopeList(value, separator) {
    if (Array.isArray(value)) return value.filter(Boolean)
    return toList(
        String(value || '')
            .split(separator)
            .join(',')
    )
}

function resolveCommitContext({
    policy,
    files = [],
    diff = '',
    overrides = {},
}) {
    const scopeMode = normalizeScopeMode(
        overrides.scopeMode,
        policy.pathRules.scopeMode
    )
    const baseOverrides = {
        noRules: overrides.noRules === true,
    }
    const automatic = resolveState({
        policy,
        files,
        overrides: baseOverrides,
        scopeMode,
    })
    const resolved = resolveState({
        policy,
        files,
        overrides,
        scopeMode,
    })
    const { state } = resolved
    const separator = policy.scopeEnumSeparator || ','
    const scopeCandidates = state.scopeCandidates.map(
        ({ name, rule, description, type }) => ({
            name,
            rule,
            description,
            type,
        })
    )

    return {
        staged: {
            files: [...files],
            diff,
        },
        rule: {
            matched: automatic.ruleMatches,
            name: automatic.rule.name || '',
            type: automatic.state.type,
            scope: scopeList(automatic.state.scope, separator),
            subject: automatic.state.defaultSubject,
            breaking: automatic.state.markBreaking,
        },
        commit: {
            type: state.type,
            scope: state.scope,
            subject: state.defaultSubject,
            body: state.body,
            breaking: state.markBreaking,
            footer: '',
        },
        interaction: {
            skip: [...state.skip],
            candidates: scopeCandidates.length
                ? { scope: scopeCandidates }
                : {},
            warnings: resolved.warnings,
        },
    }
}

module.exports = {
    resolveCommitContext,
    findRule,
    detectRuleMatches,
    matchesRule,
    createScopeOptions,
    allowedScopeValues,
    scopesForTypeOptions,
    hasScopeOverrideOptions,
    collectScopes,
    normalizeScopeMode,
}
