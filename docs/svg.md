状态判定
仅支持三种状态，逻辑在 .report-foundry/changelog/changelog-stats.mjs:222：

- BREAKING：任意 commit.breaking === true，优先级最高。
- PRE-RELEASE：版本号包含 -，且没有 breaking。
- STABLE：其余情况。

目前 Unreleased 没有独立状态；如果没有 breaking，会落入 STABLE。
