# 工具安装目录

```bash
rm -rf ~/.local/share/mise

# 缓存

rm -rf ~/.cache/mise

# 用户配置

rm -rf ~/.config/mise
```

## 环境

我的建议
对于你的项目工具管理，可以这样分工：

- mise.toml：公共工具版本，例如 Node、Go、Rust、lefthook。
- mise.development.toml：开发环境特有的工具和环境变量。
- mise.production.toml：生产构建或部署需要的工具和变量。
- .miserc.toml：指定项目默认使用 development。

`mise.<env>.toml` 是对主配置的补充和覆盖，不会因为选择了环境文件，就丢弃 mise.toml 中已有的工具。
