'use strict'

const { definePrompt } = require('cz-git')

const { buildAiPrompt } = require('./ai/prompt.cjs')
const { createScopeOptions } = require('./resolver.cjs')
const {
    formatMessage,
    subjectMessage,
} = require('./message.cjs')

function buildAiQuestion(policy, context, question = {}) {
    const proposedLimit = Number(question.maxSubjectLength)
    const maxSubjectLength =
        !proposedLimit ||
        proposedLimit > policy.ai.subjectLimitThreshold
            ? policy.ai.subjectLimit
            : proposedLimit

    return buildAiPrompt({
        policy,
        context,
        diff: question.diff || '',
        types: question.types || policy.types.map(({ value }) => value),
        scopes: question.scopes || [],
        scopeOverrides:
            question.scopeOverrides || policy.defaultScopeOverrides,
        defaultType:
            question.defaultType ||
            question.type ||
            context.commit.type ||
            context.rule.type,
        defaultScope: question.defaultScope || context.commit.scope,
        maxSubjectLength,
        bilingual: question.bilingual !== false,
        typePriority: question.typePriority,
        scopePriority: question.scopePriority,
    })
}

/**
 * czg 适配器：统一上下文 -> cz-git 的 prompt 配置。
 */
function createCzgPrompt(policy, context) {
    const scopeCandidates =
        (context.interaction.candidates &&
            context.interaction.candidates.scope) ||
        []
    const scopePromptOptions = createScopeOptions(policy, scopeCandidates)
    const skip = new Set(context.interaction.skip)
    if (context.commit.footer) {
        skip.add('footerPrefix')
        skip.add('footer')
    }

    return definePrompt({
        alias: { fd: 'docs: fix typos' },
        messages: {
            type: '选择本次提交的变更类型：',
            scope: '选择本次变更的组件/范围（可选）：',
            customScope: '输入本次变更的组件/范围：',
            subject: (answers) =>
                subjectMessage(policy, context, answers),
            body: '补充详细的变更说明（可选），使用 "|" 换行：\n',
            markBreaking:
                '是否包含破坏性变更？（在 Commit Header 中添加 !，默认 N）',
            breaking:
                '请列出破坏性变更（可选），使用 "|" 换行：\n',
            footerPrefixesSelect: `选择关联的 ISSUE 前缀（可选，比如：${policy.issuePrefixHint}）：`,
            customFooterPrefix:
                '输入 ISSUE 前缀（如 closes 、 refs ）：',
            footer: '关联的 ISSUE（可选，格式如 closes #31支持多个, refs #34；留空跳过）：\n',
            generatingByAI: '正在通过 AI 生成提交描述...',
            generatedSelectByAI: '选择 AI 生成的提交描述：',
            confirmCommit: '确认使用以上提交信息吗？',
        },
        types: policy.types,
        useEmoji: policy.useEmoji,
        emojiAlign: 'center',
        useAI: false,
        aiNumber: 1,
        aiQuestionCB: (question) =>
            buildAiQuestion(policy, context, question),
        themeColorCode: '',
        scopes: scopePromptOptions.scopes,
        scopeOverrides: scopePromptOptions.scopeOverrides,
        enableMultipleScopes: true,
        scopeEnumSeparator: policy.scopeEnumSeparator,
        allowCustomScopes: true,
        allowEmptyScopes: true,
        customScopesAlign: 'top',
        customScopesAlias: '自定义',
        emptyScopesAlias: '跳过',
        upperCaseSubject: null,
        markBreakingChangeMode: true,
        allowBreakingChanges: [],
        breaklineNumber: 100,
        breaklineChar: '|',
        skipQuestions: [...skip],
        issuePrefixes: policy.issuePrefixes,
        customIssuePrefixAlign: 'top',
        emptyIssuePrefixAlias: '跳过',
        customIssuePrefixAlias: '自定义',
        allowCustomIssuePrefix: true,
        allowEmptyIssuePrefix: true,
        confirmColorize: true,
        maxHeaderLength: Infinity,
        maxSubjectLength: Infinity,
        minSubjectLength: 0,
        defaultBody: context.commit.body,
        defaultIssues: context.commit.footer,
        defaultType: context.commit.type,
        defaultScope: context.commit.scope,
        defaultSubject: context.commit.subject,
        formatMessageCB: (answers) =>
            formatMessage(answers, { policy, context }),
    })
}

function toPromptState(context) {
    return {
        rule: context.rule.name || '',
        type: context.commit.type,
        scope: context.commit.scope,
        body: context.commit.body,
        issues: context.commit.footer,
        defaultSubject: context.commit.subject,
        scopeCandidates:
            (context.interaction.candidates &&
                context.interaction.candidates.scope) ||
            [],
        markBreaking: context.commit.breaking,
        skip: context.interaction.skip,
    }
}

module.exports = {
    createCzgPrompt,
    buildAiQuestion,
    toPromptState,
}
