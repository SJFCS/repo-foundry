# apt update && apt full-upgrade
# apt-get update && apt-get dist-upgrade
pveupdate && pveupgrade

# 命令	主要职责	对应 APT 操作
# pveupdate	刷新软件包索引	apt-get update
# pveupgrade	执行系统软件包升级	apt-get dist-upgrade

# apt：面向交互式终端用户，输出更友好。
# apt-get：接口更稳定，更适合脚本自动化。

# PVE 使用滚动更新模式，full-upgrade 可以根据依赖关系安装或移除软件包，而普通 upgrade 不具备相同的处理能力