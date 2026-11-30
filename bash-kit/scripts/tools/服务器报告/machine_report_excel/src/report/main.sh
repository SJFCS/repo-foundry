#
# 服务器报告主流程。
#
# 执行顺序：
#   1. 解析参数；
#   2. 应用 --value / --label（它们会更新同一个列注册表）；
#   3. 需要时打印列清单；
#   4. 初始化采集；
#   5. 解析终端/CSV 共用的列选择；
#   6. 统一采集一次数据；
#   7. 只走 CSV 或终端其中一个出口。

server_report_main() {
    server_report_parse_args "$@" || return $?
    case $REPORT_ACTION in
        help)
            server_report_usage
            return 0
            ;;
    esac

    server_report_apply_value_specs || return 1
    server_report_apply_label_specs || return 1
    if [ "$REPORT_ACTION" = list ]; then
        server_report_list_columns
        return 0
    fi

    ENV_TAG=$REPORT_ENV_TAG
    CSV_DIR=$REPORT_CSV_DIR
    server_report_setup_colors
    server_handlers_init || return 1

    server_report_resolve_selection || return 1
    server_report_collect_selected || return 1

    if [ -n "$REPORT_CSV_DIR" ]; then
        server_report_export_csv
        return $?
    fi
    server_report_render_terminal
}
