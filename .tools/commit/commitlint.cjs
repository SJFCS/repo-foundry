'use strict'

const { defineConfig } = require('cz-git')

function createCommitlintConfig(policy, prompt) {
    return defineConfig({
        // conventional-commits-parser 的默认 headerPattern 不识别破坏性标记，
        // 需要显式支持 "feat!:" 和 "feat(scope)!:" 这类提交头。
        parserPreset: {
            name: 'conventional-changelog-conventionalcommits',
            parserOpts: {
                headerPattern: /^(\w*)(?:\((.*)\))?!?: (.*)$/,
                headerCorrespondence: ['type', 'scope', 'subject'],
            },
        },
        rules: {
            'type-enum': [
                2,
                'always',
                policy.types.map(({ value }) => value),
            ],
            'type-empty': [2, 'never'],
            'subject-empty': [2, 'never'],
        },
        prompt,
    })
}

module.exports = {
    createCommitlintConfig,
}
