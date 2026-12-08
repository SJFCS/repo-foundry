"use strict";

/**
 * AI Prompt 构造器。
 *
 * Prompt 只由 policy、统一上下文和本次 diff 组成，不读取环境变量。这样规则优先级、scope
 * 限制和双语要求都能在 workflow 层决定，Prompt 本身保持可复现。
 */

/**
 * 提取去重后的 type 值。
 *
 * @param {Array<string|{value?: string}>} types type 配置
 * @returns {string[]} 非空 type 列表
 */
function typeValues(types) {
  return [
    ...new Set(
      types
        .map((item) => (typeof item === "string" ? item : item?.value))
        .map((value) => String(value || "").trim())
        .filter(Boolean),
    ),
  ];
}

/**
 * 递归展开 scope 配置。
 *
 * @param {unknown} value 字符串、数组或 `{name}` / `{value}` 对象
 * @returns {string[]} 非空 scope 列表
 */
function scopeValues(value) {
  if (Array.isArray(value)) {
    return value.flatMap(scopeValues);
  }
  if (value && typeof value === "object") {
    return scopeValues(value.value || value.name);
  }
  const text = String(value || "").trim();
  return text ? [text] : [];
}

/**
 * 把列表格式化为 Prompt 中的可读文本。
 *
 * @param {string[]} values 列表
 * @returns {string} 逗号分隔文本或 `(none)`
 */
function formatList(values) {
  return values.length ? values.join(", ") : "(none)";
}

/**
 * 构造 type 专属 scope 说明。
 *
 * @param {object} scopeOverrides type -> scope 配置
 * @returns {string} 多行说明；没有覆盖时为空字符串
 */
function buildScopeOverrideLines(scopeOverrides) {
  return Object.entries(scopeOverrides || {})
    .map(([type, values]) => `  - ${type}: ${formatList(scopeValues(values))}`)
    .join("\n");
}

/**
 * 规范化语言模式。
 *
 * 0/en：英文；1/zh：中文；2/bilingual：中英双语。空值默认双语。
 *
 * @param {unknown} value 语言模式
 * @returns {"en"|"zh"|"bilingual"} 规范化后的语言模式
 */
function normalizeLanguageMode(value) {
  const mode = String(value ?? "")
    .trim()
    .toLowerCase();
  if (["0", "en", "english"].includes(mode)) return "en";
  if (["1", "zh", "cn", "chinese"].includes(mode)) return "zh";
  if (["false", "no"].includes(mode)) return "zh";
  return "bilingual";
}

/**
 * 构造语言要求。
 *
 * @param {"en"|"zh"|"bilingual"} language 语言模式
 * @returns {string} Prompt 指令
 */
function buildLanguageInstruction(language) {
  if (language === "en") {
    return [
      "Use English only for subject and body.",
      "Subject must be a concise imperative title in English.",
    ].join("\n");
  }
  if (language === "zh") {
    return [
      "Use Chinese only for subject and body.",
      "Subject must be a concise imperative title in Chinese.",
    ].join("\n");
  }
  return [
    "Use Chinese + English for both subject and body; never omit either language.",
    'Subject format: "English title (中文标题)".',
    'Body format: English explanation first, followed by "\\n\\n中文：<中文说明>".',
  ].join("\n");
}

/**
 * 构造 subject 长度约束。
 *
 * @param {number} maxSubjectLength subject 字符上限
 * @param {"en"|"zh"|"bilingual"} language 语言模式
 * @returns {string} Prompt 指令
 */
function buildSubjectLengthInstruction(maxSubjectLength, language) {
  const countedFields =
    language === "bilingual"
      ? "including both the English and Chinese titles, spaces, and punctuation"
      : "including spaces and punctuation";
  return `The subject field must not exceed ${maxSubjectLength} characters, ${countedFields}.`;
}

/**
 * 构造 type 约束。
 *
 * @param {string} defaultType 规则选出的 type
 * @param {"rule"|"ai"} typePriority type 优先级
 * @returns {string} Prompt 指令
 */
