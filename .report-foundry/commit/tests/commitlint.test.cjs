"use strict";

const assert = require("node:assert/strict");
const { spawnSync } = require("node:child_process");
const path = require("node:path");
const test = require("node:test");

const policy = require("../policy.cjs");
const { createCzgPrompt } = require("../adapters/czg.cjs");
const { prepareContext, serializeContext } = require("../core/workflow.cjs");

test("typeMode controls which types appear in the prompt", () => {
  const files = ["docs/guide.md", "package.json"];
  const matched = createCzgPrompt(
    policy,
    prepareContext({ policy, files, env: { CZG_TYPE_MODE: "matched" } }),
  );
  const all = createCzgPrompt(
    policy,
    prepareContext({ policy, files, env: { CZG_TYPE_MODE: "all" } }),
  );

  assert.deepEqual(
    matched.types.map(({ value }) => value),
    ["docs", "chore"],
  );
  assert.deepEqual(
    all.types.map(({ value }) => value),
    policy.types.map(({ value }) => value),
  );
  assert.deepEqual(
    matched.scopeOverrides.docs.map(({ value }) => value),
    ["docs"],
  );
  assert.deepEqual(
    matched.scopeOverrides.chore.map(({ value }) => value),
    ["📦 deps"],
  );
});

test("typeMode all still skips type when only one type matched", () => {
  const prompt = createCzgPrompt(
    policy,
    prepareContext({
      policy,
      files: ["docs/guide.md"],
      env: { CZG_TYPE_MODE: "all" },
    }),
  );

  assert.ok(prompt.skipQuestions.includes("type"));
  assert.ok(prompt.skipQuestions.includes("scope"));
  assert.equal(prompt.defaultType, "docs");
  assert.equal(prompt.defaultScope, "docs");
  assert.deepEqual(
    prompt.types.map(({ value }) => value),
    policy.types.map(({ value }) => value),
  );
});

test("conflicting types keep their scope candidates isolated", () => {
  const customPolicy = {
    ...policy,
    pathRules: {
      typeMode: "matched",
      scopeMode: "candidates",
      rules: [
        {
          name: "frontend",
          files: ["web/**"],
          type: "feat",
          scope: "web-client",
        },
        {
          name: "backend",
          files: ["api/**"],
          type: "fix",
        },
      ],
    },
  };
  const prompt = createCzgPrompt(
    customPolicy,
    prepareContext({
      policy: customPolicy,
      files: ["web/app.js", "api/server.js"],
    }),
  );

  assert.deepEqual(
    prompt.scopeOverrides.feat.map(({ value }) => value),
    ["web-client"],
  );
  assert.deepEqual(prompt.scopeOverrides.fix, []);
});

test("scope prompt follows the selected type", () => {
  const prompt = createCzgPrompt(
    policy,
    prepareContext({
      policy,
      files: ["docs/guide.md", "package.json"],
      env: {},
    }),
  );

  assert.equal(
    prompt.messages.scope({ type: "chore" }),
    "🔧 chore: 选择本次变更的组件/范围（可选）：",
  );
});

test("commitlint entry consumes the serialized context", () => {
  const context = prepareContext({
    policy,
    files: ["package.json"],
    env: {
      CZG_TYPE: "fix",
      CZG_SCOPE: "📦 deps",
      CZG_SUBJECT: "修复依赖锁定",
    },
  });
  const root = path.resolve(__dirname, "../../..");
  const result = spawnSync(
    process.execPath,
    [
      "-e",
      [
        "const config = require('./.commitlintrc.cjs')",
        "console.log(JSON.stringify({",
        "  type: config.prompt.defaultType,",
        "  scope: config.prompt.defaultScope,",
        "  subject: config.prompt.defaultSubject,",
        "  skip: config.prompt.skipQuestions,",
        '  types: config.rules["type-enum"][2],',
        "}))",
      ].join("\n"),
    ],
    {
      cwd: root,
      encoding: "utf8",
      env: {
        ...process.env,
        CZG_COMMIT_CONTEXT: serializeContext(context),
      },
    },
  );

  assert.equal(result.status, 0, result.stderr);
  const output = JSON.parse(result.stdout);
  assert.equal(output.type, "fix");
  assert.equal(output.scope, "📦 deps");
  assert.equal(output.subject, "修复依赖锁定");
  assert.ok(output.skip.includes("type"));
  assert.ok(output.skip.includes("scope"));
  assert.ok(output.types.includes("refactor"));
});
