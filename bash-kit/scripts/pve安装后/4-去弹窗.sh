echo 加强去除订阅弹窗
sed -r -i '/\/nodes\/localhost\/subscription/,+30 {
    /^\s+if\s*\(/ {
        :loop
        N
        /\s*\)\s*\{/!b loop
        s/(if\s*\([[:space:]]*res\s*===\s*null\s*(\|\|\s*res\s*===\s*undefined\s*)?(\|\|\s*!res\s*)?(\|\|\s*res\.data\.status\.toLowerCase\(\)\s*!==\s*['\''"]active['\''"]\s*)?[[:space:]]*\)\s*\{)/if(false){/
    }
}' /usr/share/javascript/proxmox-widget-toolkit/proxmoxlib.js

# root@pve:~# diff 1.js proxmoxlib.js
# 656c656,661
# <                     if(false){
# ---
# >                     if (
# >                         res === null ||
# >                         res === undefined ||
# >                         !res ||
# >                         res.data.status.toLowerCase() !== 'active'
# >                     ) {

# /usr/share/javascript/proxmox-widget-toolkit/proxmoxlib.js
# • 搜索并定位到包含 res.data.status.toLowerCase() !== 'active' 的那一行。
# • 将代码中的 !== 替换为 ===（即将不等于改为全等于）。


systemctl restart pveproxy

echo "请刷新浏览器缓存shift+f5"
