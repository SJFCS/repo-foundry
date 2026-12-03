'use strict'

const { spawnSync } = require('node:child_process')

/**
 * Git 是唯一读取暂存区的地方。其他模块只消费这里返回的数据。
 */

function runGit(args, options = {}) {
    const result = spawnSync('git', args, {
        cwd: options.cwd || process.cwd(),
        encoding: 'utf8',
        maxBuffer: 20 * 1024 * 1024,
        stdio: ['ignore', 'pipe', 'ignore'],
    })
    return result.status === 0 ? result.stdout : ''
}

function readRepositoryRoot(cwd = process.cwd()) {
    return runGit(['rev-parse', '--show-toplevel'], { cwd }).trim()
}

function readStagedFiles(cwd = process.cwd()) {
    return runGit(['diff', '--cached', '--name-only'], { cwd })
        .split(/\r?\n/)
        .filter(Boolean)
}

function readStagedDiff({
    cwd = process.cwd(),
    ignore = [],
    allChanges = false,
    limit = Infinity,
} = {}) {
    const revision = allChanges ? 'HEAD' : '--cached'
    const excludes = ignore.map((item) => `:(exclude)${item}`)
    const diff = runGit(
        ['diff', '--no-ext-diff', revision, '--', ...excludes],
        { cwd }
    )
    return Number.isFinite(limit) ? diff.slice(0, limit) : diff
}

function createStagedContext(files = [], diff = '') {
    return {
        files: [...files],
        diff,
    }
}

module.exports = {
    runGit,
    readRepositoryRoot,
    readStagedFiles,
    readStagedDiff,
    createStagedContext,
}
