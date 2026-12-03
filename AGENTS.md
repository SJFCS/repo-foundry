# 项目全局 Agent 规则

Skill Repository Architecture
skills/
First-party
自己编写、维护、测试的 Skill

registry/
Registry
外部来源、Skill 清单、分类、推荐和元数据

vendor/
Third-party
可选，经过审核并固定版本的第三方 Skill

scripts/
Tooling
搜索、安装、更新、校验、导出 Agent 配置


skill list                   # 列出所有 Skill
skill search kubernetes      # 搜索本地和外部索引
skill info git-commit        # 查看详情及来源
skill install frontend-design
skill update frontend-design
skill validate               # 校验 SKILL.md
skill sync                   # 更新外部 Registry 索引