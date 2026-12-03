'use strict'

const { readFileSync } = require('node:fs')
const os = require('node:os')
const path = require('node:path')

const { responseText } = require('./parser.cjs')

function readJson(file) {
    try {
        return JSON.parse(readFileSync(file, 'utf8'))
    } catch {
        return {}
    }
}

function loadAiSettings({
    repoRoot,
    env = process.env,
    homeDir = os.homedir(),
    defaultEndpoint,
    defaultModel,
} = {}) {
    const configs = [
        readJson(path.join(homeDir, '.config', '.czrc')),
        readJson(path.join(homeDir, '.czrc')),
        readJson(path.join(repoRoot, '.czrc')),
    ]
    const fileConfig = Object.assign({}, ...configs)
    return {
        token:
            env.CZ_OPENAI_TOKEN ||
            env.CZ_OPENAI_API_KEY ||
            fileConfig.openAIToken ||
            '',
        endpoint: fileConfig.apiEndpoint || defaultEndpoint,
        model: fileConfig.apiModel || defaultModel,
        extraBody: fileConfig.apiExtraBody || {},
    }
}

function apiContent(data) {
    const choice = data && data.choices && data.choices[0]
    if (!choice) return ''
    if (choice.message) return responseText(choice.message.content)
    return responseText(choice.text)
}

async function requestCompletion({
    settings,
    question,
    fetchImpl = globalThis.fetch,
    timeoutMs = 60 * 1000,
}) {
    if (!settings || !settings.token) {
        throw new Error('未配置 AI Key')
    }
    if (typeof fetchImpl !== 'function') {
        throw new Error('当前 Node.js 环境不支持 fetch')
    }

    const endpoint = String(settings.endpoint).replace(/\/+$/, '')
    const response = await fetchImpl(`${endpoint}/chat/completions`, {
        method: 'POST',
        headers: {
            'Content-Type': 'application/json',
            Authorization: `Bearer ${settings.token}`,
        },
        body: JSON.stringify({
            model: settings.model,
            messages: [{ role: 'user', content: question }],
            stream: false,
            top_p: 1,
            temperature: 0.2,
            max_tokens: 4096,
            ...settings.extraBody,
        }),
        signal: AbortSignal.timeout(timeoutMs),
    })

    if (!response.ok) {
        const body = await response.text()
        throw new Error(`HTTP ${response.status}: ${body.slice(0, 300)}`)
    }

    const content = apiContent(await response.json())
    if (!content.trim()) throw new Error('AI 返回了空内容')
    return content
}

module.exports = {
    readJson,
    loadAiSettings,
    requestCompletion,
}
