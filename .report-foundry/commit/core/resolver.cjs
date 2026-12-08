"use strict";

const path = require("node:path");

/**
 * 纯规则解析层。
 *
 * 输入暂存文件、diff 和显式覆盖项，输出 workflow、czg 与 AI 共用的统一上下文。这里
 * 不读取 process.env、不执行 Git，也不依赖 czg 或 commitlint，因此可以独立测试。
 *
 * 两类规则结果需要区分：
 *   - findRule()：按 policy 顺序找到第一条完整命中的规则，用于自动填充；
 *   - detectRuleMatches()：收集所有任意命中的规则，用于合并 scope 或诊断冲突。
 *
 * 这两类结果分别生成 `rule`（纯规则视图）和 `commit`（应用覆盖后的最终视图）。
 */

const DEFAULT_SCOPE_MODE = "candidates";
const SCOPE_MODES = new Set(["candidates", "first", "join"]);

// CZG_AI_FAST=1 时跳过的交互问题。workflow 和 resolver 共用同一份列表，避免漂移。
const AI_FAST_SKIP_QUESTIONS = Object.freeze([
  "body",
  "markBreaking",
  "breaking",
  "footerPrefix",
  "footer",
]);

/**
 * 把单值或数组统一为过滤后的数组。
 *
 * @param {unknown} value 任意输入
 * @returns {unknown[]} 数组副本或单元素数组
 */
function asArray(value) {
  if (Array.isArray(value)) return value.filter(Boolean);
  return value ? [value] : [];
}

/**
 * 把逗号分隔文本或数组转换为去空白列表。
 *
 * @param {unknown} value 输入值
 * @returns {string[]} 非空文本列表
 */
function toList(value) {
  if (Array.isArray(value)) return value.filter(Boolean);
  return String(value || "")
    .split(",")
    .map((item) => item.trim())
    .filter(Boolean);
}

/**
 * 递归收集 scope 值，支持字符串、数组和 `{name}` / `{value}` 对象。
 *
 * @param {unknown} value scope 输入
 * @param {Set<string>} [values] 累积集合
 * @returns {Set<string>} 去重后的 scope 集合
 */
function collectScopes(value, values = new Set()) {
  if (Array.isArray(value)) {
    value.forEach((item) => {
      collectScopes(item, values);
    });
    return values;
  }
  if (value && typeof value === "object") {
    return collectScopes(value.value || value.name, values);
  }
  const text = String(value || "").trim();
  if (text) values.add(text);
  return values;
}

/**
 * 根据冲突规则候选生成 czg scope 选项。
 *
 * 只有至少两个候选时才使用候选列表；单个候选无法表达用户选择，因此回退到 policy 的
 * 默认 scopes 和 type 专属覆盖。
 *
 * @param {object} policy 提交策略
 * @param {Array<{name: string, description?: string}>} [candidates] 冲突候选
 * @returns {{scopes: unknown[], scopeOverrides: object}} czg scope 配置
 */
function createScopeOptions(policy, candidates = []) {
  const choices = candidates.map(({ name, description }) => ({
    name: description ? `${name} — ${description}` : name,
    value: name,
  }));
  if (choices.length > 1) {
    return { scopes: choices, scopeOverrides: {} };
  }
  return {
    scopes: policy.defaultScopes,
    scopeOverrides: policy.defaultScopeOverrides,
  };
}

/**
 * 汇总默认 scopes 与所有 type 专属 scopes。
 *
 * @param {{scopes: unknown[], scopeOverrides: object}} options scope 配置
 * @returns {string[]} 去重后的全部允许值
 */
function allowedScopeValues(options) {
  const values = collectScopes(options.scopes);
  for (const scopes of Object.values(options.scopeOverrides || {})) {
    collectScopes(scopes, values);
  }
  return [...values];
}

/**
 * 获取指定 type 可使用的 scope。
 *
 * 存在 type 专属配置时严格使用专属列表；否则允许全部默认 scope。调用方可用
 * hasScopeOverrideOptions() 判断“严格列表”还是“宽松回退”。
 *
 * @param {{scopes: unknown[], scopeOverrides: object}} options scope 配置
 * @param {string} type commit type
 * @returns {string[]} 允许的 scope 值
 */
function scopesForTypeOptions(options, type) {
  const overrides = options.scopeOverrides || {};
  if (type && Object.hasOwn(overrides, type)) {
    return [...collectScopes(overrides[type])];
  }
  return allowedScopeValues(options);
}

