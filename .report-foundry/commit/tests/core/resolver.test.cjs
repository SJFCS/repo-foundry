"use strict";

const assert = require("node:assert/strict");
const test = require("node:test");

const policy = require("../../policy.cjs");
const { resolveCommitContext } = require("../../core/resolver.cjs");
const { prepareContext, serializeContext, parseContext } = require("../../core/workflow.cjs");

test("docs rule fills type and subject and skips scope", () => {
  const context = resolveCommitContext({
    policy,
    files: ["docs/guide.md"],
  });

  assert.equal(context.rule.name, "docs");
  assert.equal(context.commit.type, "docs");
  assert.equal(context.commit.scope, "docs");
  assert.equal(context.commit.subject, "更新文档");
  assert.equal(context.commit.breaking, false);
  assert.deepEqual(context.interaction.skip, ["scope", "breaking", "type", "markBreaking"]);
});

test("partial matches with the same type merge scopes and subjects", () => {
  const context = resolveCommitContext({
    policy,
    files: ["package.json", ".github/workflows/release.yml"],
    overrides: { scopeMode: "join" },
  });

  assert.equal(context.rule.name, "");
  assert.equal(context.commit.type, "chore");
  assert.equal(context.commit.scope, "📦 deps,🤖 ci");
  assert.equal(context.commit.subject, "更新依赖；更新 CI 配置");
  assert.deepEqual(context.interaction.skip, ["type", "scope"]);
});

test("scopeMode first selects one scope and join merges same-type scopes", () => {
  const files = ["package.json", ".github/workflows/release.yml"];
  const first = prepareContext({
    policy,
    files,
    env: { CZG_SCOPE_MODE: "first" },
  });
  const joined = prepareContext({
    policy,
    files,
    env: { CZG_SCOPE_MODE: "join" },
  });

  assert.equal(first.commit.scope, "📦 deps");
  assert.equal(joined.commit.scope, "📦 deps,🤖 ci");
});

test("same-type rules merge scopes even when manual scope input is skipped", () => {
  const context = resolveCommitContext({
    policy,
    files: ["docs/guide.md", "CHANGELOG/CHANGELOG-v1.md", ".github/workflows/ci.yml"],
    overrides: { scopeMode: "join" },
  });

  assert.equal(context.commit.type, "docs");
  assert.equal(context.commit.scope, "docs,changelog");
  assert.ok(context.interaction.skip.includes("scope"));
});

test("candidates keeps same-type scopes for manual selection", () => {
  const context = resolveCommitContext({
    policy,
    files: ["docs/guide.md", "CHANGELOG/CHANGELOG-v1.md"],
    overrides: { scopeMode: "candidates" },
  });

  assert.equal(context.commit.type, "docs");
  assert.equal(context.commit.scope, "");
  assert.ok(!context.interaction.skip.includes("scope"));
  assert.deepEqual(
    context.interaction.candidates.scope.map(({ name }) => name),
    ["docs", "changelog"],
  );
});

test("conflicting partial matches stay interactive", () => {
  const context = resolveCommitContext({
    policy,
    files: ["package.json", ".commitlintrc.cjs"],
  });

  assert.equal(context.commit.type, "");
  assert.equal(context.commit.scope, "");
  assert.equal(context.commit.subject, "");
  assert.deepEqual(context.interaction.skip, []);
  assert.deepEqual(context.interaction.candidates, {});
});

test("explicit overrides and issues are applied once", () => {
  const context = prepareContext({
    policy,
    files: ["docs/guide.md"],
    env: {
      CZG_TYPE: "fix",
      CZG_SCOPE: "api",
      CZG_SUBJECT: "修正说明",
      CZG_MARK_BREAKING: "1",
      CZG_ISSUES: "closes #12, #13",
    },
  });

  assert.equal(context.rule.type, "docs");
  assert.equal(context.commit.type, "fix");
  assert.equal(context.commit.scope, "api");
  assert.equal(context.commit.subject, "修正说明");
  assert.equal(context.commit.breaking, true);
  assert.equal(context.commit.footer, "closes #12, #13");
  assert.ok(context.interaction.skip.includes("footer"));
  assert.ok(context.interaction.skip.includes("footerPrefix"));
});

test("serialized context round-trips without the diff", () => {
  const context = resolveCommitContext({
    policy,
    files: ["docs/guide.md"],
    diff: "large diff",
  });
  const parsed = parseContext(serializeContext(context));

  assert.equal(parsed.staged.diff, "");
  assert.deepEqual(parsed.staged.files, ["docs/guide.md"]);
  assert.deepEqual(parsed.commit, context.commit);
  assert.deepEqual(parsed.interaction.skip, context.interaction.skip);
});
