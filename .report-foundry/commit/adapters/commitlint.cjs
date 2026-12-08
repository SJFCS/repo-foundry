"use strict";

const { defineConfig } = require("cz-git");

/**
 * 把 policy 和 czg prompt 转成 commitlint 配置。
 *
 * commitlint 只负责最终的机器校验；交互默认值和 AI 优先级的决策已在统一上下文中完成。
 * 保留 prompt 引用，使 `.commitlintrc.cjs` 同时可作为 cz-git 配置入口。
 *
 * @param {object} policy 提交策略
 * @param {object} prompt cz-git prompt 配置
 * @returns {object} commitlint 配置
 */
function createCommitlintConfig(policy, prompt) {
  return defineConfig({
    // conventional-commits-parser 的默认 headerPattern 不识别破坏性标记，
    // 需要显式支持 "feat!:" 和 "feat(scope)!:" 这类提交头。
    parserPreset: {
      name: "conventional-changelog-conventionalcommits",
      parserOpts: {
        headerPattern: /^(\w*)(?:\((.*)\))?!?: (.*)$/,
        headerCorrespondence: ["type", "scope", "subject"],
      },
    },
    rules: {
      "type-enum": [2, "always", policy.types.map(({ value }) => value)],
      "type-empty": [2, "never"],
      "subject-empty": [2, "never"],
    },
    prompt,
  });
}

module.exports = {
  createCommitlintConfig,
};
