"use strict";

const assert = require("node:assert/strict");
const test = require("node:test");

const policy = require("../../policy.cjs");
const { buildAiPrompt, normalizeLanguageMode } = require("../../ai/prompt.cjs");

const context = {
  rule: {
    type: "",
    scope: [],
  },
};

function prompt(language, maxSubjectLength = 42) {
  return buildAiPrompt({
    policy,
    context,
    diff: "diff --git a/a b/a",
    types: ["feat"],
    scopes: ["api"],
    scopeOverrides: {},
    defaultType: "",
    defaultScope: "",
    maxSubjectLength,
    language,
  });
}

test("normalizes numeric and named language modes", () => {
  assert.equal(normalizeLanguageMode("0"), "en");
  assert.equal(normalizeLanguageMode("1"), "zh");
  assert.equal(normalizeLanguageMode("2"), "bilingual");
  assert.equal(normalizeLanguageMode("en"), "en");
  assert.equal(normalizeLanguageMode("zh"), "zh");
  assert.equal(normalizeLanguageMode(undefined), "bilingual");
});

test("prompt tells the model the subject limit in every language mode", () => {
  const english = prompt("0");
  assert.match(english, /Use English only for subject and body\./);
  assert.match(
    english,
    /The subject field must not exceed 42 characters, including spaces and punctuation\./,
  );

  const chinese = prompt("1");
  assert.match(chinese, /Use Chinese only for subject and body\./);
  assert.match(
    chinese,
    /The subject field must not exceed 42 characters, including spaces and punctuation\./,
  );

  const bilingual = prompt("2");
  assert.match(bilingual, /Use Chinese \+ English for both subject and body/);
  assert.match(bilingual, /English title \(中文标题\)/);
  assert.match(
    bilingual,
    /The subject field must not exceed 42 characters, including both the English and Chinese titles, spaces, and punctuation\./,
  );
});
