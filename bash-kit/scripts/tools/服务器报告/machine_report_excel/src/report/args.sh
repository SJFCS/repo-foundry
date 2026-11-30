#
# server_report.sh 命令行参数。
#
# 参数只影响“选择哪些已注册列”和“如何渲染”，不会定义新的指标 DSL。
# 指标仍然只来自 src/report/columns.sh 的 add_column 注册表。
#
# 解析结果写入 REPORT_* 全局变量，供后续注册表、采集和输出模块读取。

REPORT_ACTION=run
REPORT_NO_COLOR_SET=${NO_COLOR:-}
REPORT_CSV_DIR=''
REPORT_CSV_BOM=0
REPORT_CSV_CRLF=0
REPORT_CSV_APPEND=0
REPORT_CSV_NAME_BY=${REPORT_CSV_NAME_BY:-IP}
REPORT_ENV_TAG=${REPORT_ENV:-}
REPORT_COLUMNS_SPEC=''
REPORT_MAX_CELL=${REPORT_MAX_CELL:-56}
REPORT_MAX_WIDTH=${REPORT_MAX_WIDTH:-0}
REPORT_WIDTH_MODE=${REPORT_WIDTH_MODE:-auto}
REPORT_LABEL_SPECS=()
REPORT_VALUE_SPECS=()

# 打印帮助。帮助中只描述当前真实存在的入口，不保留已删除的配置功能。
server_report_usage() {
    cat <<'EOF'
服务器报告：按脚本中的列定义采集数据并绘制表格。

用法:
  server_report.sh [--no-color] [--env PROD]
  server_report.sh [--columns HOST,CPU,...]
  server_report.sh [--label KEY=标题] [--value KEY=值]
  server_report.sh [--max-width N] [--fit auto|split|shrink]
  server_report.sh --list-columns
  server_report.sh --csv DIR [--csv-bom] [--csv-crlf] [--csv-append]
  server_report.sh --csv DIR --csv-name-by IP|HOST|字段名

列注册:
  编辑 src/report/columns.sh，格式为：
    add_column 字段名 "表头" 内容函数

取值函数:
  编辑 src/handlers/handlers.sh 中对应的 handler_* 函数。

CSV 文件命名:
  - 默认使用 IP 字段，文件名形如 summary-192.168.1.10.csv；
  - 没有 IP 时回退到 HOST；
  - 可用 --csv-name-by 指定任意已注册字段。
  - 没有物理磁盘明细时不生成 disks-*.csv。

输出约定:
  - 不传 --columns 时，终端和 CSV 都自动使用全部已注册列；
  - --columns 使用同一顺序同时约束终端和 CSV；
  - 终端显示中文表头，CSV 使用字段名表头，内容和顺序完全一致。
EOF
}

# 解析命令行。成功返回 0，参数错误返回 2。
server_report_parse_args() {
    REPORT_ACTION=run
    REPORT_NO_COLOR_SET=${NO_COLOR:-}
    REPORT_CSV_DIR=''
    REPORT_CSV_BOM=0
    REPORT_CSV_CRLF=0
    REPORT_CSV_APPEND=0
    REPORT_CSV_NAME_BY=${REPORT_CSV_NAME_BY:-IP}
    REPORT_ENV_TAG=${REPORT_ENV:-}
    REPORT_COLUMNS_SPEC=''
    REPORT_MAX_CELL=${REPORT_MAX_CELL:-56}
    REPORT_MAX_WIDTH=${REPORT_MAX_WIDTH:-0}
    REPORT_WIDTH_MODE=${REPORT_WIDTH_MODE:-auto}
    REPORT_LABEL_SPECS=()
    REPORT_VALUE_SPECS=()

    while [ $# -gt 0 ]; do
        case $1 in
            --no-color)
                REPORT_NO_COLOR_SET=1
                ;;
            --csv)
                [ $# -ge 2 ] || {
                    printf '%s\n' '--csv 需要一个目录' >&2
                    return 2
                }
                REPORT_CSV_DIR=$2
                shift
                ;;
            --csv-bom)
                REPORT_CSV_BOM=1
                ;;
            --csv-crlf)
                REPORT_CSV_CRLF=1
                ;;
            --csv-append)
                REPORT_CSV_APPEND=1
                ;;
            --csv-name-by)
                [ $# -ge 2 ] || {
                    printf '%s\n' '--csv-name-by 需要一个字段名，例如 IP 或 HOST' >&2
                    return 2
                }
                REPORT_CSV_NAME_BY=$2
                shift
                ;;
            --env)
                [ $# -ge 2 ] || {
                    printf '%s\n' '--env 需要一个值，例如 PROD 或 TEST' >&2
                    return 2
                }
                REPORT_ENV_TAG=$2
                shift
                ;;
            --columns)
                [ $# -ge 2 ] || {
                    printf '%s\n' '--columns 需要字段列表，例如 HOST,CPU,LOAD1' >&2
                    return 2
                }
                REPORT_COLUMNS_SPEC=$2
                shift
                ;;
            --label)
                [ $# -ge 2 ] || {
                    printf '%s\n' '--label 需要 KEY=标题' >&2
                    return 2
                }
                REPORT_LABEL_SPECS+=("$2")
                shift
                ;;
            --value)
                [ $# -ge 2 ] || {
                    printf '%s\n' '--value 需要 KEY=值' >&2
                    return 2
                }
                REPORT_VALUE_SPECS+=("$2")
                shift
                ;;
            --max-cell)
                [ $# -ge 2 ] || {
                    printf '%s\n' '--max-cell 需要一个数字' >&2
                    return 2
                }
                REPORT_MAX_CELL=$2
                shift
                ;;
            --max-width)
                [ $# -ge 2 ] || {
                    printf '%s\n' '--max-width 需要一个数字，0 表示不限制' >&2
                    return 2
                }
                REPORT_MAX_WIDTH=$2
                shift
                ;;
            --fit)
                [ $# -ge 2 ] || {
                    printf '%s\n' '--fit 需要 auto、split 或 shrink' >&2
                    return 2
                }
                REPORT_WIDTH_MODE=$2
                shift
                ;;
            --list-columns)
                REPORT_ACTION=list
                ;;
            -h|--help)
                REPORT_ACTION=help
                ;;
            *)
                printf '未知参数: %s\n' "$1" >&2
                return 2
                ;;
        esac
        shift
    done
    return 0
}
