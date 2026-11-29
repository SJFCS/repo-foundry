/**
 * Git 提交规范单文件配置。
 *
 * 文件分区：
 * 1. 路径规则配置：按暂存文件自动填写 type/scope。
 * 2. 提交类型与提示配置：日常维护的类型、scope 和提示文案。
 * 3. 通用函数区：路径匹配、规则解析和提交信息格式化。
 * 4. 运行时组装与导出：生成 czg 提示和 commitlint 规则。
 *
 * 修改时通常只需要关注第 1、2 区；第 3 区是内部实现。
 */
const path = require('node:path')
const { execFileSync } = require('node:child_process')
const { defineConfig, definePrompt } = require('cz-git')

// ============================================================================
// 1. 路径规则配置
// ============================================================================

// 按暂存区路径自动填充答案或跳过问题。
// 规则从上到下匹配，命中第一条后停止；未命中时保持正常交互。
//
// files: 路径 glob，可写字符串或数组；! 开头表示排除
// mode:  all = 所有暂存文件都匹配；any = 任意一个文件匹配
// type/scope: 自动填入答案，并跳过对应问题
// markBreaking: true/false 自动回答破坏性变更；false 等价于 No
// defaultSubject: subject 输入框的灰色预置值；回车直接采用，
//                 Tab 或右方向键补全后可继续编辑。
//                 可写在 pathRuleConfig 顶层作为通用预置，
//                 也可写在单条 rule 中覆盖。
// skip: 额外跳过的问题：
//       type, scope, body, markBreaking, breaking, footerPrefix, footer, confirmCommit
//
// commit_scopes（或 scopes）：作用域检测，等价于 koji 的 [[commit_scopes]]
// - patterns: 同时尝试 regex 和 glob；regex 匹配 "/暂存路径"
// - files: glob 包含；exclude/excludeFiles 排除
// - content: { files, patterns } 对暂存内容做正则匹配
// - match: ({ files, readFile }) => boolean 自定义判断
// - type: 可选，scope 所属的提交类型
// - 恰好一个 scope 命中时自动填入；多个命中且 type 相同时自动填入 type
//   和合并后的 scope（跳过 scope 提问），type 不同时只作为未勾选的候选
// - 多条规则的部分文件命中时也会合并 scope；type 相同时同样自动填 type
//   和合并后的 scope，命中多个 type 时回到手动选择
// scopeMode: candidates（默认，提示候选）| first（取第一个）| join（逗号合并）
//
// 除路径规则外，也可以手动覆盖：
//   CZG_RULE=docs git commit
//   CZG_TYPE=docs CZG_SCOPE=api CZG_SKIP=markBreaking git commit
//   CZG_SUBJECT="更新文档" git commit
//   CZG_NO_RULES=1 git commit
//   CZG_NO_SCOPES=1 git commit
//   CZG_SCOPE_MODE=first git commit
const pathRuleConfig = {
    scopeMode: 'candidates',
    rules: [
        {
            name: 'docs',
            files: ['docs/**', 'CHANGELOG/**', '**/*.md'],
            mode: 'all',
            type: 'docs',
            defaultSubject: '更新文档',
            markBreaking: false,
            skip: ['scope', 'breaking'],
        },
        {
            // 依赖清单或 lockfile 变更，摘要默认“更新依赖”。
            name: 'dependencies',
            files: [
                'package.json',
                'package-lock.json',
                'npm-shrinkwrap.json',
                'pnpm-lock.yaml',
                'yarn.lock',
                'bun.lock',
                'bun.lockb',
            ],
            mode: 'all',
            type: 'chore',
            scope: '📦 deps',
            defaultSubject: '更新依赖',
            markBreaking: false,
            skip: ['breaking'],
        },
        {
            // CI 配置和提交规范配置使用 chore(🤖 ci)。
            name: 'ci',
            files: ['.github/**', 'lefthook.yml', 'commitlint.config.js'],
            mode: 'all',
            type: 'chore',
            scope: '🤖 ci',
            defaultSubject: '更新 CI 配置',
            markBreaking: false,
            skip: ['breaking'],
        },
        {
            // 脚本和工具变更使用 chore(📦 packaging)。
            name: 'tooling',
            files: ['tool/**'],
            mode: 'all',
            type: 'chore',
            scope: '📦 packaging',
            defaultSubject: '更新工具脚本',
            markBreaking: false,
            skip: ['breaking'],
        },
    ],

    // 仓库级 scope 检测。当前示例适用于 Rust 项目，可按需修改或删除。
    commit_scopes: [
        {
            name: 'core',
            type: 'feat',
            description: 'Changes to the core library',
            patterns: ['/crates/core/**/*.rs'],
        },
        {
            name: 'build',
            type: 'chore',
            patterns: ['^/build\\.rs$', '^/justfile$'],
        },
        {
            name: 'test',
            type: 'test',
            description: 'Test-only changes',
            patterns: ['/tests/**'],
            // koji 的 [commit_scopes.ast_grep] 可等价写成 content；
            // 需要完整 AST 语义时用 match，例如调用 sg/ast-grep。
            content: {
                files: ['**/*.rs'],
                patterns: ['#\\[test\\]'],
            },
        },
    ],
}