function buildTypeInstruction(defaultType, typePriority) {
  return defaultType && typePriority !== "ai"
    ? `The type is fixed to "${defaultType}"; return it unchanged.`
    : "Choose the most suitable type from the available types.";
}

/**
 * 构造 scope 约束。
 *
 * @param {string} defaultScope 规则选出的 scope
 * @param {"rule"|"ai"} scopePriority scope 优先级
 * @param {string[]} availableScopes 可用 scope
 * @returns {string} Prompt 指令
 */
function buildScopeInstruction(defaultScope, scopePriority, availableScopes) {
  if (defaultScope && scopePriority !== "ai") {
    return `The scope is fixed to "${defaultScope}"; return it unchanged, or return an empty scope if it is invalid for the chosen type.`;
  }
  if (availableScopes.length) {
    return "Choose exactly one available scope that best matches the diff; do not return an empty scope or invent a scope.";
  }
  return "Return an empty scope because no scopes are available.";
}

/**
 * 根据统一上下文生成 AI 请求。
 *
 * Prompt 只消费 policy、context 和调用方显式传入的 type/scope/diff，不读取 commitlint
 * 的 prompt 生命周期字段，也不直接访问环境变量。
 *
 * @param {object} options
 * @param {object} options.policy 提交策略
 * @param {object} options.context 统一上下文
 * @param {string} [options.diff] Git diff
 * @param {Array<string|{value: string}>} [options.types] 可用 type
 * @param {unknown} [options.scopes] 可用 scope
 * @param {object} [options.scopeOverrides] type 专属 scope
 * @param {string} [options.defaultType] 当前规则 type
 * @param {string} [options.defaultScope] 当前规则 scope
 * @param {number} [options.maxSubjectLength] subject 上限
 * @param {"en"|"zh"|"bilingual"|"0"|"1"|"2"} [options.language] 语言模式
 * @param {"rule"|"ai"} [options.typePriority] type 优先级
 * @param {"rule"|"ai"} [options.scopePriority] scope 优先级
 * @returns {string} 完整 Prompt
 */
function buildAiPrompt({
  policy,
  context,
  diff = "",
  types = policy.types.map(({ value }) => value),
  scopes = [],
  scopeOverrides = policy.defaultScopeOverrides,
  defaultType = context.rule.type,
  defaultScope = context.rule.scope.join(policy.scopeEnumSeparator || ","),
  maxSubjectLength = policy.ai.subjectLimit,
  language = "bilingual",
  typePriority = "rule",
  scopePriority = "rule",
} = {}) {
  const availableTypes = typeValues(types);
  const availableScopes = scopeValues(scopes);
  const typeList = formatList(availableTypes);
  const scopeList = formatList(availableScopes);
  const overrideLines = buildScopeOverrideLines(scopeOverrides);
  const normalizedLanguage = normalizeLanguageMode(language);
  const languageInstruction = buildLanguageInstruction(normalizedLanguage);
  const subjectLengthInstruction = buildSubjectLengthInstruction(
    maxSubjectLength,
    normalizedLanguage,
  );
  const typeInstruction = buildTypeInstruction(defaultType, typePriority);
  const scopeInstruction = buildScopeInstruction(defaultScope, scopePriority, availableScopes);
  const scopeExample = availableScopes.length ? "<one available scope>" : "<empty string>";

  return `Analyze the following Git diff and produce one commit message.
Available types: ${typeList}
Available scopes: ${scopeList}
Current rule-selected type: ${defaultType || "(none)"}
Current rule-selected scope: ${defaultScope || "(none)"}
${overrideLines ? `Type-specific scopes:\n${overrideLines}\n` : ""}
Return only one JSON object, without Markdown fences:
{"type":"<one available type>","scope":"${scopeExample}","subject":"<concise imperative subject, no type/scope prefix, at most ${maxSubjectLength} characters>","body":"<detailed explanation; do not repeat the subject>"}

${subjectLengthInstruction}
${typeInstruction}
${scopeInstruction}
${languageInstruction}

Git diff:
\`\`\`diff
${diff}
\`\`\``;
}

module.exports = {
  buildAiPrompt,
  normalizeLanguageMode,
};
