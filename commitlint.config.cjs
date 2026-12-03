'use strict'

/**
 * commitlint + czg 适配入口。
 *
 * 规则在 .commitlint-czg。
 * 此文件只负责把统一上下文转换为 commitlint 和 cz-git 所需的格式。
 */

const policy = require('./.commitlint-czg/policy.cjs')
const { createCommitlintConfig } = require('./.commitlint-czg/commitlint.cjs')
const { createCzgPrompt, toPromptState } = require('./.commitlint-czg/czg.cjs')
const { contextFromEnvironment, } = require('./.commitlint-czg/workflow.cjs')

const context = contextFromEnvironment(process.env, { policy })
const prompt = createCzgPrompt(policy, context)
const commitlintConfig = createCommitlintConfig(policy, prompt)

const debugEnabled =
    process.env.COMMITLINT_DEBUG === '1' ||
    require.main === module

if (debugEnabled) {
    console.error(JSON.stringify(toPromptState(context), null, 2))
}

module.exports = commitlintConfig
