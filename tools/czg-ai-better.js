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

function allowedScopes(prompt) {
    const values = new Set()
    const add = (value) => {
        if (Array.isArray(value)) {
            value.forEach(add)
            return
        }
        if (value && typeof value === 'object') {
            add(value.value || value.name)
            return
        }
        const text = String(value || '').trim()
        if (text) values.add(text)
    }

    for (const scope of prompt.scopes || []) add(scope)
    for (const scopes of Object.values(prompt.scopeOverrides || {})) {
        add(scopes)
    }
    add(prompt.defaultScope)
    return [...values]
}

function buildPrompt(prompt, diff) {
    const types = allowedTypes(prompt)
    const scopes = allowedScopes(prompt)
    const scope = String(prompt.defaultScope || '').trim()
    const bilingual = process.env.CZG_AI_BILINGUAL === '1'
    const typeLine = types.length
        ? `Choose "type" only from: ${types.join(', ')}. `
        : ''
    const scopeLine = scopes.length
        ? `Use "scope" only from: ${scopes.join(', ')}. `
        : ''
    const currentScopeLine = scope
        ? `The current rule-selected scope is "${scope}". `
        : ''
    const languageLine = bilingual
        ? 'Use Chinese + English for both subject and body. Subject format: "中文标题 / English title". Body format: "中文说明：...\\n\\nEnglish: ...".'
        : 'Use Chinese for subject and body.'
    return `Analyze the following Git diff and choose the most suitable commit type, scope, subject, and body. ${typeLine}${scopeLine}${currentScopeLine}Return only one JSON object, without Markdown fences:
{"type":"<chosen type>","scope":"<chosen scope or empty string>","subject":"<concise imperative subject, no type/scope prefix, at most ${subjectLimit(prompt)} characters>","body":"<detailed explanation; do not repeat the subject>"}

${languageLine}

Git diff:
\`\`\`diff
${diff}
\`\`\``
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

function normalizeScope(value, scopes, separator) {
    const raw = String(value || '').trim()
    if (!raw) return ''
    if (scopes.length === 0) return raw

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
    return normalized.every(Boolean) ? normalized.join(separator) : ''
}

function parseAiResponse(content, types, scopes, separator) {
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
            scope: normalizeScope(parsed.scope, scopes, separator),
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

async function generateCommit({ prompt, ai, diff }) {
    const types = allowedTypes(prompt)
    const scopes = allowedScopes(prompt)
    const scopeSeparator = String(prompt.scopeEnumSeparator || ',')
    const bilingual = process.env.CZG_AI_BILINGUAL === '1'
    const question =
        typeof prompt.aiQuestionCB === 'function'
            ? await prompt.aiQuestionCB({
                  type: prompt.defaultType || '',
                  defaultType: prompt.defaultType || '',
                  defaultScope: prompt.defaultScope || '',
                  types,
                  scopes,
                  scopeOverrides: prompt.scopeOverrides || {},
                  upperCaseSubject: prompt.upperCaseSubject,
                  maxSubjectLength: subjectLimit(prompt),
                  diff,
                  bilingual,
                  scopeEnumSeparator: scopeSeparator,
              })
            : buildPrompt(prompt, diff)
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
            temperature: 0.7,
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
    const result = parseAiResponse(content, types, scopes, scopeSeparator)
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

    let result
    try {
        console.error('[czg-ai] 正在生成 AI 摘要...')
        result = await generateCommit({ prompt, ai, diff })
    } catch (error) {
        console.error(`[czg-ai] AI 生成失败，使用普通提交模式：${error.message}`)
        runCzg(repoRoot, czgArgs, process.env)
        return
    }

    const typePriority = String(
        process.env.CZG_AI_TYPE_PRIORITY ||
            (process.env.CZG_AI_INFER_TYPE === '1' ? 'ai' : 'rule')
    ).toLowerCase()
    const scopePriority = String(
        process.env.CZG_AI_SCOPE_PRIORITY || 'rule'
    ).toLowerCase()
    const ruleType = String(prompt.defaultType || '').trim()
    const ruleScope = Array.isArray(prompt.defaultScope)
        ? prompt.defaultScope.join(String(prompt.scopeEnumSeparator || ','))
        : String(prompt.defaultScope || '').trim()
    const resolvedType =
        String(process.env.CZG_TYPE || '').trim() ||
        (typePriority === 'ai' ? result.type : '') ||
        ruleType ||
        result.type
    const resolvedScope =
        String(process.env.CZG_SCOPE || '').trim() ||
        (scopePriority === 'ai' ? result.scope : '') ||
        ruleScope ||
        result.scope
    const env = {
        ...process.env,
        CZG_AI_FAST: process.env.CZG_AI_FAST || '1',
        CZG_SUBJECT: result.subject,
    }
    if (resolvedType) env.CZG_TYPE = resolvedType
    if (resolvedScope) env.CZG_SCOPE = resolvedScope
    if (!process.env.CZG_BODY && result.body) env.CZG_BODY = result.body

    const typeLabel = resolvedType ? ` type=${resolvedType}` : ''
    const scopeLabel = resolvedScope ? ` scope=${resolvedScope}` : ''
    console.error(`[czg-ai]${typeLabel}${scopeLabel} ${result.subject}`)
    runCzg(repoRoot, czgArgs, env)
}

main().catch((error) => {
    console.error(`[czg-ai] ${error.message}`)
    process.exit(1)
})