/**
 * 判断 type 是否在 scopeOverrides 中显式配置。
 *
 * @param {{scopeOverrides?: object}} options scope 配置
 * @param {string} type commit type
 * @returns {boolean} 是否存在专属 scope 配置
 */
function hasScopeOverrideOptions(options, type) {
  return Boolean(type && Object.hasOwn(options.scopeOverrides || {}, type));
}

/**
 * 将受限 glob 语法转换为 RegExp。
 *
 * 支持：
 *   - `*`：单层路径内任意字符；
 *   - `**`：跨目录任意字符；
 *   - `**\/`：零层或多层目录；
 *   - `?`：单个非斜杠字符。
 *
 * 该函数只在当前 Node 不提供 path.matchesGlob() 时作为后备实现。
 *
 * @param {string} pattern glob 模式
 * @returns {RegExp} 锚定到完整路径的正则
 */
function globToRegExp(pattern) {
  let source = "^";
  for (let index = 0; index < pattern.length; index += 1) {
    const char = pattern[index];
    if (char === "*") {
      if (pattern[index + 1] === "*") {
        index += 1;
        if (pattern[index + 1] === "/") {
          index += 1;
          source += "(?:.*/)?";
        } else {
          source += ".*";
        }
      } else {
        source += "[^/]*";
      }
    } else if (char === "?") {
      source += "[^/]";
    } else {
      source += char.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    }
  }
  return new RegExp(`${source}$`);
}

/**
 * 判断文件是否匹配 glob，并优先使用 Node 内置实现。
 *
 * @param {string} file 文件路径
 * @param {string} pattern glob 模式
 * @returns {boolean} 是否匹配；异常输入视为不匹配
 */
