'use strict'

const assert = require('node:assert/strict')
const { spawnSync } = require('node:child_process')
const path = require('node:path')
const test = require('node:test')

const policy = require('../policy.cjs')
const { prepareContext, serializeContext } = require('../workflow.cjs')

test('commitlint entry consumes the serialized context', () => {
    const context = prepareContext({
        policy,
        files: ['package.json'],
        env: {
            CZG_TYPE: 'fix',
            CZG_SCOPE: '📦 deps',
            CZG_SUBJECT: '修复依赖锁定',
        },
    })
    const root = path.resolve(__dirname, '../../..')
    const result = spawnSync(
        process.execPath,
        [
            '-e',
            [
                "const config = require('./commitlint.config.cjs')",
                'console.log(JSON.stringify({',
                '  type: config.prompt.defaultType,',
                '  scope: config.prompt.defaultScope,',
                '  subject: config.prompt.defaultSubject,',
                '  skip: config.prompt.skipQuestions,',
                '  types: config.rules["type-enum"][2],',
                '}))',
            ].join('\n'),
        ],
        {
            cwd: root,
            encoding: 'utf8',
            env: {
                ...process.env,
                CZG_COMMIT_CONTEXT: serializeContext(context),
            },
        }
    )

    assert.equal(result.status, 0, result.stderr)
    const output = JSON.parse(result.stdout)
    assert.equal(output.type, 'fix')
    assert.equal(output.scope, '📦 deps')
    assert.equal(output.subject, '修复依赖锁定')
    assert.ok(output.skip.includes('type'))
    assert.ok(output.skip.includes('scope'))
    assert.ok(output.types.includes('refactor'))
})
