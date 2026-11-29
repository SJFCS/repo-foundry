// czg 提交规则：按暂存区路径自动填充答案或跳过问题。
// 规则从上到下匹配，命中第一条后停止；未命中时保持正常交互。
//
// files: 路径 glob，可写字符串或数组；! 开头表示排除
// mode:  all = 所有暂存文件都匹配；any = 任意一个文件匹配
// type/scope: 自动填入答案，并跳过对应问题
// markBreaking: true/false 自动回答破坏性变更；false 等价于 No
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
//   CZG_NO_RULES=1 git commit
//   CZG_NO_SCOPES=1 git commit
//   CZG_SCOPE_MODE=first git commit
module.exports = {
    scopeMode: 'candidates',
    rules: [
        {
            name: 'docs',
            files: ['docs/**', 'CHANGELOG/**', '**/*.md', "ai.sh.md"],
            mode: 'all',
            type: 'docs',
            markBreaking: false,
            skip: ['scope', 'breaking'],
        },
        // 示例：CI 变更自动使用 chore(🤖 ci)
        {
            name: 'ci',
            files: ['.github/**', 'lefthook.yml', "commitlint.config.js"],
            mode: 'all',
            type: 'chore',
            scope: '🤖 ci',
            markBreaking: false,
            skip: ['breaking'],
        },
        // 示例：tool/ 变更自动使用 chore(📦 packaging)
        {
            name: 'tooling',
            files: ['tool/**', "commit-prompt.config.js", "commit-prompt-rules.js"],
            mode: 'all',
            type: 'chore',
            scope: '📦 packaging',
            markBreaking: false,
            skip: ['breaking'],
        },
    ],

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
