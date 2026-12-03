'use strict'

const assert = require('node:assert/strict')
const test = require('node:test')

const policy = require('../policy.cjs')
const { prepareContext, enrichWithAi } = require('../workflow.cjs')

function response(value) {
    return JSON.stringify(value)
}

test('path-rule type wins while a valid AI scope is retained', async () => {
    const original = prepareContext({
        policy,
        files: ['package.json'],
        env: {},
    })
    const context = await enrichWithAi({
        policy,
        context: original,
        diff: 'diff',
        settings: {},
        request: async () =>
            response({
                type: 'feat',
                scope: '📦 deps',
                subject: 'feat: update packages',
                body: 'upgrade dependencies',
            }),
        env: {},
    })

    assert.equal(context.commit.type, 'chore')
    assert.equal(context.commit.scope, '📦 deps')
    assert.equal(context.commit.subject, 'update packages')
    assert.equal(context.commit.body, 'upgrade dependencies')
    assert.ok(context.interaction.skip.includes('subject'))
    assert.ok(context.interaction.skip.includes('body'))
})

test('AI priorities can override rule defaults', async () => {
    const context = prepareContext({
        policy,
        files: ['src/feature.js'],
        env: {
            CZG_AI_TYPE_PRIORITY: 'ai',
            CZG_AI_SCOPE_PRIORITY: 'ai',
        },
    })
    const enriched = await enrichWithAi({
        policy,
        context,
        diff: 'diff',
        settings: {},
        request: async () =>
            response({
                type: 'feat',
                scope: 'api',
                subject: 'add feature',
            }),
        env: {
            CZG_AI_TYPE_PRIORITY: 'ai',
            CZG_AI_SCOPE_PRIORITY: 'ai',
        },
    })

    assert.equal(enriched.commit.type, 'feat')
    assert.equal(enriched.commit.scope, 'api')
})

test('AI-selected type and scope skip duplicate questions', async () => {
    const context = prepareContext({
        policy,
        files: ['src/feature.js'],
        env: {},
    })
    const enriched = await enrichWithAi({
        policy,
        context,
        diff: 'diff',
        settings: {},
        request: async () =>
            response({
                type: 'feat',
                scope: 'api',
                subject: 'add feature',
            }),
        env: {},
    })

    assert.equal(enriched.commit.type, 'feat')
    assert.equal(enriched.commit.scope, 'api')
    assert.ok(enriched.interaction.skip.includes('type'))
    assert.ok(enriched.interaction.skip.includes('scope'))
    assert.ok(enriched.interaction.skip.includes('subject'))
})

test('retries once when AI chooses a type with strict scopes', async () => {
    const context = prepareContext({
        policy,
        files: ['src/feature.js'],
        env: { CZG_AI_TYPE_PRIORITY: 'ai' },
    })
    const replies = [
        response({
            type: 'chore',
            scope: 'invalid',
            subject: 'update maintenance',
        }),
        response({
            type: 'chore',
            scope: '📦 packaging',
            subject: 'update maintenance',
        }),
    ]
    let calls = 0
    const enriched = await enrichWithAi({
        policy,
        context,
        diff: 'diff',
        settings: {},
        request: async () => replies[calls++],
        env: { CZG_AI_TYPE_PRIORITY: 'ai' },
    })

    assert.equal(calls, 2)
    assert.equal(enriched.commit.type, 'chore')
    assert.equal(enriched.commit.scope, '📦 packaging')
})

test('AI receives scopes discovered from conflicting path rules', async () => {
    const customPolicy = {
        ...policy,
        pathRules: {
            scopeMode: 'candidates',
            rules: [
                {
                    name: 'frontend',
                    files: ['web/**'],
                    type: 'feat',
                    scope: 'web-client',
                },
                {
                    name: 'backend',
                    files: ['api/**'],
                    type: 'fix',
                    scope: 'http-api',
                },
            ],
        },
    }
    const context = prepareContext({
        policy: customPolicy,
        files: ['web/app.js', 'api/server.js'],
        env: { CZG_AI_TYPE_PRIORITY: 'ai' },
    })
    context.interaction.candidates = {
        scope: [
            { name: 'web-client', type: 'feat' },
            { name: 'http-api', type: 'fix' },
        ],
    }
    const enriched = await enrichWithAi({
        policy: customPolicy,
        context,
        diff: 'diff',
        settings: {},
        request: async () =>
            response({
                type: 'feat',
                scope: 'web-client',
                subject: 'add web client',
            }),
        env: { CZG_AI_TYPE_PRIORITY: 'ai' },
    })

    assert.deepEqual(
        context.interaction.candidates.scope.map(({ name }) => name),
        ['web-client', 'http-api'],
    )
    assert.equal(enriched.commit.type, 'feat')
    assert.equal(enriched.commit.scope, 'web-client')
})

test('CZG_AI_FAST=0 keeps body and footer questions', async () => {
    const context = prepareContext({
        policy,
        files: ['package.json'],
        env: { CZG_AI_FAST: '0' },
    })
    const enriched = await enrichWithAi({
        policy,
        context,
        diff: 'diff',
        settings: {},
        request: async () =>
            response({
                type: 'chore',
                scope: '📦 deps',
                subject: 'update dependencies',
                body: 'body',
            }),
        env: { CZG_AI_FAST: '0' },
    })

    assert.equal(enriched.commit.body, 'body')
    assert.ok(!enriched.interaction.skip.includes('body'))
    assert.ok(!enriched.interaction.skip.includes('footer'))
})
