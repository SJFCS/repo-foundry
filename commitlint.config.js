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
// commit_scopes：作用域检测，等价于 koji 的 [[commit_scopes]]
// - patterns: 正则，匹配 "/暂存路径"
// - files: glob 包含
// - exclude: 正则排除
// - content: { files, patterns } 对暂存内容做正则匹配
// - match: ({ files, readFile }) => boolean 自定义判断
// - type: 可选，scope 所属的提交类型
// - defaultSubject: 可选，scope 命中时的摘要；多个同 type scope 都有值时合并
// - 恰好一个 scope 命中时自动填入；多个命中且 type 相同时自动填入 type
//   和合并后的 scope（跳过 scope 提问），type 不同时只作为未勾选的候选
// - 多条规则的部分文件命中时也会合并 scope；type 相同时同样自动填 type
//   和合并后的 scope，命中多个 type 时回到手动选择
// scopeMode: candidates（默认，提示候选）| first（取第一个）| join（逗号合并）
//
// 除路径规则外，也可以手动覆盖：
//   CZG_TYPE=docs CZG_SCOPE=api git commit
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
            files: ['.github/**', 'lefthook.yml'],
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
            files: ['tool/**', 'commitlint.config.js'],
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
            files: ['crates/core/**/*.rs'],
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
            files: ['tests/**'],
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
const issuePrefixHint = issuePrefixes.map(({ value }) => value).join(' / ')
const emojiByType = new Map(types.map(({ value, emoji }) => [value, emoji]))

const defaultScopes = ['api', 'ui', 'utils']
const defaultScopeOverrides = {
    chore: ['📦 packaging', '🤖 ci', '📝 logging', '📦 deps', '🔖 version'],
    test: ['e2eTest', 'unitTest'],
    docs: [],
}

// ============================================================================
// 3. 通用函数区
// ============================================================================

