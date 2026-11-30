# 服务器报告

纯 Bash 的 Linux 服务器指标采集、终端表格和 CSV 导出工具。主机列使用完整主机名（`hostname -f`），终端宽度自动读取，不使用 `fzf`，不使用外部列配置。负载和内存只输出数值字段，不包含图形进度条。

运行环境只支持 Linux；在 macOS 上运行会直接报错退出。

源码按职责拆分在 `src/`，`build.sh` 最终只生成根目录的一个运行文件：

```text
server_report.sh
```

## 快速开始

```bash
./server_report.sh
./server_report.sh --env PROD
./server_report.sh --columns HOST,CPU,ENV,GPU
./server_report.sh --csv out/ --env PROD
./server_report.sh --csv out/ --csv-name-by HOST
```

修改 `src/` 后重新执行：

```bash
./build.sh
```

不要直接编辑根目录的 `server_report.sh`，它会被重新生成。

## 源码结构

| 文件                       | 职责                                       |
| -------------------------- | ------------------------------------------ |
| `src/table/text.sh`        | UTF-8 显示宽度、裁剪、补空格、TSV 基础函数 |
| `src/table/render.sh`      | 终端表格渲染、宽度压缩和自动拆表           |
| `src/table/csv.sh`         | TSV 转 CSV、BOM/CRLF、安全追加             |
| `src/handlers/collect.sh`  | Linux 系统数据采集                         |
| `src/handlers/handlers.sh` | 全部 `handler_*` 取值函数                  |
| `src/handlers/disks.sh`    | 物理磁盘明细表和 `disks-*.csv`             |
| `src/report/args.sh`       | 命令行参数                                 |
| `src/report/registry.sh`   | 列注册表                                   |
| `src/report/columns.sh`    | 日常维护的“字段 -> 表头 -> handler”清单    |
| `src/report/selection.sh`  | 终端和 CSV 共用的列选择                    |
| `src/report/collect.sh`    | 每个字段只执行一次，生成统一数据           |
| `src/report/output.sh`     | 从同一份数据输出终端表格或 CSV             |
| `src/report/main.sh`       | 主流程                                     |

`build.sh` 的合并顺序是：

```text
table 基础函数 -> handlers 采集 -> report 注册与输出 -> server_report_main
```

## 列注册

只需要编辑 `src/report/columns.sh`：

```bash
add_column HOST "主机" handler_host
add_column CPU  "CPU"  handler_cpu
add_column GPU  "显卡" handler_gpu
```

格式：

```text
add_column 字段名 "终端表头" 内容函数
```

- 字段名是 CSV 表头，也是 `--columns` 使用的名字。
- 终端表头只影响表格显示，不改变 CSV 字段名。
- 注册顺序同时决定终端和 CSV 的列顺序。
- 删除一行会同时从终端和 CSV 删除该列。
- 同名字段重复注册时，后面的定义覆盖前面的定义。

查看当前注册表：

```bash
./server_report.sh --list-columns
```

## 表格和 CSV 一致

整个报告只有一份列注册表和一份采集结果：

1. `columns.sh` 注册字段、终端标题和 handler。
2. 不传 `--columns` 时，自动选中全部已注册字段。
3. 传 `--columns` 时，终端和 CSV 共用同一个 `SELECTED_KEYS`。
4. 采集层按该顺序执行 handler，生成同一份 `REPORT_DATA_*` 数据。
5. 终端用这套数据生成中文表头，CSV 用同一套数据生成字段名表头。

因此不存在单独的 CSV 白名单，也不会出现终端和 CSV 列顺序不同。

```bash
./server_report.sh --no-color --columns HOST,CPU,ENV,GPU
./server_report.sh --csv out/ --columns HOST,CPU,ENV,GPU
```

终端列为 `主机 | CPU | 环境 | 显卡`，CSV 表头为 `HOST,CPU,ENV,GPU`，两边列顺序和值完全对应。CSV 模式会关闭 ANSI 颜色。

## 新增指标

1. 在 `src/handlers/handlers.sh` 增加 handler：

```bash
# 业务负责人，从环境变量读取。
handler_owner() {
    printf '%s' "${REPORT_OWNER:-}"
}
```

2. 在 `src/report/columns.sh` 注册：

