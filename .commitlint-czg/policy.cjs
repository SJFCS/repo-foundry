'use strict'

/**
 * 提交规范的唯一事实来源。
 *
 * 这里只描述规则，不读取 Git、不解析环境变量、不调用 AI，也不依赖 czg 或
 * commitlint。交互适配器负责把本文件转换成对应工具的配置。
 */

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

/**
 * 按暂存区路径自动填充答案或跳过问题。
 *
 * files: 路径 glob，可写字符串或数组；! 开头表示排除
 * mode: all = 所有暂存文件都匹配；any = 任意一个文件匹配
 * type/scope: 自动填入答案，并跳过对应问题
 * markBreaking: true/false 自动回答破坏性变更
 * defaultSubject: subject 输入框的预置值
 * skip: 额外跳过的问题
 */
const pathRules = {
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
            // 覆盖 commitlint 入口及 .commitlint-czg/ 下的提交模块。
            name: 'commit-config',
            files: [
                'commitlint.config.js',
                'commitlint.config.cjs',
                '.commitlint-czg/**',
            ],
            mode: 'all',
            type: 'fix',
        },
        {
            name: 'tooling',
            files: ['tools/**'],
            mode: 'all',
            type: 'chore',
            scope: '📦 packaging',
            defaultSubject: '更新工具脚本',
            markBreaking: false,
            skip: ['breaking'],
        },
    ],
}

module.exports = {
    types,
    issuePrefixes,
    issuePrefixHint: issuePrefixes.map(({ value }) => value).join(' / '),
    useEmoji: true,
    scopeEnumSeparator: ',',
    defaultScopes,
    defaultScopeOverrides,
    pathRules,
    ai: {
        diffLimit: 7800,
        subjectLimit: 65,
        subjectLimitThreshold: 90,
        defaultEndpoint: 'https://api.openai.com/v1',
        defaultModel: 'gpt-4o-mini',
        ignore: [],
    },
}
