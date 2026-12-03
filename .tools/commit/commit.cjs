#!/usr/bin/env node
'use strict'

const { spawnSync } = require('node:child_process')

const policy = require('./policy.cjs')
const {
    readRepositoryRoot,
    readStagedDiff,
    readStagedFiles,
} = require('./context.cjs')
const { loadAiSettings, requestCompletion } = require('./ai/client.cjs')
const {
    CONTEXT_ENV,
    prepareContext,
    serializeContext,
    enrichWithAi,
} = require('./workflow.cjs')
const { createSpinner } = require('./spinner.cjs')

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
        readRepositoryRoot() || process.cwd()
    process.chdir(repoRoot)

    const baseEnv = { ...process.env }
    delete baseEnv[CONTEXT_ENV]
    if (
        args.includes('--no-ai') ||
        baseEnv.CZG_NO_AI === '1' ||
        baseEnv.CZG_SUBJECT
    ) {
        runCzg(repoRoot, czgArgs, baseEnv)
        return
    }

    const files = readStagedFiles(repoRoot)
    const context = prepareContext({
        policy,
        files,
        env: baseEnv,
    })
    const settings = loadAiSettings({
        repoRoot,
        env: baseEnv,
        defaultEndpoint: policy.ai.defaultEndpoint,
        defaultModel: policy.ai.defaultModel,
    })
    if (!settings.token) {
        console.error('[czg-ai] 未配置 AI Key，使用普通提交模式。')
        runCzg(repoRoot, czgArgs, baseEnv)
        return
    }

    const diff = readStagedDiff({
        cwd: repoRoot,
        ignore: policy.ai.ignore,
        allChanges: baseEnv.CZ_ALL_CHANGE_MODE === '1',
        limit: policy.ai.diffLimit,
    })
    if (!diff.trim()) {
        runCzg(repoRoot, czgArgs, baseEnv)
        return
    }

    let enriched
    const spinner = createSpinner('[czg-ai] 正在生成 AI 摘要...')
    try {
        enriched = await enrichWithAi({
            policy,
            context,
            diff,
            settings,
            env: baseEnv,
            request: ({ settings: aiSettings, question }) =>
                requestCompletion({
                    settings: aiSettings,
                    question,
                }),
        })
        spinner.stop('[czg-ai] AI 摘要已生成')
    } catch (error) {
        spinner.fail('[czg-ai] AI 生成失败')
        console.error(
            `[czg-ai] AI 生成失败，使用普通提交模式：${error.message}`
        )
        runCzg(repoRoot, czgArgs, baseEnv)
        return
    }

    for (const warning of enriched.interaction.warnings) {
        console.error(warning)
    }
    runCzg(repoRoot, czgArgs, {
        ...baseEnv,
        [CONTEXT_ENV]: serializeContext(enriched),
    })
}

main().catch((error) => {
    console.error(`[czg-ai] ${error.message}`)
    process.exit(1)
})