const ISSUE_PREFIX_PATTERN = /(?:^|\n)\s*([^\s#]\S*)\s+(?=#\d)/
const ISSUE_SEPARATOR_PATTERN = /(#\d+)(?:[,;]\s*|\s+)(?=#\d)/g
const warnedPatterns = new Set()
const warnedMatchers = new Set()

/**
 * 去掉 czg 输出中的 ANSI 颜色转义，便于解析和比较。
 */
function stripAnsi(value) {
    return String(value || '').replace(/\x1b\[[0-9;]*m/g, '')
}

/**
 * 把单值或数组配置统一成数组，并过滤空值。
 */
function asArray(value) {
    if (Array.isArray(value)) return value.filter(Boolean)
    return value ? [value] : []
}

/**
 * 把数组或逗号分隔的配置统一成字符串列表。
 */
function toList(value) {
    if (Array.isArray(value)) return value.filter(Boolean)
    return String(value || '')
        .split(',')
        .map((item) => item.trim())
        .filter(Boolean)
}

/**
 * 同一个配置错误只提醒一次，避免 czg 多次生成预览时刷屏。
 */
function warnOnce(store, key, message) {
    if (store.has(key)) return
    store.add(key)
    console.warn(message)
}

// ----------------------------------------------------------------------------
// 3.1 读取暂存区文件
// ----------------------------------------------------------------------------

/**
 * 返回当前暂存区中的文件路径列表；Git 不可用时返回空数组。
 */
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

/**
 * 读取暂存区中的文件内容。
 * 删除的文件无法从索引读取时回退到 HEAD；新建文件则使用暂存区版本。
 */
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

/**
 * 使用 Node.js 原生 path.matchesGlob 做 glob 匹配。
 */
function matchesPattern(file, pattern) {
    try {
        return path.matchesGlob(file, pattern)
    } catch {
        return false
    }
}

function matchesGlobList(file, patterns) {
    // 同时尝试相对路径和带前导 "/" 的路径，兼容 koji 风格的 "/src/**"。
    const values = [file, `/${file}`]
    return asArray(patterns).some((pattern) =>
        values.some((value) => matchesPattern(value, pattern))
    )
}

function matchesRegexList(file, patterns) {
    return asArray(patterns).some((pattern) =>
        testRegex(pattern, `/${file}`, 'scope.patterns')
    )
}

/**
 * 对暂存内容执行正则，非法正则只警告一次。
 */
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

/**
 * 匹配 scope.content。match 回调优先于 patterns/regex。
 */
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

    const patterns = asArray(content.patterns)
    return eligible.some((file) => {
        const text = readFile(file)
        return patterns.some((pattern) =>
            testRegex(pattern, text, 'content.patterns')
        )
    })
}

/**
 * scope 的排除规则优先于包含规则。
 */
function isExcluded(scope, file) {
    return matchesRegexList(file, scope.exclude)
}

/**
 * scope 命中条件是 OR：
 * patterns、files、content、match 任意一项通过即可。
 */
function matchesScope(scope, files, readFile) {
    const candidates = files.filter((file) => !isExcluded(scope, file))
    if (candidates.length === 0) return false

    if (candidates.some((file) => matchesRegexList(file, scope.patterns))) {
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

/**
 * 判断一条路径规则是否命中暂存文件。
 * mode=all 要求全部文件匹配；mode=any 允许任意文件匹配。
 */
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

/**
 * 忽略 rule.mode，用 any 语义检测“部分文件命中”，
 * 供多规则 scope 合并使用。
 */
function matchesRuleAny(rule, files) {
    return matchesRule({ ...rule, mode: 'any' }, files)
}

/**
 * 选择最终路径规则。
 */
function findRule(rules, files, env) {
    if (env.CZG_NO_RULES === '1') return undefined
    if (files.length === 0) return undefined
    return rules.find((rule) => matchesRule(rule, files))
}

/**
 * 收集所有“至少命中一个暂存文件”的路径规则，用于合并 scope。
 */
function detectRuleMatches(rules, files, env) {
    if (env.CZG_NO_RULES === '1' || files.length === 0) return []

    return rules
        .filter((rule) => rule && matchesRuleAny(rule, files))
        .map((rule) => ({
            type: String(rule.type || '').trim(),
            description: rule.description || '',
            defaultSubject: String(rule.defaultSubject || '').trim(),
            scopes: asArray(rule.scope)
                .map((value) => String(value || '').trim())
                .filter(Boolean),
        }))
}

/**
 * 按 commit_scopes 顺序检测 scope，并按 name 去重。
 */
function detectScopeMatches(config, files, readFile, env) {
    if (env.CZG_NO_SCOPES === '1') return []

    const scopes = Array.isArray(config.commit_scopes)
        ? config.commit_scopes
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
            defaultSubject: String(scope.defaultSubject || '').trim(),
        })
    }
    return matches
}

/**
 * 只有所有命中项都带 type 且 type 一致时才返回该 type。
 */
function sharedScopeType(matches) {
    const matchedTypes = matches.map(({ type }) => type)
    if (matchedTypes.length === 0 || matchedTypes.some((type) => !type)) {
        return ''
    }
    return new Set(matchedTypes).size === 1 ? matchedTypes[0] : ''
}

/**
 * 为同一个文件路径缓存内容读取结果，避免重复执行 git show。
 */
function createReadFile(options) {
    const cache = new Map()
    const reader = options.readFile || readStagedFile
    return (file) => {
        if (!cache.has(file)) cache.set(file, reader(file))
        return cache.get(file)
    }
}

// ----------------------------------------------------------------------------
// 3.4 提示状态解析
// ----------------------------------------------------------------------------

/**
 * 先处理与 scope 无关的答案：type、scope、摘要、破坏性标记和跳过项。
 * 环境变量优先级高于路径规则，路径规则又高于全局默认值。
 */
function createInitialPromptState({ rule, config, env }) {
    const skip = new Set(toList(rule.skip))
    const type = String(env.CZG_TYPE || rule.type || '').trim()
    const rawScope = env.CZG_SCOPE || rule.scope
    const scope = Array.isArray(rawScope)
        ? rawScope.join(',')
        : String(rawScope || '').trim()
    const body = String(env.CZG_BODY || config.defaultBody || '').trim()
    const defaultSubject = String(
        env.CZG_SUBJECT || rule.defaultSubject || config.defaultSubject || ''
    ).trim()
    let markBreaking = rule.markBreaking

    if (env.CZG_MARK_BREAKING === '1') markBreaking = true
    if (env.CZG_MARK_BREAKING === '0') markBreaking = false

    if (type) skip.add('type')
    if (scope) skip.add('scope')
    if (typeof markBreaking === 'boolean') skip.add('markBreaking')

    // AI 摘要走 tools/czg-ai-better.js：普通模式下跳过其余交互，只保留确认步骤。
    if (env.CZG_AI_FAST === '1') {
        for (const question of [
            'body',
            'markBreaking',
            'breaking',
            'footerPrefix',
            'footer',
        ]) {
            skip.add(question)
        }
        if (defaultSubject) skip.add('subject')
    }

    // 需要手动重选 type 时，不要跳过 type 提问。
    if (env.CZG_AI_MANUAL_TYPE === '1') {
        skip.delete('type')
    }

    return {
        type,
        scope,
        body,
        defaultSubject,
        markBreaking,
        skip,
        scopeCandidates: [],
    }
}

/**
 * 根据 scopeMode 把多个 scope 命中结果整理成可直接采用的答案。
 *
 * - first：只取第一个
 * - join：合并全部
 * - candidates：同 type 时合并；type 冲突时交给用户勾选
 */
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

/**
 * 把 scope 选择结果写回提示状态；只有缺失的 type 才会被自动补齐。
 */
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

/**
 * 多个同 type 的 scope 都配置了 defaultSubject 时，合并全部摘要。
 * 任一项缺失摘要时回退到当前规则或顶层配置。
 */
function resolveDefaultSubject({
    env,
    config,
    rule,
    type,
    ruleMatches,
    scopeMatches,
}) {
    if (env.CZG_SUBJECT) return env.CZG_SUBJECT.trim()

    const candidates = [
        ...ruleMatches
            .filter(({ scopes }) => scopes.length > 0)
            .map(({ type: scopeType, defaultSubject }) => ({
                type: scopeType,
                defaultSubject,
            })),
        ...scopeMatches.map(({ type: scopeType, defaultSubject }) => ({
            type: scopeType,
            defaultSubject,
        })),
    ].filter(({ type: scopeType }) => type && scopeType === type)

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
        rule.defaultSubject || config.defaultSubject || subjects[0] || ''
    ).trim()
}

/**
 * 解析 scope。
 *
 * 先尝试合并“部分命中的路径规则”携带的 scope；没有可用结果时，
 * 再使用 commit_scopes 做仓库级 scope 检测。
 */
function resolveScopes(state, { scopeMode, ruleMatches, scopeMatches }) {
    if (state.skip.has('scope')) return

    const ruleScopeMatches = ruleMatches.flatMap(
        ({ scopes, description, type }) =>
            scopes.map((name) => ({ name, description, type }))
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
        return
    }

    applyScopeSelection(state, selectScopes(scopeMatches, scopeMode))
}

/**
 * 跳过 type 却没有 type 时，commit message 会变成 ": 描述"。
 * 这里恢复 type 提问，而不是悄悄使用一个与规则无关的默认类型。
 */
function ensureTypeSelectionAvailable(state) {
    if (!state.skip.has('type') || state.type) return
    state.skip.delete('type')
    console.warn(
        '[commit-prompt] 跳过 type 但未提供 type，已恢复 type 提问。'
    )
}

/**
 * 把路径规则转换成 czg 可直接使用的默认答案和跳题列表。
 */
function resolvePromptConfig(config = {}, options = {}) {
    const env = options.env || process.env
    const rules = Array.isArray(config.rules) ? config.rules : []
    const stagedFiles = options.stagedFiles ?? readStagedFiles()
    const readFile = createReadFile(options)
    const rule = findRule(rules, stagedFiles, env) || {}
    const ruleMatches = detectRuleMatches(rules, stagedFiles, env)
    const scopeMatches = detectScopeMatches(
        config,
        stagedFiles,
        readFile,
        env
    )
    const state = createInitialPromptState({
        rule,
        config,
        env,
    })

    resolveScopes(state, {
        scopeMode: String(
            env.CZG_SCOPE_MODE || config.scopeMode || 'candidates'
        ).toLowerCase(),
        ruleMatches,
        scopeMatches,
    })
    ensureTypeSelectionAvailable(state)
    state.defaultSubject = resolveDefaultSubject({
        env,
        config,
        rule,
        type: state.type,
        ruleMatches,
        scopeMatches,
    })

    return {
        rule: rule.name || '',
        type: state.type,
        scope: state.scope,
        body: state.body,
        defaultSubject: state.defaultSubject,
        scopeCandidates: state.scopeCandidates,
        markBreaking: state.markBreaking,
        skip: [...state.skip],
    }
}

// ----------------------------------------------------------------------------
// 3.5 提交消息格式化
// ----------------------------------------------------------------------------

/**
 * 根据 type 取 emoji；关闭 emoji 或类型未知时返回空串。
 */
function getTypeEmoji(type) {
    return useEmoji ? emojiByType.get(type) || '' : ''
}

/**
 * 找到 footer 中第一个 ISSUE 前缀，例如 "closes #1, #2" 里的 "closes"。
 */
function findIssuePrefix(footer) {
    const plain = stripAnsi(footer)
    const match = plain.match(ISSUE_PREFIX_PATTERN)
    return match ? match[1] : ''
}

/**
 * 为同一行中的多个 ISSUE 补上前缀。
 * 例如 "closes #1, #2" 会变成 "closes #1, closes #2"。
 */
function repeatIssuePrefixes(footer, prefix) {
    if (!prefix) return footer
    return footer.replace(ISSUE_SEPARATOR_PATTERN, `$1, ${prefix} `)
}

/**
 * 统一 ISSUE footer：
 * - 有 footer 时使用用户输入；
 * - 没有 footer 但设置了 CZG_ISSUES 时使用环境变量值；
 * - 为多 ISSUE 自动补齐相同前缀。
 */
function normalizeIssueFooter(footer) {
    const source =
        footer || (selectedIssues ? `\n\n${selectedIssues.trim()}` : '')
    if (!source) return ''
    return repeatIssuePrefixes(source, findIssuePrefix(source))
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

    const emoji = getTypeEmoji(typeLabel)
    const typeWithEmoji = emoji ? `${emoji} ${typeLabel}` : typeLabel
    const header = `${typeWithEmoji}${scopeLabel ? `(${scopeLabel})` : ''}`
    return `${header}: 简要描述本次变更（使用祈使句）：\n`
}

/**
 * 按 czg 的默认格式组装提交信息，避免解析 defaultMessage 字符串。
 */
function composeCommitMessage({ header, subject, body, breaking, footer }) {
    let message = `${header}${subject || ''}`
    if (body) message += `\n\n${body}`
    if (breaking) message += `\n\nBREAKING CHANGE: ${breaking}`
    if (footer) message += footer
    return message
}

/**
 * 统一最终提交头的 type、scope、破坏性标记和 emoji。
 *
 * czg 会把结构化字段和默认消息一起传给回调。路径规则命中时，
 * 用结构化字段重新组装，避免依赖 ": " 分隔符做脆弱解析。
 */
function formatMessage({
    defaultMessage,
    footer,
    type,
    scope,
    markBreaking,
    subject,
    body,
    breaking,
}) {
    // subject 被跳过时，使用 AI 或规则预置的摘要。
    const resolvedSubject = subject || promptConfig.defaultSubject
    const resolvedBody = body || promptConfig.body
    if (!defaultMessage || !resolvedSubject) return defaultMessage

    const resolvedType = promptConfig.type || stripAnsi(type).trim()
    const resolvedScope = promptConfig.scope || stripAnsi(scope).trim()
    const resolvedBreaking =
        typeof promptConfig.markBreaking === 'boolean'
            ? promptConfig.markBreaking
            : stripAnsi(markBreaking).trim() !== ''
    if (!resolvedType) return defaultMessage

    const emoji = getTypeEmoji(resolvedType)
    const scopePart = resolvedScope ? `(${resolvedScope})` : ''
    const header = `${resolvedType}${scopePart}${resolvedBreaking ? '!' : ''
        }: ${emoji ? `${emoji} ` : ''}`
    return composeCommitMessage({
        header,
        subject: resolvedSubject,
        body: resolvedBody,
        breaking,
        footer: normalizeIssueFooter(footer),
    })
}

/**
 * AI 提示词配置。
 * 在 commitlint.config.js 中修改，避免把提示词散落在包装脚本里。
 */
function buildAiQuestion({
    types = [],
    scopes = [],
    scopeOverrides = {},
    defaultType = '',
    defaultScope = '',
    maxSubjectLength = 65,
    diff = '',
    bilingual = false,
} = {}) {
    const typeList = types.length ? types.join(', ') : '(none)'
    const scopeList = scopes.length ? scopes.join(', ') : '(none)'
    const overrideLines = Object.entries(scopeOverrides)
        .map(([type, values]) => {
            const list = (Array.isArray(values) ? values : [values])
                .map((value) =>
                    value && typeof value === 'object'
                        ? value.value || value.name
                        : value
                )
                .filter(Boolean)
            return list.length ? `  - ${type}: ${list.join(', ')}` : ''
        })
        .filter(Boolean)
        .join('\n')
    const languageInstruction = bilingual
        ? [
              'Use Chinese + English for both subject and body.',
              'Subject format: "中文标题 / English title".',
              'Body format: "中文说明：..." followed by "\\n\\nEnglish: ...".',
          ].join('\n')
        : 'Use Chinese for subject and body.'

    return `Analyze the following Git diff and produce one commit message.
Available types: ${typeList}
Available scopes: ${scopeList}
Current rule-selected type: ${defaultType || '(none)'}
Current rule-selected scope: ${defaultScope || '(none)'}
${overrideLines ? `Type-specific scopes:\n${overrideLines}\n` : ''}
Return only one JSON object, without Markdown fences:
{"type":"<one available type>","scope":"<one available scope or empty string>","subject":"<concise imperative subject, no type/scope prefix, at most ${maxSubjectLength} characters>","body":"<detailed explanation; do not repeat the subject>"}

${languageInstruction}

Git diff:
\`\`\`diff
${diff}
\`\`\``
}

/**
 * 只有一个候选 scope 时没有选择意义，保留默认 scope 列表；
 * 多个候选时改用自动检测结果，并关闭 type 专属 scopeOverrides。
 */
function createScopePromptOptions(candidates) {
    const choices = candidates.map(({ name, description }) => ({
        name: description ? `${name} — ${description}` : name,
        value: name,
    }))
    if (choices.length > 1) {
        return { scopes: choices, scopeOverrides: {} }
    }
    return {
        scopes: defaultScopes,
        scopeOverrides: defaultScopeOverrides,
    }
}

// ============================================================================
// 4. 运行时组装与导出
// ============================================================================

const selectedIssues = (process.env.CZG_ISSUES || '').trim()
const promptConfig = resolvePromptConfig(pathRuleConfig)
const scopePromptOptions = createScopePromptOptions(
    promptConfig.scopeCandidates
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
    // czg 内置 AI 模式会固定先问 type，并绕过 skipQuestions。
    // AI 摘要由 tools/czg-ai-better.js 生成，再以普通模式启动 czg。
    useAI: false,
    aiNumber: 1,
    aiQuestionCB: buildAiQuestion,
    themeColorCode: '',
    scopes: scopePromptOptions.scopes,
    scopeOverrides: scopePromptOptions.scopeOverrides,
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
    defaultBody: promptConfig.body,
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
