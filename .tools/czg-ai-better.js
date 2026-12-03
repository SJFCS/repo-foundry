#!/usr/bin/env node
'use strict'

const { spawnSync } = require('node:child_process')
const { readFileSync } = require('node:fs')
const os = require('node:os')
const path = require('node:path')

const AI_DIFF_LIMIT = 7800
const DEFAULT_ENDPOINT = 'https://api.openai.com/v1'
const DEFAULT_MODEL = 'gpt-4o-mini'

function readJson(file) {
    try {
        return JSON.parse(readFileSync(file, 'utf8'))
    } catch {
        return {}
    }
}

function runGit(args, options = {}) {
    const result = spawnSync('git', args, {
        encoding: 'utf8',
        maxBuffer: 20 * 1024 * 1024,
        ...options,
    })
    return result.status === 0 ? result.stdout : ''
}

function loadAiSettings(repoRoot) {
    const configs = [
        readJson(path.join(os.homedir(), '.config', '.czrc')),
        readJson(path.join(os.homedir(), '.czrc')),
        readJson(path.join(repoRoot, '.czrc')),
    ]
    const fileConfig = Object.assign({}, ...configs)
    return {
        token:
            process.env.CZ_OPENAI_TOKEN ||
            process.env.CZ_OPENAI_API_KEY ||
            fileConfig.openAIToken ||
            '',
        endpoint: fileConfig.apiEndpoint || DEFAULT_ENDPOINT,
        model: fileConfig.apiModel || DEFAULT_MODEL,
        extraBody: fileConfig.apiExtraBody || {},
    }
}

function loadPromptConfig(repoRoot) {
    try {
        const config = require(path.join(repoRoot, 'commitlint.config.js'))
        return config.prompt || {}
    } catch {
        return null
    }
}

function readStagedDiff(ignore) {
    const revision = process.env.CZ_ALL_CHANGE_MODE === '1' ? 'HEAD' : '--cached'
    const excludes = (ignore || []).map((item) => `:(exclude)${item}`)
    const diff = runGit([
        'diff',
        '--no-ext-diff',
        revision,
        '--',
        ...excludes,
    ])
    return diff.slice(0, AI_DIFF_LIMIT)
}