```bash
add_column OWNER "负责人" handler_owner
```

3. 重新构建并运行：

```bash
./build.sh
./server_report.sh --columns HOST,OWNER
```

## 数组结果

handler 可以输出多行，表示多个 CPU、多张显卡或多个挂载点。采集层会把多行合并到同一个单元格，默认分隔符是 `; `：

```text
GPU-A; GPU-B
```

CPU 型号、显卡名称、显存和使用率都支持多值；多张显卡按采集顺序分别用 `; ` 分隔。存在 `nvidia-smi` 时显存显示 `已用/总量 GiB`、使用率显示百分比数值；无法读取时显示 `-`。

修改分隔符：

```bash
CELL_MULTI_SEPARATOR=',' ./server_report.sh --columns HOST,GPU
```

如果需要只显示第一项或数量，在 handler 内处理：

```bash
handler_gpu_first() {
    handler_gpu | head -n 1
}

handler_gpu_count() {
    handler_gpu | awk 'NF { count++ } END { print count + 0 }'
}
```

## 机器信息

- `HOST`：`hostname -f` 返回的完整主机名，失败时回退短主机名。
- `MACHINE_UUID`：DMI 产品 UUID，不可读时回退 `/etc/machine-id`。
- `VIRTUALIZATION`：`systemd-detect-virt` 的结果；物理机显示 `physical`。
- `MACHINE_VENDOR` / `SERVER_MODEL`：DMI 制造商与产品型号。
- `MEM_AVAIL_GIB`：`/proc/meminfo` 的可用内存，单位 GiB。

## 终端宽度

终端模式下，`--max-width 0` 会自动读取当前宽度，顺序为：

```text
stty size </dev/tty -> tput cols -> COLUMNS -> 120
```

- `--fit auto`：略超宽时压缩长列，列太多时自动拆表并重复首列。
- `--fit split`：超出宽度就拆表。
- `--fit shrink`：始终压缩成一张表。

```bash
./server_report.sh --fit auto
./server_report.sh --max-width 120 --max-cell 40
```

## 临时值和标题

```bash
./server_report.sh --value SITE=上海 --columns HOST,SITE
./server_report.sh --label SITE=机房 --value SITE=上海
```

- `--value KEY=值` 覆盖已有字段，或新增一个固定值字段。
- 新增字段同样自动进入终端和 CSV。
- `--label KEY=标题` 只修改终端标题，不改变 CSV 字段名。

需要长期保留时，请新增 handler 和 `add_column`，不要依赖临时参数。

## 导出 CSV

```bash
./server_report.sh --csv out/ --env PROD
./server_report.sh --csv out/ --csv-bom --csv-crlf
./server_report.sh --csv out/ --csv-append
./server_report.sh --csv out/ --csv-name-by HOST
./server_report.sh --csv out/ --columns HOST,CPU,GPU
```

- `out/summary-<名称>.csv`：一行汇总数据。
- `out/disks-<名称>.csv`：每块物理磁盘一行。
- 默认使用 `IP` 字段作为 `<名称>`，例如 `out/summary-192.168.1.10.csv`。
- 没有可用 IP 时回退到 `HOST`，也可用 `--csv-name-by 字段名` 指定其他已注册字段。
- 没有物理磁盘明细时只生成汇总文件，不生成空的 `disks-*.csv`。
- 不传 `--columns` 时，导出全部已注册列。
- CSV 表头使用字段名，终端使用中文标题，但列集合、列顺序和值一致。
- CSV 导出永远是纯文本，不包含 ANSI 转义序列。
- 追加模式会校验表头，表头不一致时拒绝写入。

磁盘明细的终端表格和 `disks-*.csv` 也使用同一个列集合：

```text
HOST IP DEVICE SIZE MEDIA MOUNTS MODEL
```

## 分发

只需要复制根目录的单文件：

```bash
scp server_report.sh root@192.168.1.100:/usr/local/bin/server_report
```

目标机器不需要 `src/`、`build.sh` 或其他 `.sh`。

## 构建检查

`./build.sh` 会执行：

- 合并 `src/` 模块并生成根目录 `server_report.sh`；
- 对源码模块执行 `bash -n`；
- 对成品执行 `bash -n`；
- 系统安装 `shellcheck` 时自动检查源码和成品。
