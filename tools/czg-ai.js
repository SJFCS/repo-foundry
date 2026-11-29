#!/usr/bin/env node
'use strict'

const { spawnSync } = require('node:child_process')
const { readFileSync } = require('node:fs')
const os = require('node:os')
const path = require('node:path')

const AI_DIFF_LIMIT = 7800
const DEFAULT_ENDPOINT = 'https://api.openai.com/v1'
const DEFAULT_MODEL = 'gpt-4o-mini'
const PATCH_PATH = path.join(__dirname, 'czg-ai-patch.cjs')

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

function buildPrompt(prompt, diff) {
    const type = String(prompt.defaultType || '').trim()
    const scope = String(prompt.defaultScope || '').trim()
    const target = `${type}${scope ? `(${scope})` : ''}`
    const subjectOf = target ? ` for a "${target}" commit` : ''
    return `Write an insightful and concise Git commit message in the present tense${subjectOf} for the following Git diff code, without any prefixes. Note that this sentence must never exceed ${subjectLimit(prompt)} characters in length!! :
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

function responseText(value) {
    if (typeof value === 'string') return value
    if (Array.isArray(value)) {
        return value
            .map((item) => (item && typeof item.text === 'string' ? item.text : ''))
            .join('')
    }
    return ''
}

async function generateSubject({ prompt, ai, diff }) {
    const question =
        typeof prompt.aiQuestionCB === 'function'
            ? await prompt.aiQuestionCB({
                  type: prompt.defaultType || '',
                  defaultScope: prompt.defaultScope || '',
                  upperCaseSubject: prompt.upperCaseSubject,
                  maxSubjectLength: subjectLimit(prompt),
                  diff,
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
    const subject = cleanSubject(content)
    if (!subject) throw new Error('AI 返回了空摘要')
    return subject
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

    let subject
    try {
        console.error('[czg-ai] 正在生成 AI 摘要...')
        subject = await generateSubject({ prompt, ai, diff })
    } catch (error) {
        console.error(`[czg-ai] AI 生成失败，使用普通提交模式：${error.message}`)
        runCzg(repoRoot, czgArgs, process.env)
        return
    }

    console.error(`[czg-ai] ${subject}`)
    const nodeOptions = [process.env.NODE_OPTIONS, `--require=${PATCH_PATH}`]
        .filter(Boolean)
        .join(' ')
    runCzg(repoRoot, czgArgs, {
        ...process.env,
        CZG_AI_MODIFY: '1',
        CZG_AI_FAST: process.env.CZG_AI_FAST || '1',
        CZG_SUBJECT: subject,
        NODE_OPTIONS: nodeOptions,
    })
}

main().catch((error) => {
    console.error(`[czg-ai] ${error.message}`)
    process.exit(1)
})