function subjectLimit(prompt) {
    const value = Number(prompt.maxSubjectLength)
    return !value || value === Infinity || value > 90 ? 65 : value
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

function allowedTypes(prompt) {
    return [
        ...new Set(
            (prompt.types || [])
                .map((item) =>
                    typeof item === 'string' ? item : item && item.value
                )
                .map((value) => String(value || '').trim())
                .filter(Boolean)
        ),
    ]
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

function allowedScopes(prompt) {
    const values = collectScopes(prompt.scopes)
    for (const scopes of Object.values(prompt.scopeOverrides || {})) {
        collectScopes(scopes, values)
    }
    return [...collectScopes(prompt.defaultScope, values)]
}

function scopesForType(prompt, type) {
    const overrides = prompt.scopeOverrides || {}
    if (type && Object.prototype.hasOwnProperty.call(overrides, type)) {
        return [...collectScopes(overrides[type])]
    }
    return allowedScopes(prompt)
}

function hasScopeOverride(prompt, type) {
    return Boolean(
        type &&
            Object.prototype.hasOwnProperty.call(
                prompt.scopeOverrides || {},
                type
            )
    )
}

function cleanSubject(value) {
    return String(value || '')
        .trim()
        .replace(/(\r\n|\n|\r)/g, ' ')
        .replace(/\s+/g, ' ')
        .replace(/[.。]$/, '')
        .replace(
            /^(?:feat|fix|docs|perf|refactor|style|revert|test|chore|build|ci)(?:\([^)]*\))?!?:\s*/i,
            ''
        )
        .replace(/^["']|["']$/g, '')
        .trim()
}

function cleanBody(value) {
    return String(value || '')
        .trim()
        .replace(/\r\n?/g, '\n')
        .replace(/\n{3,}/g, '\n\n')
}

function cleanScope(value) {
    const raw = String(value || '')
        .trim()
        .replace(/^["'`]|["'`]$/g, '')
        .trim()
    const wrapped = raw.match(/^[a-z][a-z0-9_-]*\(([^()]*)\)$/i)
    return (wrapped ? wrapped[1] : raw).trim()
}

function normalizeType(value, types) {
    const normalized = String(value || '')
        .trim()
        .toLowerCase()
        .replace(/[`"'*:]/g, '')
        .trim()
    if (!normalized) return ''

    return (
        types.find((type) => type.toLowerCase() === normalized) ||
        types.find((type) => {
            const escaped = type
                .toLowerCase()
                .replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
            return new RegExp(
                `(^|[^a-z0-9_-])${escaped}([^a-z0-9_-]|$)`
            ).test(normalized)
        }) ||
        ''
    )
}

function normalizeScope(value, scopes, separator, allowCustom = false) {
    const raw = String(value || '').trim()
    if (!raw) return ''
    if (scopes.length === 0) return allowCustom ? raw : ''

    const parts = raw
        .split(separator)
        .map((part) => part.trim())
        .filter(Boolean)
    if (parts.length === 0) return ''

    const normalized = parts.map((part) => {
        const exact = scopes.find((scope) => scope === part)
        if (exact) return exact
        const lower = part.toLowerCase()
        return scopes.find((scope) => scope.toLowerCase() === lower) || ''
    })
    if (normalized.every(Boolean)) return normalized.join(separator)
    return allowCustom ? parts.join(separator) : ''
}

function parseAiResponse(content, types) {
    let text = String(content || '').trim()
    const fenced = text.match(/```(?:json)?\s*([\s\S]*?)```/i)
    if (fenced) text = fenced[1].trim()

    let parsed
    try {
        parsed = JSON.parse(text)
    } catch {
        const start = text.indexOf('{')
        const end = text.lastIndexOf('}')
        if (start >= 0 && end > start) {
            try {
                parsed = JSON.parse(text.slice(start, end + 1))
            } catch {
                // 回退为普通文本摘要。
            }
        }
    }

    if (parsed && typeof parsed === 'object') {
        return {
            type: normalizeType(parsed.type, types),
            scope: cleanScope(parsed.scope),
            subject: cleanSubject(parsed.subject || parsed.message),
            body: cleanBody(parsed.body || parsed.details || parsed.description),
        }
    }

    return { type: '', scope: '', subject: cleanSubject(text), body: '' }
}

function responseText(value) {
    if (typeof value === 'string') return value
    if (Array.isArray(value)) {
        return value
            .map((item) => (item && typeof item.text === 'string' ? item.text : ''))
            .join('')
    }
    return ''
}

async function generateCommit({
    prompt,
    ai,
    diff,
    typePriority,
    scopePriority,
    fixedType = '',
    scopeValues = null,
}) {
    const types = fixedType ? [fixedType] : allowedTypes(prompt)
    const scopes = scopeValues || allowedScopes(prompt)
    const scopeSeparator = String(prompt.scopeEnumSeparator || ',')
    const bilingual = bilingualEnabled(process.env.CZG_AI_BILINGUAL)
    if (typeof prompt.aiQuestionCB !== 'function') {
        throw new Error('commitlint.config.js 未配置 prompt.aiQuestionCB')
    }
    const question = await prompt.aiQuestionCB({
        type: fixedType || prompt.defaultType || '',
        defaultType: fixedType || prompt.defaultType || '',
        defaultScope: fixedType ? '' : prompt.defaultScope || '',
        types,
        scopes,
        scopeOverrides: fixedType ? {} : prompt.scopeOverrides || {},
        upperCaseSubject: prompt.upperCaseSubject,
        maxSubjectLength: subjectLimit(prompt),
        diff,
        bilingual,
        scopeEnumSeparator: scopeSeparator,
        typePriority,
        scopePriority,
    })
    const endpoint = String(ai.endpoint).replace(/\/+$/, '')
    const response = await fetch(`${endpoint}/chat/completions`, {
        method: 'POST',
        headers: {
            'Content-Type': 'application/json',
            Authorization: `Bearer ${ai.token}`,
        },
        body: JSON.stringify({
            model: ai.model,
            messages: [{ role: 'user', content: question }],
            stream: false,
            top_p: 1,
            temperature: 0.2,
            max_tokens: 4096,
            ...ai.extraBody,
        }),
        signal: AbortSignal.timeout(60 * 1000),
    })

    if (!response.ok) {
        const body = await response.text()
        throw new Error(`HTTP ${response.status}: ${body.slice(0, 300)}`)
    }

    const data = await response.json()
    const choice = data && data.choices && data.choices[0]
    const content =
        choice && choice.message
            ? responseText(choice.message.content)
            : responseText(choice && choice.text)
    const result = parseAiResponse(content, types)
    if (!result.subject) throw new Error('AI 返回了空摘要')
    return result
}

function runCzg(repoRoot, args, env) {
    const result = spawnSync('czg', args, {
        cwd: repoRoot,
        env,
        stdio: 'inherit',
    })
    if (result.error) {
        console.error(`[czg-ai] 无法启动 czg：${result.error.message}`)
        process.exit(1)
    }
    process.exit(result.status === null ? 1 : result.status)
}

async function main() {
    const args = process.argv.slice(2)
    const czgArgs = args.includes('--no-ai') ? args : [...args, '--no-ai']
    const repoRoot =
        runGit(['rev-parse', '--show-toplevel']).trim() || process.cwd()
    process.chdir(repoRoot)

    if (
        args.includes('--no-ai') ||
        process.env.CZG_NO_AI === '1' ||
        process.env.CZG_SUBJECT
    ) {
        runCzg(repoRoot, czgArgs, process.env)
        return
    }

    const prompt = loadPromptConfig(repoRoot)
    const ai = loadAiSettings(repoRoot)
    if (!prompt || !ai.token) {
        if (prompt && !ai.token) {
            console.error('[czg-ai] 未配置 AI Key，使用普通提交模式。')
        }
        runCzg(repoRoot, czgArgs, process.env)
        return
    }

    const diff = readStagedDiff(prompt.aiDiffIgnore)
    if (!diff.trim()) {
        runCzg(repoRoot, czgArgs, process.env)
        return
    }

    const typePriority = normalizePriority(process.env.CZG_AI_TYPE_PRIORITY)
    const scopePriority = normalizePriority(process.env.CZG_AI_SCOPE_PRIORITY)

    let result
    try {
        console.error('[czg-ai] 正在生成 AI 摘要...')
        result = await generateCommit({
            prompt,
            ai,
            diff,
            typePriority,
            scopePriority,
        })
    } catch (error) {
        console.error(`[czg-ai] AI 生成失败，使用普通提交模式：${error.message}`)
        runCzg(repoRoot, czgArgs, process.env)
        return
    }

    const ruleType = String(prompt.defaultType || '').trim()
    const ruleScope = Array.isArray(prompt.defaultScope)
        ? prompt.defaultScope.join(String(prompt.scopeEnumSeparator || ','))
        : String(prompt.defaultScope || '').trim()
    const resolvedType =
        String(process.env.CZG_TYPE || '').trim() ||
        (typePriority === 'ai' ? result.type : '') ||
        ruleType ||
        result.type
    const scopeSeparator = String(prompt.scopeEnumSeparator || ',')
    const typeScopes = scopesForType(prompt, resolvedType)
    const aiScope = normalizeScope(
        result.scope,
        typeScopes,
        scopeSeparator,
        !hasScopeOverride(prompt, resolvedType)
    )
    const ruleScopeForType = normalizeScope(
        ruleScope,
        typeScopes,
        scopeSeparator
    )
    let resolvedAiScope = aiScope
    if (
        !resolvedAiScope &&
        !ruleScopeForType &&
        resolvedType &&
        typeScopes.length > 0
    ) {
        try {
            const scopeResult = await generateCommit({
                prompt,
                ai,
                diff,
                typePriority: 'rule',
                scopePriority: 'ai',
                fixedType: resolvedType,
                scopeValues: typeScopes,
            })
            resolvedAiScope = normalizeScope(
                scopeResult.scope,
                typeScopes,
                scopeSeparator,
                !hasScopeOverride(prompt, resolvedType)
            )
        } catch {
            // 保留手动选择作为最终回退。
        }
    }
    const resolvedScope =
        String(process.env.CZG_SCOPE || '').trim() ||
        (scopePriority === 'ai' ? resolvedAiScope : '') ||
        ruleScopeForType ||
        resolvedAiScope
    const env = {
        ...process.env,
        CZG_AI_FAST: process.env.CZG_AI_FAST || '1',
        CZG_SUBJECT: result.subject,
    }
    if (resolvedType) env.CZG_TYPE = resolvedType
    if (resolvedScope) env.CZG_SCOPE = resolvedScope
    if (!process.env.CZG_BODY && result.body) env.CZG_BODY = result.body

    if (!resolvedScope && typeScopes.length > 0) {
        console.error(
            `[czg-ai] AI 已选择 type=${resolvedType}，但未返回有效 scope，请手动选择。`
        )
    }

    runCzg(repoRoot, czgArgs, env)
}

main().catch((error) => {
    console.error(`[czg-ai] ${error.message}`)
    process.exit(1)
})
