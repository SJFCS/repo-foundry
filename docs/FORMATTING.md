# 代码与文档格式化

格式化配置使用各工具的标准文件名并放在仓库根目录，由 `.lefthook.yaml` 的
`pre-commit` 钩子调用。编辑器插件、CI 和开发者直接运行工具时会读取同一份配置。
钩子只处理本次暂存的文件，并在工具改写文件后自动重新加入暂存区。

## 文件类型与工具

| 文件类型            | 工具                         | 根目录配置                                                        | 说明                             |
| ------------------- | ---------------------------- | ----------------------------------------------------------------- | -------------------------------- |
| JS / JSX / TS / TSX | Biome                        | `biome.jsonc`                                                     | 格式化                           |
| CSS / SCSS          | Biome                        | `biome.jsonc`                                                     | 格式化                           |
| JSON / JSONC / YAML | Biome                        | `biome.jsonc`                                                     | 格式化                           |
| Markdown / MDX      | Prettier + markdownlint-cli2 | `.prettierrc.json`、`.prettierignore`、`.markdownlint-cli2.jsonc` | MDX 只排版，Markdown 再执行 lint |
| Go                  | gofmt + goimports            | 无，使用语言标准格式                                              | 格式化并整理 imports             |
| Shell               | shfmt + shellcheck           | `.shellcheckrc`                                                   | shfmt 格式化，shellcheck 检查    |
| TOML                | Taplo                        | `taplo.toml`                                                      | 格式化                           |
| Terraform / HCL     | terraform fmt                | 无，使用 Terraform 标准格式                                       | 格式化                           |
| Rust                | rustfmt                      | `rustfmt.toml`                                                    | 格式化                           |
| Python              | Ruff                         | `ruff.toml`                                                       | 格式化并自动修复低风险规则       |

Markdown 的 Prettier 与 markdownlint-cli2 必须按顺序执行；Ruff 的 format 与 check
也必须按顺序执行。`.lefthook.yaml` 已通过 `parallel: false` 保证同一批命令串行运行，
避免两个工具同时改写同一个文件。MDX 包含 JSX 语法，markdownlint 无法可靠解析，
因此只由 Prettier 处理。

## 配置说明

### Biome

`biome.jsonc` 只处理 JS、TS、CSS、JSON 和 YAML，Markdown 交给 Prettier 与
markdownlint-cli2，避免同一文件被三套规则反复改写。

- 使用 4 空格缩进、100 字符行宽和 LF 换行，贴近仓库现有代码。
- JavaScript 使用单引号、按需分号和尾随逗号。
- 提交钩子只执行 `biome format`，不会用 lint 结果阻塞历史代码；如需严格 lint，
  可另加 `biome check` 命令。
- Biome 的 YAML 支持取决于安装版本。如果当前版本不支持 YAML，请把
  `*.yaml`、`*.yml` 从 Biome 的 `glob` 中移除，改用 Prettier。

### Prettier

`.prettierrc.json` 只负责 Markdown/MDX：

- `printWidth: 100` 控制排版宽度。
- `proseWrap: preserve` 保留作者的段落换行，避免中文文档被强行重排。
- `tabWidth: 2` 用于列表和嵌套结构。
- `endOfLine: lf` 与仓库的 `.gitattributes` 保持一致。

`.prettierignore` 排除依赖、构建产物和第三方代码。Prettier 从仓库根目录执行时会
自动加载这两个文件，Lefthook 无需重复传入 `--config` 或 `--ignore-path`。

### markdownlint-cli2

`.markdownlint-cli2.jsonc` 启用全部规则，再关闭与 Prettier 或现有文档冲突的规则：

- `MD013`：长行由 Prettier 控制。
- `MD024`：允许不同版本下出现同名小节，例如 CHANGELOG 的 Features。
- `MD033`：README 使用内联 HTML 实现横幅和居中布局。
- `MD041`：README 以锚点开头，不要求首行必须是标题。
- `MD046`：兼容历史文档中的代码块写法。
- `MD060`：表格列样式交给 Prettier，避免两个工具来回修改。

配置中没有设置 `globs`。Lefthook 会传入暂存文件；手动执行时需要显式传入
`"**/*.md"`。

### Taplo、Ruff、rustfmt、ShellCheck

- `taplo.toml`：2 空格缩进、100 字符行宽、保留键顺序、多行数组保留尾随逗号。
- `ruff.toml`：100 字符行宽、4 空格缩进，启用语法错误、导入顺序和常见 bug 规则。
- `rustfmt.toml`：100 字符行宽、4 空格缩进，只使用 stable 选项。
- `.shellcheckrc`：允许跟随 `source`/`.` 引入的脚本，并让路径相对当前脚本解析。

Go、Terraform、shfmt 没有独立的配置文件：

- gofmt 和 goimports 使用 Go 语言标准格式。
- terraform fmt 使用 Terraform 的规范格式。
- shfmt 的缩进、case 分支和重定向风格直接写在 `.lefthook.yaml` 中。

## 安装依赖

macOS 示例：

```bash
brew install lefthook prek node go shfmt shellcheck taplo terraform rustup ruff
npm install --global @biomejs/biome prettier markdownlint-cli2
go install golang.org/x/tools/cmd/goimports@latest
rustup component add rustfmt
```

确认命令可用：

```bash
for cmd in lefthook prek biome prettier markdownlint-cli2 gofmt goimports \
  shfmt shellcheck taplo terraform rustfmt ruff; do
  command -v "$cmd" >/dev/null || echo "missing: $cmd"
done
```

只有对应类型的文件被暂存时，Lefthook 才会执行该类型的命令。缺少工具不会影响
其他文件类型，但会阻止当前类型的提交。

## 使用方式

安装或更新 Git 钩子：

```bash
lefthook install
```

手动运行一次 `pre-commit` 检查：

```bash
lefthook run pre-commit
```

临时跳过全部 Lefthook 钩子：

```bash
LEFTHOOK=0 git commit
```

只跳过指定命令：

```bash
LEFTHOOK_EXCLUDE=biome,markdown-lint git commit
```

## 注意事项

- `stage_fixed: true` 会把格式化后的文件重新加入暂存区。如果文件只暂存了一部分，
  修复后会把整个文件加入暂存区，提交前请检查 `git diff --cached`。
- 无扩展名的 Shell 脚本不会命中 `*.sh`、`*.bash` 规则；需要时在 `.lefthook.yaml`
  中补充 `files` 条件。
- `terraform fmt` 只负责格式，不执行 `terraform validate`。
- 根目录配置是唯一事实来源；子项目如需独立规则，应在对应目录放置工具支持的配置，
  并确认它能继承或覆盖根目录规则。
- 新增语言时，同时补充配置文件、`pre-commit` 命令和本说明；会改写文件的命令必须
  使用 `stage_fixed: true`。
