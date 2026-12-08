#!/usr/bin/env node
"use strict";

/**
 * 交互式提交入口。
 *
 * 职责：
 *   1. 切换到仓库根目录并清理旧的序列化上下文；
 *   2. 在显式禁用、已有 subject 或缺少 AI 凭据/ diff 时直接启动 czg；
 *   3. 其他情况下生成一次 AI 摘要，把结果写入 CZG_COMMIT_CONTEXT 后启动 czg。
 *
 * 无论 AI 是否可用，最终都由 czg 收集交互答案、由 commitlint 校验最终消息。
 */

const { spawnSync } = require("node:child_process");

const policy = require("../policy.cjs");
const { readRepositoryRoot, readStagedDiff, readStagedFiles } = require("../core/context.cjs");
const { loadAiSettings, requestCompletion } = require("../ai/client.cjs");
const {
  CONTEXT_ENV,
  prepareContext,
  serializeContext,
  enrichWithAi,
} = require("../core/workflow.cjs");
const {
  createCzgDebugSnapshot,
  isDebugEnabled,
  printCzgDebugSnapshot,
} = require("../core/debug.cjs");
const { createSpinner } = require("../core/spinner.cjs");

const NO_AI_FLAG = "--no-ai";

/**
 * 启动 czg，并把控制权和退出码交给它。
 *
 * 末尾统一追加 --no-ai，防止 czg 自己再次触发 AI，形成双请求或覆盖本仓库已生成的
 * 上下文。spawnSync 的 signal 终止没有数字状态码，这里按失败（1）处理。
 *
 * @param {string} repoRoot 仓库根目录
 * @param {string[]} args czg 参数
 * @param {NodeJS.ProcessEnv} env 子进程环境
 * @param {object} options
 * @param {object} options.context 启动 czg 使用的统一上下文
 * @param {string} options.phase 当前规则/AI 阶段
 * @returns {never} 函数通过 process.exit() 结束进程
 */
function runCzg(repoRoot, args, env, { context, phase }) {
  if (isDebugEnabled(env)) {
    printCzgDebugSnapshot(
      createCzgDebugSnapshot({
        policy,
        context,
        env,
        phase,
      }),
    );
  }

  const result = spawnSync("czg", args, {
    cwd: repoRoot,
    env,
    stdio: "inherit",
  });
  if (result.error) {
    console.error(`[czg-ai] 无法启动 czg：${result.error.message}`);
    process.exit(1);
  }
  process.exit(result.status === null ? 1 : result.status);
}

/**
 * 执行主流程。
 *
 * @returns {Promise<void>}
 */
async function main() {
  const args = process.argv.slice(2);
  const czgArgs = args.includes(NO_AI_FLAG) ? args : [...args, NO_AI_FLAG];
  const repoRoot = readRepositoryRoot() || process.cwd();
  process.chdir(repoRoot);

  // 旧上下文可能来自外层调用；必须在生成新上下文前移除，避免 czg 误读 stale 数据。
  const baseEnv = { ...process.env };
  delete baseEnv[CONTEXT_ENV];

  // 提前解析统一上下文，确保所有启动 czg 的分支都能输出同一份诊断快照。
  const files = readStagedFiles(repoRoot);
  const context = prepareContext({
    policy,
    files,
    env: baseEnv,
  });

  // 显式 --no-ai、环境禁用或已提供完整 subject 时，无需请求 AI。
  if (args.includes(NO_AI_FLAG) || baseEnv.CZG_NO_AI === "1" || baseEnv.CZG_SUBJECT) {
    const phase = args.includes(NO_AI_FLAG)
      ? "no-ai-flag"
      : baseEnv.CZG_NO_AI === "1"
        ? "no-ai-env"
        : "explicit-subject";
    runCzg(repoRoot, czgArgs, baseEnv, { context, phase });
    return;
  }

  // 先解析规则上下文，再读取 AI 设置；缺少凭据时仍可把规则上下文交给普通 czg。
  const settings = loadAiSettings({
    repoRoot,
    env: baseEnv,
    defaultEndpoint: policy.ai.defaultEndpoint,
    defaultModel: policy.ai.defaultModel,
  });
  if (!settings.token) {
    console.error("[czg-ai] 未配置 AI Key，使用普通提交模式。");
    runCzg(repoRoot, czgArgs, baseEnv, { context, phase: "rules-no-key" });
    return;
  }

  // 空 diff 没有可供模型分析的内容，直接保留纯规则流程。
  const diff = readStagedDiff({
    cwd: repoRoot,
    ignore: policy.ai.ignore,
    allChanges: baseEnv.CZ_ALL_CHANGE_MODE === "1",
    limit: policy.ai.diffLimit,
  });
  if (!diff.trim()) {
    runCzg(repoRoot, czgArgs, baseEnv, { context, phase: "rules-empty-diff" });
    return;
  }

  let enriched;
  const spinner = createSpinner("[czg-ai] 正在生成 AI 摘要...");
  try {
    enriched = await enrichWithAi({
      policy,
      context,
      diff,
      settings,
      env: baseEnv,
      request: requestCompletion,
    });
    spinner.stop("[czg-ai] AI 摘要已生成");
  } catch (error) {
    spinner.fail("[czg-ai] AI 生成失败");
    console.error(`[czg-ai] AI 生成失败，使用普通提交模式：${error.message}`);
    runCzg(repoRoot, czgArgs, baseEnv, { context, phase: "rules-ai-error" });
    return;
  }

  for (const warning of enriched.interaction.warnings) {
    console.error(warning);
  }
  runCzg(
    repoRoot,
    czgArgs,
    {
      ...baseEnv,
      [CONTEXT_ENV]: serializeContext(enriched),
    },
    { context: enriched, phase: "ai-enriched" },
  );
}

main().catch((error) => {
  // main 内部对可预期失败均已回退；这里只处理初始化或未捕获异常。
  console.error(`[czg-ai] ${error.message}`);
  process.exit(1);
});
