const path = require('node:path')
const { execFileSync } = require('node:child_process')

const KNOWN_QUESTIONS = new Set([
    'type',
    'scope',
    'body',
    'markBreaking',
    'breaking',
    'footerPrefix',
    'footer',
    'confirmCommit',
])
const warnedPatterns = new Set()
const warnedMatchers = new Set()

function stripAnsi(value) {
    return String(value || '').replace(/\x1b\[[0-9;]*m/g, '')
}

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

function warnOnce(store, key, message) {
    if (store.has(key)) return
    store.add(key)
    console.warn(message)
}

function readStagedFiles() {
    try {
        return execFileSync('git', ['diff', '--cached', '--name-only'], {
            encoding: 'utf8',
            stdio: ['ignore', 'pipe', 'ignore'],
        })
            .split(/\r?\n/)
            .filter(Boolean)
    } catch {
        return []
    }
}

function readStagedFile(file) {
    for (const revision of [`:${file}`, `HEAD:${file}`]) {
        try {
            return execFileSync('git', ['show', revision], {
                encoding: 'utf8',
                stdio: ['ignore', 'pipe', 'ignore'],
                maxBuffer: 10 * 1024 * 1024,
            })
        } catch {
            // 删除的文件回退到 HEAD 内容
        }
    }
    return ''
}

function matchesPattern(file, pattern) {
    try {
        return path.matchesGlob(file, pattern)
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

function matchesPathPattern(file, pattern) {
    const values = [file, `/${file}`]
    let regex = null
    try {
        regex = new RegExp(pattern)
    } catch {
        // 允许直接用 glob，例如 /crates/core/**/*.rs
    }
    return values.some(
        (value) =>
            (regex && regex.test(value)) || matchesPattern(value, pattern)
    )
}

function matchesPathList(file, patterns) {
    return asArray(patterns).some((pattern) =>
        matchesPathPattern(file, pattern)
    )
}

function testRegex(pattern, value, label) {
    try {
        return new RegExp(pattern).test(value)
    } catch {
        warnOnce(
            warnedPatterns,
            `${label}:${pattern}`,
            `[commit-prompt] ${label} 不是有效正则：${pattern}`
        )
        return false
    }
}

function matchesContent(content, files, readFile) {
    const eligible = files.filter((file) =>
        matchesGlobList(file, content.files || ['**/*'])
    )

    if (typeof content.match === 'function') {
        try {
            return Boolean(content.match({ files: eligible, readFile }))
        } catch (error) {
            warnOnce(
                warnedMatchers,
                `content:${content.match}`,
                `[commit-prompt] content.match 执行失败：${error.message}`
            )
            return false
        }
    }

    const patterns = asArray(content.patterns || content.regex)
    return eligible.some((file) => {
        const text = readFile(file)
        return patterns.some((pattern) =>
            testRegex(pattern, text, 'content.patterns')
        )
    })
}

function isExcluded(scope, file) {
    return (
        matchesPathList(file, scope.exclude) ||
        matchesGlobList(file, scope.excludeFiles)
    )
}

function matchesScope(scope, files, readFile) {
    const candidates = files.filter((file) => !isExcluded(scope, file))
    if (candidates.length === 0) return false

    if (candidates.some((file) => matchesPathList(file, scope.patterns))) {
        return true
    }
    if (candidates.some((file) => matchesGlobList(file, scope.files))) {
        return true
    }
    if (scope.content && matchesContent(scope.content, candidates, readFile)) {
        return true
    }
    if (typeof scope.match === 'function') {
        try {
            return Boolean(scope.match({ files: candidates, readFile }))
        } catch (error) {
            warnOnce(
                warnedMatchers,
                `scope:${scope.name}`,
                `[commit-prompt] scope.match 执行失败（${scope.name}）：${error.message}`
            )
        }
    }
    return false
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

function findRule(rules, files, forcedName, env) {
    if (forcedName) {
        const rule = rules.find((item) => item.name === forcedName)
        if (!rule) {
            console.warn(`[commit-prompt] 未找到规则：${forcedName}`)
        }
        return rule
    }
    if (env.CZG_NO_RULES === '1') return undefined
    if (files.length === 0) return undefined
    return rules.find((rule) => matchesRule(rule, files))
}

function detectRuleMatches(rules, files, env) {
    if (env.CZG_NO_RULES === '1' || files.length === 0) return []

    return rules
        .filter((rule) => rule && matchesRuleAny(rule, files))
        .map((rule) => ({
            type: String(rule.type || '').trim(),
            description: rule.description || '',
            scopes: asArray(rule.scope)
                .map((value) => String(value || '').trim())
                .filter(Boolean),
        }))
}

function detectScopeMatches(config, files, readFile, env) {
    if (env.CZG_NO_SCOPES === '1') return []

    const scopes = Array.isArray(config.commit_scopes)
        ? config.commit_scopes
        : Array.isArray(config.scopes)
          ? config.scopes
          : []
    const seen = new Set()
    const matches = []

    for (const scope of scopes) {
        if (!scope || !scope.name || seen.has(scope.name)) continue
        if (!matchesScope(scope, files, readFile)) continue
        seen.add(scope.name)
        matches.push({
            name: scope.name,
            description: scope.description || '',
            type: String(scope.type || '').trim(),
        })
    }
    return matches
}

function sharedScopeType(matches) {
    const types = matches.map(({ type }) => type)
    if (types.length === 0 || types.some((type) => !type)) return ''
    return new Set(types).size === 1 ? types[0] : ''
}

function createReadFile(options) {
    const cache = new Map()
    const reader = options.readFile || readStagedFile
    return (file) => {
        if (!cache.has(file)) cache.set(file, reader(file))
        return cache.get(file)
    }
}

function normalizeScope(value) {
    return Array.isArray(value) ? value.join(',') : String(value || '').trim()
}

function resolvePromptConfig(config = {}, options = {}) {
    const env = options.env || process.env
    const rules = Array.isArray(config.rules) ? config.rules : []
    const stagedFiles = options.stagedFiles ?? readStagedFiles()
    const readFile = createReadFile(options)

    const legacyDocsOnly = env.CZG_DOCS_ONLY === '1'
    const forcedName = legacyDocsOnly
        ? 'docs'
        : String(env.CZG_RULE || '').trim()
    const rule = findRule(rules, stagedFiles, forcedName, env) || {}
    const answers = { ...rule, ...(rule.answers || {}) }
    const skip = new Set(toList(rule.skip))

    let type = String(
        env.CZG_TYPE || answers.type || (legacyDocsOnly ? 'docs' : '')
    ).trim()
    let scope = normalizeScope(env.CZG_SCOPE || answers.scope)

    let markBreaking = answers.markBreaking
    if (env.CZG_MARK_BREAKING === '1') markBreaking = true
    if (env.CZG_MARK_BREAKING === '0') markBreaking = false

    if (type) skip.add('type')
    if (scope) skip.add('scope')
    if (typeof markBreaking === 'boolean') skip.add('markBreaking')
    if (legacyDocsOnly) {
        skip.add('scope')
        skip.add('markBreaking')
        skip.add('breaking')
    }
    if (env.CZG_SKIP_SCOPE === '1') skip.add('scope')

    for (const name of toList(env.CZG_SKIP)) {
        if (KNOWN_QUESTIONS.has(name)) skip.add(name)
        else console.warn(`[commit-prompt] 未知问题名：${name}`)
    }

    let scopeCandidates = []
    if (!skip.has('scope')) {
        const scopeMode = String(
            env.CZG_SCOPE_MODE || config.scopeMode || 'candidates'
        ).toLowerCase()
        const ruleMatches = detectRuleMatches(rules, stagedFiles, env)
        const ruleTypes = new Set(
            ruleMatches.map(({ type }) => type).filter(Boolean)
        )
        const ruleScopeMatches = ruleMatches.flatMap(
            ({ scopes, description, type }) =>
                scopes.map((name) => ({ name, description, type }))
        )
        const ruleScopeType =
            ruleTypes.size === 1 ? [...ruleTypes][0] : ''
        const useRuleScopes =
            Boolean(ruleScopeType) &&
            ruleScopeMatches.length > 1 &&
            ruleScopeMatches.every(({ type }) => type === ruleScopeType) &&
            (!type || type === ruleScopeType)

        if (useRuleScopes) {
            if (!type) {
                type = ruleScopeType
                skip.add('type')
            }
            if (scopeMode === 'first') {
                scope = ruleScopeMatches[0].name
                skip.add('scope')
            } else {
                scope = ruleScopeMatches.map(({ name }) => name).join(',')
                skip.add('scope')
            }
        } else {
            const matches = detectScopeMatches(
                config,
                stagedFiles,
                readFile,
                env
            )
            const scopeType = sharedScopeType(matches)
            if (!type && scopeType) {
                type = scopeType
                skip.add('type')
            }
            if (matches.length === 1) {
                scope = matches[0].name
                skip.add('scope')
            } else if (matches.length > 1) {
                if (scopeMode === 'first') {
                    scope = matches[0].name
                    skip.add('scope')
                } else if (scopeMode === 'join') {
                    scope = matches.map(({ name }) => name).join(',')
                    skip.add('scope')
                } else if (scopeType) {
                    scope = matches.map(({ name }) => name).join(',')
                    skip.add('scope')
                } else {
                    scopeCandidates = matches
                }
            }
        }
    }

    // 跳过 type 但没有给值时默认 docs，避免生成 ": 描述"
    if (skip.has('type') && !type) type = 'docs'

    return {
        rule: rule.name || '',
        type,
        scope,
        scopeCandidates,
        markBreaking,
        skip: [...skip],
    }
}

module.exports = {
    resolvePromptConfig,
    readStagedFile,
    readStagedFiles,
    stripAnsi,
}
