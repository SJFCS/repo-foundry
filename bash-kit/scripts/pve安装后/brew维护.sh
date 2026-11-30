btrfs scrub 检查阵列健康度
虚拟机关闭 cow 减少写入放大，不然ssd坏的快


chattr +C /var/lib/pve/local-btrfs/images  关闭虚拟机目录的CoW
如果开启的话要定期对raw进行碎片整理，btrfs filesystem deframent 缓解