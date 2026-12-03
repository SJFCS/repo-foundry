'use strict'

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
    const values = types.map((item) =>
        typeof item === 'string'
            ? item
            : String((item && item.value) || '')
    )
    const normalized = String(value || '')
        .trim()
        .toLowerCase()
        .replace(/[`"'*:]/g, '')
        .trim()
    if (!normalized) return ''

    return (
        values.find((type) => type.toLowerCase() === normalized) ||
        values.find((type) => {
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

function parseJsonLike(text) {
    let candidate = String(text || '').trim()
    const fenced = candidate.match(/```(?:json)?\s*([\s\S]*?)```/i)
    if (fenced) candidate = fenced[1].trim()

    try {
        return JSON.parse(candidate)
    } catch {
        const start = candidate.indexOf('{')
        const end = candidate.lastIndexOf('}')
        if (start >= 0 && end > start) {
            try {
                return JSON.parse(candidate.slice(start, end + 1))
            } catch {
                // 交给调用方回退为普通文本摘要。
            }
        }
    }
    return null
}

function parseAiResponse(content, types) {
    const text = String(content || '').trim()
    const parsed = parseJsonLike(text)

    if (parsed && typeof parsed === 'object') {
        return {
            type: normalizeType(parsed.type, types),
            scope: cleanScope(parsed.scope),
            subject: cleanSubject(parsed.subject || parsed.message),
            body: cleanBody(
                parsed.body || parsed.details || parsed.description
            ),
        }
    }

    return { type: '', scope: '', subject: cleanSubject(text), body: '' }
}

function responseText(value) {
    if (typeof value === 'string') return value
    if (Array.isArray(value)) {
        return value
            .map((item) =>
                item && typeof item.text === 'string' ? item.text : ''
            )
            .join('')
    }
    return ''
}

module.exports = {
    cleanSubject,
    cleanBody,
    cleanScope,
    normalizeType,
    normalizeScope,
    parseAiResponse,
    responseText,
}