function matchesPattern(file, pattern) {
  try {
    if (typeof path.matchesGlob === "function") {
      return path.matchesGlob(file, pattern);
    }
    const normalizedFile = file.replace(/\\/g, "/").replace(/^\.?\//, "");
    const normalizedPattern = pattern.replace(/\\/g, "/").replace(/^\.?\//, "");
    return globToRegExp(normalizedPattern).test(normalizedFile);
  } catch {
    return false;
  }
}

/**
 * 判断文件是否匹配 glob 列表中的任意一项。
 *
 * 同时测试相对路径和带前导斜杠的形式，兼容 Git 输出与 policy 中两种常见写法。
 *
 * @param {string} file 文件路径
 * @param {string[]|string} patterns glob 列表
 * @returns {boolean} 是否命中
 */
function matchesGlobList(file, patterns) {
  const values = [file, `/${file}`];
  return asArray(patterns).some((pattern) =>
    values.some((value) => matchesPattern(value, pattern)),
  );
}

/**
 * 判断一组暂存文件是否命中路径规则。
 *
 * `files` 中的 `!pattern` 表示排除。mode=all 要求所有文件都命中 include 且不命中
 * exclude；mode=any 只要求至少一个文件满足同样条件。
 *
 * @param {object} rule policy 路径规则
 * @param {string[]} files 暂存文件
 * @returns {boolean} 是否命中
 */
function matchesRule(rule, files) {
  const patterns = asArray(rule.files);
  const includes = patterns.filter((pattern) => !pattern.startsWith("!"));
  const excludes = patterns
    .filter((pattern) => pattern.startsWith("!"))
    .map((pattern) => pattern.slice(1));
  if (files.length === 0 || includes.length === 0) return false;

  const mode = String(rule.mode || "all").toLowerCase();
  const matched = (file) => matchesGlobList(file, includes) && !matchesGlobList(file, excludes);
  return mode === "any" ? files.some(matched) : files.every(matched);
}

/**
 * 以 any 模式测试规则，用于收集所有部分命中的规则。
 *
 * @param {object} rule policy 路径规则
 * @param {string[]} files 暂存文件
 * @returns {boolean} 是否至少命中一个文件
 */
function matchesRuleAny(rule, files) {
  return matchesRule({ ...rule, mode: "any" }, files);
}

/**
 * 查找第一条完整命中的自动填充规则。
 *
 * 返回值保留 policy 中的顺序语义，调用方不应重新排序 rules。
 *
 * @param {object[]} rules 路径规则
 * @param {string[]} files 暂存文件
 * @param {boolean} [disabled] 是否禁用规则
 * @returns {object|undefined} 命中的规则
 */
function findRule(rules, files, disabled = false) {
  if (disabled || files.length === 0) return undefined;
  return rules.find((rule) => matchesRule(rule, files));
}

/**
 * 将路径规则转换为可合并的匹配摘要。
 *
 * 只暴露解析所需字段，隔离 policy 中未来可能增加的交互字段。
 *
 * @param {object} rule policy 路径规则
 * @returns {object} 规则匹配摘要
 */
function createRuleMatch(rule) {
  return {
    name: rule.name || "",
    type: String(rule.type || "").trim(),
    description: rule.description || "",
    defaultSubject: String(rule.defaultSubject || "").trim(),
    scopes: asArray(rule.scope)
      .map((value) => String(value || "").trim())
      .filter(Boolean),
  };
}

/**
 * 收集所有至少部分命中的路径规则。
 *
 * @param {object[]} rules 路径规则
 * @param {string[]} files 暂存文件
 * @param {boolean} [disabled] 是否禁用规则
 * @returns {object[]} 规则匹配摘要
 */
function detectRuleMatches(rules, files, disabled = false) {
  if (disabled || files.length === 0) return [];

  return rules.filter((rule) => rule && matchesRuleAny(rule, files)).map(createRuleMatch);
}

/**
 * 返回所有匹配项共同且非空的 type。
 *
 * @param {object[]} matches 规则匹配摘要
 * @returns {string} 唯一 type 或空字符串
 */
function sharedScopeType(matches) {
  const matchedTypes = matches.map(({ type }) => type);
  if (matchedTypes.length === 0 || matchedTypes.some((type) => !type)) {
    return "";
  }
  return new Set(matchedTypes).size === 1 ? matchedTypes[0] : "";
}

/**
 * 根据 scopeMode 决定冲突候选如何处理。
 *
 * @param {object[]} matches 候选列表
 * @param {string} scopeMode candidates / first / join
 * @returns {{scope: string, type: string, scopeCandidates: object[], skipScope: boolean}}
 *   选择结果
 */
function selectScopes(matches, scopeMode) {
  if (!Array.isArray(matches) || matches.length === 0) {
    return {
      scope: "",
      type: "",
      scopeCandidates: [],
      skipScope: false,
    };
  }

  const sharedType = sharedScopeType(matches);
  const names = matches.map(({ name }) => name);

  if (matches.length === 1 || scopeMode === "first") {
    return {
      scope: names[0],
      type: sharedType,
      scopeCandidates: [],
      skipScope: true,
    };
  }

  if (scopeMode === "join") {
    return {
      scope: names.join(","),
      type: sharedType,
      scopeCandidates: [],
      skipScope: true,
    };
  }

  return {
    scope: "",
    type: "",
    scopeCandidates: matches,
    skipScope: false,
  };
}

/**
 * 把 scope 选择结果写回可变状态，并同步 skip 集合。
 *
 * @param {object} state 解析中间状态
 * @param {object} selection selectScopes() 结果
 * @returns {void}
 */
function applyScopeSelection(state, selection) {
  if (!state.type && selection.type) {
    state.type = selection.type;
    state.skip.add("type");
  }

  if (selection.skipScope) {
    state.scope = selection.scope;
    state.skip.add("scope");
  } else {
    state.scope = "";
    state.scopeCandidates = selection.scopeCandidates;
    // candidates 的语义是交给用户选择，因此必须恢复 scope 问题。
    if (state.scopeCandidates.length > 0) state.skip.delete("scope");
  }
}

/**
 * 创建规则解析的初始状态。
 *
 * 优先级：显式 overrides > 命中规则 > policy 默认值。skip 集合同时承载 policy 的
 * 规则性跳过和 CZG_* 环境变量带来的交互覆盖。
 *
 * @param {object} options
 * @param {object} options.policy 提交策略
 * @param {object} [options.rule] 自动填充规则
 * @param {object} [options.overrides] 显式覆盖
 * @returns {object} 可变解析状态
 */
function createInitialState({ policy, rule = {}, overrides = {} }) {
  const separator = policy.scopeEnumSeparator || ",";
  const skip = new Set(toList(rule.skip));
  const type = String(overrides.type || rule.type || "").trim();
  const rawScope = overrides.scope || rule.scope;
  const scope = Array.isArray(rawScope) ? rawScope.join(separator) : String(rawScope || "").trim();
  const body = String(overrides.body || policy.defaultBody || "").trim();
  let markBreaking = rule.markBreaking;

  if (typeof overrides.breaking === "boolean") {
    markBreaking = overrides.breaking;
  }

  if (type) skip.add("type");
  if (scope) skip.add("scope");
  if (typeof markBreaking === "boolean") skip.add("markBreaking");

  if (overrides.aiFast === true) {
    for (const question of AI_FAST_SKIP_QUESTIONS) {
      skip.add(question);
    }
  }

  if (overrides.manualType === true) {
    skip.delete("type");
  }

  return {
    type,
    scope,
    body,
    defaultSubject: "",
    markBreaking,
    skip,
    scopeCandidates: [],
  };
}

/**
 * 从多条规则中解析可自动选择的 scope。
 *
 * 只有在匹配 rules 的 type 一致、每条规则都提供 scope、且当前 state 没有冲突 type 时
 * 才自动处理；否则保留交互，让 czg/AI 继续处理。
 *
 * @param {object} state 解析状态
 * @param {object} options
 * @param {string} options.scopeMode scope 合并模式
 * @param {object[]} options.ruleMatches 规则匹配摘要
 * @param {boolean} [options.explicitScope] 是否由 CZG_SCOPE 等显式覆盖
 * @returns {void}
 */
function resolveScopes(state, { scopeMode, ruleMatches, explicitScope = false }) {
  // skip: ["scope"] 只表示之后不再手动询问 scope，不应阻止多规则自动合并。
  // 只有显式覆盖才拥有更高优先级，避免规则覆盖用户输入。
  if (explicitScope) return;

  // 只聚合当前已确定 type 下的规则。其他 type 的规则可以同时命中，但不应阻止
  // 同 type 规则按 scopeMode 合并；否则“全量匹配 type 必须唯一”会让模式失效。
  const scopeType = state.type || sharedScopeType(ruleMatches);
  if (!scopeType) return;

  const ruleScopeMatches = ruleMatches
    .filter(({ type }) => type === scopeType)
    .flatMap(({ scopes, description, type, name }) =>
      scopes.map((scopeName) => ({
        name: scopeName,
        rule: name,
        description,
        type,
      })),
    );
  const useRuleScopes = ruleScopeMatches.length > 1;

  if (useRuleScopes) {
    applyScopeSelection(state, selectScopes(ruleScopeMatches, scopeMode));
  }
}

/**
 * 计算 subject 输入框的默认值。
 *
 * 多个同 type 规则都有默认 subject 时用中文分号连接；否则依次回退到命中规则、policy
 * 默认值，最后才使用单条候选。
 *
 * @param {object} options
 * @param {object} options.policy 提交策略
 * @param {object} options.rule 自动填充规则
 * @param {string} options.type 最终 type
 * @param {object[]} options.ruleMatches 规则匹配摘要
 * @returns {string} 默认 subject
 */
function resolveDefaultSubject({ policy, rule, type, ruleMatches }) {
  const candidates = ruleMatches
    .filter(({ scopes }) => scopes.length > 0)
    .map(({ type: scopeType, defaultSubject }) => ({
      type: scopeType,
      defaultSubject,
    }))
    .filter(({ type: scopeType }) => type && scopeType === type);

  const subjects = [
    ...new Set(candidates.map(({ defaultSubject }) => defaultSubject).filter(Boolean)),
  ];
  if (
    candidates.length > 1 &&
    candidates.every(({ defaultSubject }) => defaultSubject) &&
    subjects.length > 0
  ) {
    return subjects.join("；");
  }

  return (rule.defaultSubject || policy.defaultSubject || subjects[0] || "").trim();
}

/**
 * 防止出现“跳过 type 提问但没有 type”的死状态。
 *
 * @param {object} state 解析状态
 * @returns {string} 恢复提问时的 warning，无需恢复则为空字符串
 */
function ensureTypeSelectionAvailable(state) {
  if (!state.skip.has("type") || state.type) return "";
  state.skip.delete("type");
  return "[commit-prompt] 跳过 type 但未提供 type，已恢复 type 提问。";
}

/**
 * 应用一轮路径规则与显式覆盖，生成内部解析状态。
 *
 * @param {object} options
 * @param {object} options.policy 提交策略
 * @param {string[]} options.files 暂存文件
 * @param {object} [options.overrides] 显式覆盖
 * @param {string} [options.scopeMode] scope 合并模式
 * @returns {{rule: object, ruleMatches: object[], state: object, warnings: string[]}}
 *   中间解析结果
 */
function resolveState({ policy, files, overrides = {}, scopeMode = policy.pathRules.scopeMode }) {
  const rules = policy.pathRules.rules || [];
  const disabled = overrides.noRules === true;
  const rule = findRule(rules, files, disabled) || {};
  const ruleMatches = detectRuleMatches(rules, files, disabled);
  const state = createInitialState({ policy, rule, overrides });

  resolveScopes(state, {
    scopeMode,
    ruleMatches,
    explicitScope: Boolean(overrides.scope),
  });
  const warnings = [];
  const warning = ensureTypeSelectionAvailable(state);
  if (warning) warnings.push(warning);

  state.defaultSubject =
    overrides.subject ||
    resolveDefaultSubject({
      policy,
      rule,
      type: state.type,
      ruleMatches,
    });

  if (overrides.aiFast === true && state.defaultSubject) {
    state.skip.add("subject");
  }

  return {
    rule,
    ruleMatches,
    state,
    warnings,
  };
}

/**
 * 规范化 scopeMode；未知值统一回退到 candidates。
 *
 * @param {unknown} value 用户配置
 * @param {unknown} fallback policy 默认值
 * @returns {string} candidates / first / join
 */
function normalizeScopeMode(value, fallback) {
  const mode = String(value || fallback || DEFAULT_SCOPE_MODE).toLowerCase();
  return SCOPE_MODES.has(mode) ? mode : DEFAULT_SCOPE_MODE;
}

/**
 * 把单体或混合分隔的 scope 字符串转换为数组。
 *
 * @param {unknown} value scope 输入
 * @param {string} separator policy 使用的分隔符
 * @returns {string[]} scope 列表
 */
function scopeList(value, separator) {
  if (Array.isArray(value)) return value.filter(Boolean);
  return toList(
    String(value || "")
      .split(separator)
      .join(","),
  );
}

/**
 * 生成纯规则视图。
 *
 * @param {object} automatic 未应用显式覆盖的解析结果
 * @param {string} separator scope 分隔符
 * @returns {object} context.rule
 */
function createRuleContext(automatic, separator) {
  return {
    matched: automatic.ruleMatches,
    name: automatic.rule.name || "",
    type: automatic.state.type,
    scope: scopeList(automatic.state.scope, separator),
    subject: automatic.state.defaultSubject,
    breaking: automatic.state.markBreaking,
  };
}

/**
 * 生成应用显式覆盖后的 commit 视图。
 *
 * @param {object} state 最终解析状态
 * @returns {object} context.commit
 */
function createCommitContext(state) {
  return {
    type: state.type,
    scope: state.scope,
    subject: state.defaultSubject,
    body: state.body,
    breaking: state.markBreaking,
    footer: "",
  };
}

/**
 * 生成 czg/AI 需要的交互元数据。
 *
 * @param {object} state 最终解析状态
 * @returns {object} context.interaction
 */
function createInteractionContext(state) {
  const scopeCandidates = state.scopeCandidates.map(({ name, rule, description, type }) => ({
    name,
    rule,
    description,
    type,
  }));

  return {
    skip: [...state.skip],
    candidates: scopeCandidates.length ? { scope: scopeCandidates } : {},
    warnings: [],
  };
}

/**
 * 解析提交上下文。
 *
 * 需要执行两次规则解析：
 *   1. automatic 不应用 CZG_* 覆盖，用于记录“纯路径规则会选什么”；
 *   2. resolved 应用显式覆盖，用于最终 commit 和交互状态。
 *
 * 这种拆分让 AI/人工覆盖不会污染 `rule` 视图，同时保持 `commit` 是唯一最终答案。
 *
 * @param {object} options
 * @param {object} options.policy 提交策略
 * @param {string[]} [options.files] 暂存文件
 * @param {string} [options.diff] diff 文本
 * @param {object} [options.overrides] 显式覆盖
 * @returns {object} 统一提交上下文
 */
function resolveCommitContext({ policy, files = [], diff = "", overrides = {} }) {
  const scopeMode = normalizeScopeMode(overrides.scopeMode, policy.pathRules.scopeMode);
  const baseOverrides = {
    noRules: overrides.noRules === true,
  };
  const automatic = resolveState({
    policy,
    files,
    overrides: baseOverrides,
    scopeMode,
  });
  const resolved = resolveState({
    policy,
    files,
    overrides,
    scopeMode,
  });
  const { state } = resolved;
  const separator = policy.scopeEnumSeparator || ",";
  const interaction = createInteractionContext(state);

  return {
    staged: {
      files: [...files],
      diff,
    },
    rule: createRuleContext(automatic, separator),
    commit: createCommitContext(state),
    interaction: {
      ...interaction,
      warnings: resolved.warnings,
    },
  };
}

module.exports = {
  AI_FAST_SKIP_QUESTIONS,
  resolveCommitContext,
  findRule,
  detectRuleMatches,
  matchesRule,
  createScopeOptions,
  allowedScopeValues,
  scopesForTypeOptions,
  hasScopeOverrideOptions,
  collectScopes,
  normalizeScopeMode,
};