// ============================================================================
// 2. 提交类型与提示配置
// ============================================================================

const useEmoji = true
const scopeEnumSeparator = ','

// 类型列表同时用于 czg 选择菜单、commitlint type-enum 和最终 emoji。
// https://github.com/ericrisco/rsc-harness/blob/2b316aab8a3d179e4e12db8cbd6f35c2e8f2c73b/skills/git-workflow/references/gitmoji.md
const types = [
    { value: 'feat', name: '✨ feat:     新增功能', emoji: '✨' },
    { value: 'fix', name: '🐛 fix:      修复缺陷', emoji: '🐛' },
    { value: 'docs', name: '📝 docs:     文档变更', emoji: '📝' },
    { value: 'perf', name: '⚡️ perf:     性能优化', emoji: '⚡️' },
    {
        value: 'refactor',
        name: '💡 refactor: 重构代码，既不修复缺陷也不新增功能',
        emoji: '💡',
    },
    { value: 'style', name: '💄 style:    不影响逻辑的格式调整', emoji: '💄' },
    { value: 'revert', name: '⏪ revert:   回滚之前的提交', emoji: '⏪' },
    { value: 'test', name: '✅ test:     新增或修正测试', emoji: '✅' },
    { value: 'chore', name: '🔧 chore:    琐碎操作，杂项维护', emoji: '🔧' },
]

const issuePrefixes = [
    { value: 'closes', name: 'closes:   关闭相关 ISSUE' },
    { value: 'refs', name: 'refs:     引用相关 ISSUE' },
]

const defaultScopes = ['api', 'ui', 'utils']
const defaultScopeOverrides = {
    chore: ['📦 packaging', '🤖 ci', '📝 logging', '📦 deps', '🔖 version'],
    test: ['e2eTest', 'unitTest'],
    docs: [],
}

// ============================================================================
// 3. 通用函数区
// ============================================================================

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

/**
 * 去掉 czg 输出中的 ANSI 颜色转义，便于解析和比较。
 */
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

// ----------------------------------------------------------------------------
// 3.1 读取暂存区文件
// ----------------------------------------------------------------------------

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
            // 删除的文件回退到 HEAD 内容。
        }
    }
    return ''
}

// ----------------------------------------------------------------------------
// 3.2 路径、glob 与内容匹配
// ----------------------------------------------------------------------------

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
        // 允许直接用 glob，例如 /crates/core/**/*.rs。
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

// ----------------------------------------------------------------------------
// 3.3 规则与 scope 检测
// ----------------------------------------------------------------------------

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
    const matchedTypes = matches.map(({ type }) => type)
    if (matchedTypes.length === 0 || matchedTypes.some((type) => !type)) {
        return ''
    }
    return new Set(matchedTypes).size === 1 ? matchedTypes[0] : ''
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

