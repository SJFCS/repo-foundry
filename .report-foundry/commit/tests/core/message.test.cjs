"use strict";

const assert = require("node:assert/strict");
const test = require("node:test");

const policy = require("../../policy.cjs");
const { formatMessage, subjectMessage } = require("../../core/message.cjs");

function context(overrides = {}) {
  return {
    commit: {
      type: "feat",
      scope: "api",
      subject: "add feature",
      body: "",
      breaking: undefined,
      footer: "",
      ...(overrides.commit || {}),
    },
    interaction: {
      skip: overrides.skip || [],
      typeInteractive: overrides.typeInteractive === true,
      candidates: {},
      warnings: [],
    },
  };
}

test("formats type, scope, emoji, body and breaking change", () => {
  const message = formatMessage(
    {
      defaultMessage: "placeholder",
      type: "feat",
      scope: "api",
      markBreaking: "y",
      subject: "add feature",
      body: "a detailed body",
      breaking: "drop old API",
      footer: "",
    },
    { policy, context: context() },
  );

  assert.equal(
    message,
    "feat(api)!: ✨ add feature\n\na detailed body\n\nBREAKING CHANGE: drop old API",
  );
});

test("explicit rule breaking=false overrides the interactive answer", () => {
  const message = formatMessage(
    {
      defaultMessage: "placeholder",
      type: "docs",
      markBreaking: "y",
      subject: "update docs",
    },
    {
      policy,
      context: context({
        commit: { type: "docs", breaking: false, scope: "" },
      }),
    },
  );

  assert.equal(message, "docs: 📝 update docs");
});

test("interactive type selection wins in the subject prompt", () => {
  const prompt = subjectMessage(
    policy,
    context({
      commit: { type: "docs", scope: "" },
      typeInteractive: true,
    }),
    { type: "chore", scope: ["📦 deps"] },
  );

  assert.equal(prompt, "🔧 chore(📦 deps): 简要描述本次变更（使用祈使句）：\n");
});

test("normalizes issue prefixes and uses the context footer as fallback", () => {
  const message = formatMessage(
    {
      defaultMessage: "placeholder",
      type: "feat",
      scope: "api",
      subject: "add feature",
      body: "body",
      footer: "",
    },
    {
      policy,
      context: context({
        commit: { footer: "closes #1, #2" },
      }),
    },
  );

  assert.equal(message, "feat(api): ✨ add feature\n\nbody\n\ncloses #1, closes #2");
});
