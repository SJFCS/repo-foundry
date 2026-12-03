# Lefthook 提交钩子

`prepare-commit-msg` 的 `czg` 命令直接内联在 `lefthook.yml` 中，并通过
`bash -s` 执行，避免默认 `sh` 与 Bash 语法不兼容。

```bash
lefthook sync
LEFTHOOK_EXCLUDE=czg git commit
```