/**
 * 把路径规则转换成 czg 可直接使用的默认答案和跳题列表。
 */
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
    const defaultSubject = String(
        env.CZG_SUBJECT ||
            answers.defaultSubject ||
            config.defaultSubject ||
            ''
    ).trim()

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
        const ruleScopeType = ruleTypes.size === 1 ? [...ruleTypes][0] : ''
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

    // 跳过 type 但没有给值时默认 docs，避免生成 ": 描述"。
    if (skip.has('type') && !type) type = 'docs'

    return {
        rule: rule.name || '',
        type,
        scope,
        defaultSubject,
        scopeCandidates,
        markBreaking,
        skip: [...skip],
    }
}

/**
 * 为 footer 中的多个 ISSUE 复用同一个前缀。
 * 例如 "closes #1, #2" 会变成 "closes #1, closes #2"。
 */
function repeatIssuePrefix({ defaultMessage, footer }) {
    if (!defaultMessage) return defaultMessage

    const issueFooter =
        footer || (selectedIssues ? `\n\n${selectedIssues.trim()}` : '')
    if (!issueFooter) return defaultMessage

    const plain = issueFooter.replace(/\x1b\[[0-9;]*m/g, '')
    const match = plain.match(/(?:^|\n)\s*([^\s#]\S*)\s+(?=#\d)/)
    if (!match) {
        return footer ? defaultMessage : `${defaultMessage}${issueFooter}`
    }

    const prefix = match[1]
    const updatedFooter = issueFooter.replace(
        /(#\d+)(?:[,;]\s*|\s+)(?=#\d)/g,
        `$1, ${prefix} `
    )
    if (footer) {
        return updatedFooter === footer
            ? defaultMessage
            : defaultMessage.replace(footer, updatedFooter)
    }
    return `${defaultMessage}${updatedFooter}`
}

/**
 * subject 问题的动态提示。
 * 显示所选 type/scope，方便在输入描述前确认当前提交头。
 */
function subjectMessage(answers = {}) {
    const type = promptConfig.type || answers.type
    const scope = promptConfig.scope || answers.scope
    const typeLabel = stripAnsi(type).trim()
    const scopeLabel = (
        Array.isArray(scope)
            ? scope.map((value) => stripAnsi(value).trim())
            : [stripAnsi(scope)]
    )
        .filter(Boolean)
        .join(scopeEnumSeparator)

    if (!typeLabel) return '简要描述本次变更（使用祈使句）：\n'

    const emoji = useEmoji ? emojiByType.get(typeLabel) || '' : ''
    const typeWithEmoji = emoji ? `${emoji} ${typeLabel}` : typeLabel
    const header = `${typeWithEmoji}${scopeLabel ? `(${scopeLabel})` : ''}`
    return `${header}: 简要描述本次变更（使用祈使句）：\n`
}

/**
 * 统一最终提交头的 type、scope、破坏性标记和 emoji。
 */
function formatMessage({ defaultMessage, footer, type, scope, markBreaking }) {
    if (!defaultMessage) return defaultMessage

    const plainType = stripAnsi(type).trim()
    const plainScope = stripAnsi(scope).trim()
    const answeredBreaking = stripAnsi(markBreaking).trim() !== ''
    const effectiveType = promptConfig.type || plainType
    const effectiveScope = promptConfig.scope || plainScope
    const effectiveBreaking =
        typeof promptConfig.markBreaking === 'boolean'
            ? promptConfig.markBreaking
            : answeredBreaking
    const rewriteHeader =
        Boolean(promptConfig.type || promptConfig.scope) ||
        promptConfig.markBreaking === true

    if (!rewriteHeader || !effectiveType) {
        return repeatIssuePrefix({ defaultMessage, footer })
    }

    const ansiPrefix = defaultMessage.match(/^(?:\x1b\[[0-9;]*m)*/)[0]
    const plainMessage = defaultMessage.slice(ansiPrefix.length)
    const separator = plainMessage.indexOf(': ')
    if (separator === -1) {
        return repeatIssuePrefix({ defaultMessage, footer })
    }

    const emoji = useEmoji ? emojiByType.get(effectiveType) || '' : ''
    const emojiPrefix = emoji ? `${emoji} ` : ''
    const scopePart = effectiveScope ? `(${effectiveScope})` : ''
    const breakingPart = effectiveBreaking ? '!' : ''
    const header = `${effectiveType}${scopePart}${breakingPart}: ${emojiPrefix}`
    const message = `${ansiPrefix}${header}${plainMessage.slice(separator + 2)}`
    return repeatIssuePrefix({ defaultMessage: message, footer })
}

// ============================================================================
// 4. 运行时组装与导出
// ============================================================================

const selectedIssues = (process.env.CZG_ISSUES || '').trim()
const promptConfig = resolvePromptConfig(pathRuleConfig)
const issuePrefixHint = issuePrefixes.map(({ value }) => value).join(' / ')
const emojiByType = new Map(types.map(({ value, emoji }) => [value, emoji]))
const scopeChoices = promptConfig.scopeCandidates.map(
    ({ name, description }) => ({
        name: description ? `${name} — ${description}` : name,
        value: name,
    })
)

const prompt = definePrompt({
    alias: { fd: 'docs: fix typos' },
    messages: {
        type: '选择本次提交的变更类型：',
        scope: '选择本次变更的组件/范围（可选）：',
        customScope: '输入本次变更的组件/范围：',
        subject: subjectMessage,
        body: '补充详细的变更说明（可选），使用 "|" 换行：\n',
        markBreaking: '是否包含破坏性变更？（在 Commit Header 中添加 !，默认 N）',
        breaking: '请列出破坏性变更（可选），使用 "|" 换行：\n',
        footerPrefixesSelect: `选择关联的 ISSUE 前缀（可选，比如：${issuePrefixHint}）：`,
        customFooterPrefix: '输入 ISSUE 前缀：',
        footer: '关联的 ISSUE（可选，格式如 closes #31支持多个, refs #34；留空跳过）：\n',
        generatingByAI: '正在通过 AI 生成提交描述...',
        generatedSelectByAI: '选择 AI 生成的提交描述：',
        confirmCommit: '确认使用以上提交信息吗？',
    },
    types,
    useEmoji,
    emojiAlign: 'center',
    useAI: false,
    aiNumber: 1,
    themeColorCode: '',
    scopes: scopeChoices.length > 1 ? scopeChoices : defaultScopes,
    scopeOverrides: scopeChoices.length > 1 ? {} : defaultScopeOverrides,
    enableMultipleScopes: true,
    scopeEnumSeparator,
    allowCustomScopes: true,
    allowEmptyScopes: true,
    customScopesAlign: 'top',
    customScopesAlias: '自定义',
    emptyScopesAlias: '跳过',
    upperCaseSubject: null,
    markBreakingChangeMode: true,
    // 不再根据 commit type 强制显示破坏性变更描述。
    allowBreakingChanges: [],
    breaklineNumber: 100,
    breaklineChar: '|',
    skipQuestions: [
        ...new Set([
            ...promptConfig.skip,
            ...(selectedIssues ? ['footerPrefix', 'footer'] : []),
        ]),
    ],
    issuePrefixes,
    // top 表示“跳过/自定义”置顶，closes/refs 在分隔线下方；
    // 如果希望 closes/refs 置顶，可改为 bottom。
    customIssuePrefixAlign: 'top',
    emptyIssuePrefixAlias: '跳过',
    customIssuePrefixAlias: '自定义',
    allowCustomIssuePrefix: true,
    allowEmptyIssuePrefix: true,
    confirmColorize: true,
    maxHeaderLength: Infinity,
    maxSubjectLength: Infinity,
    minSubjectLength: 0,
    defaultBody: '',
    defaultIssues: selectedIssues,
    defaultType: promptConfig.type,
    defaultScope: promptConfig.scope,
    defaultSubject: promptConfig.defaultSubject,
    formatMessageCB: formatMessage,
})

const commitlintConfig = defineConfig({
    rules: {
        'type-enum': [2, 'always', types.map(({ value }) => value)],
        'type-empty': [2, 'never'],
        'subject-empty': [2, 'never'],
    },
    prompt,
})

// 手动查看当前暂存区命中的规则：
//   node commitlint.config.js
if (require.main === module) {
    console.log(JSON.stringify(promptConfig, null, 2))
}

module.exports = commitlintConfig
