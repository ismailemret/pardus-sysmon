#!/usr/bin/env bash
# sysmon.sh - Unified CLI, TUI, and GUI system monitor for Pardus Linux.
# Consumes key=value telemetry emitted by build/sysprobe.

set -euo pipefail
export LC_ALL=C

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
PROBE_BIN="${ROOT_DIR}/build/sysprobe"
CONFIG_FILE="${ROOT_DIR}/config/sysmon.conf"
LOG_DIR="${ROOT_DIR}/logs"
REPORT_DIR="${ROOT_DIR}/reports"
LOG_FILE="${LOG_DIR}/sysmon.log"
ERR_LOG_FILE="${LOG_DIR}/sysmon-error.log"
CRON_TAG="# pardus-sysmon-managed"

CFG_TARGET_MOUNT="/"
CFG_CPU_WARN_PCT="80.0"
CFG_MEM_WARN_PCT="80.0"
CFG_SWAP_WARN_PCT="70.0"
CFG_DISK_WARN_PCT="85.0"
CFG_LOAD_1M_WARN="2.0"
CFG_LOG_TAIL_LINES="25"

LAST_REPORT_FILE=""
M_TIMESTAMP="" M_HOST="" M_MOUNT=""
M_CPU_PCT="" M_CPU_STATUS=""
M_MEM_USED="" M_MEM_TOTAL="" M_MEM_AVAIL="" M_MEM_PCT="" M_MEM_STATUS=""
M_SWAP_USED="" M_SWAP_TOTAL="" M_SWAP_PCT="" M_SWAP_STATUS=""
M_LOAD_1="" M_LOAD_5="" M_LOAD_15="" M_LOAD_STATUS=""
M_PROCS_RUN="" M_PROCS_TOT=""
M_DISK_USED="" M_DISK_TOTAL="" M_DISK_AVAIL="" M_DISK_PCT="" M_DISK_STATUS=""
M_WARN_COUNT=0

ensure_dirs() {
    mkdir -p -- "${LOG_DIR}" "${REPORT_DIR}"
}

log_info() {
    local ts
    ts="$(date '+%Y-%m-%d %H:%M:%S')"
    ensure_dirs
    printf '[%s] [INFO] %s\n' "${ts}" "$1" >> "${LOG_FILE}"
}

log_error() {
    local ts
    ts="$(date '+%Y-%m-%d %H:%M:%S')"
    ensure_dirs
    printf '[%s] [ERROR] %s\n' "${ts}" "$1" >> "${ERR_LOG_FILE}"
    printf 'sysmon: %s\n' "$1" >&2
}

read_config_value() {
    local key="$1" fallback="$2" val
    if [[ ! -r "${CONFIG_FILE}" ]]; then
        printf '%s\n' "${fallback}"
        return 0
    fi
    val="$(grep -E "^[[:space:]]*${key}[[:space:]]*=" "${CONFIG_FILE}" \
        | sed -E 's/^[^=]*=[[:space:]]*//; s/[[:space:]]*$//' \
        | awk 'NF { v = $0 } END { print v }' || true)"
    printf '%s\n' "${val:-${fallback}}"
}

load_config() {
    CFG_TARGET_MOUNT="$(read_config_value TARGET_MOUNT "${CFG_TARGET_MOUNT}")"
    CFG_CPU_WARN_PCT="$(read_config_value CPU_WARN_PCT "${CFG_CPU_WARN_PCT}")"
    CFG_MEM_WARN_PCT="$(read_config_value MEM_WARN_PCT "${CFG_MEM_WARN_PCT}")"
    CFG_SWAP_WARN_PCT="$(read_config_value SWAP_WARN_PCT "${CFG_SWAP_WARN_PCT}")"
    CFG_DISK_WARN_PCT="$(read_config_value DISK_WARN_PCT "${CFG_DISK_WARN_PCT}")"
    CFG_LOAD_1M_WARN="$(read_config_value LOAD_1M_WARN "${CFG_LOAD_1M_WARN}")"
    CFG_LOG_TAIL_LINES="$(read_config_value LOG_TAIL_LINES "${CFG_LOG_TAIL_LINES}")"
    if [[ ! "${CFG_LOG_TAIL_LINES}" =~ ^[0-9]+$ ]] || (( CFG_LOG_TAIL_LINES < 1 )); then
        CFG_LOG_TAIL_LINES="25"
    fi
}

run_probe() {
    local mount_path="$1" raw
    ensure_dirs
    if [[ ! -x "${PROBE_BIN}" ]]; then
        log_error "probe binary missing or not executable: ${PROBE_BIN} (run make)"
        return 1
    fi
    if ! raw="$("${PROBE_BIN}" "${mount_path}" 2>> "${ERR_LOG_FILE}")"; then
        log_error "sysprobe failed for mount '${mount_path}' (see ${ERR_LOG_FILE})"
        return 1
    fi
    if [[ -z "${raw}" ]]; then
        log_error "sysprobe returned empty output for mount '${mount_path}'"
        return 1
    fi
    log_info "probe ok mount=${mount_path}"
    printf '%s\n' "${raw}"
}

extract_metric() {
    local raw="$1" key="$2" val
    val="$(printf '%s\n' "${raw}" \
        | grep -E "^${key}=.+$" \
        | sed -E "s/^${key}=//" \
        | awk 'NR == 1 { sub(/[[:space:]]+$/, ""); print $0 }' || true)"
    printf '%s\n' "${val:-N/A}"
}

eval_threshold() {
    awk -v v="$1" -v lim="$2" '
        BEGIN {
            if (v !~ /^[0-9]+([.][0-9]+)?$/ || lim !~ /^[0-9]+([.][0-9]+)?$/) {
                print "UNKNOWN"
            } else if ((v + 0) >= (lim + 0)) {
                print "WARN"
            } else {
                print "OK"
            }
        }'
}

collect_metrics() {
    local mount_path="$1" raw st
    raw="$(run_probe "${mount_path}")" || return 1
    M_TIMESTAMP="$(date '+%Y-%m-%d %H:%M:%S')"
    M_HOST="$(hostname -s 2>/dev/null || printf 'pardus')"
    M_MOUNT="$(extract_metric "${raw}" DISK_MOUNT)"
    M_CPU_PCT="$(extract_metric "${raw}" CPU_USAGE_PCT)"
    M_MEM_USED="$(extract_metric "${raw}" MEM_USED_MB)"
    M_MEM_TOTAL="$(extract_metric "${raw}" MEM_TOTAL_MB)"
    M_MEM_AVAIL="$(extract_metric "${raw}" MEM_AVAIL_MB)"
    M_MEM_PCT="$(extract_metric "${raw}" MEM_USAGE_PCT)"
    M_SWAP_USED="$(extract_metric "${raw}" SWAP_USED_MB)"
    M_SWAP_TOTAL="$(extract_metric "${raw}" SWAP_TOTAL_MB)"
    M_SWAP_PCT="$(extract_metric "${raw}" SWAP_USAGE_PCT)"
    M_LOAD_1="$(extract_metric "${raw}" LOAD_1M)"
    M_LOAD_5="$(extract_metric "${raw}" LOAD_5M)"
    M_LOAD_15="$(extract_metric "${raw}" LOAD_15M)"
    M_PROCS_RUN="$(extract_metric "${raw}" PROCS_RUNNING)"
    M_PROCS_TOT="$(extract_metric "${raw}" PROCS_TOTAL)"
    M_DISK_USED="$(extract_metric "${raw}" DISK_USED_GB)"
    M_DISK_TOTAL="$(extract_metric "${raw}" DISK_TOTAL_GB)"
    M_DISK_AVAIL="$(extract_metric "${raw}" DISK_AVAIL_GB)"
    M_DISK_PCT="$(extract_metric "${raw}" DISK_USAGE_PCT)"

    M_CPU_STATUS="$(eval_threshold "${M_CPU_PCT}" "${CFG_CPU_WARN_PCT}")"
    M_MEM_STATUS="$(eval_threshold "${M_MEM_PCT}" "${CFG_MEM_WARN_PCT}")"
    M_SWAP_STATUS="$(eval_threshold "${M_SWAP_PCT}" "${CFG_SWAP_WARN_PCT}")"
    M_LOAD_STATUS="$(eval_threshold "${M_LOAD_1}" "${CFG_LOAD_1M_WARN}")"
    M_DISK_STATUS="$(eval_threshold "${M_DISK_PCT}" "${CFG_DISK_WARN_PCT}")"

    M_WARN_COUNT=0
    for st in "${M_CPU_STATUS}" "${M_MEM_STATUS}" "${M_SWAP_STATUS}" \
        "${M_LOAD_STATUS}" "${M_DISK_STATUS}"; do
        if [[ "${st}" == "WARN" ]]; then
            M_WARN_COUNT=$((M_WARN_COUNT + 1))
        fi
    done
    return 0
}

build_report_text() {
    local sep="==============================================================="
    printf '%s\n' "${sep}"
    printf 'Pardus System Monitor Report (pardus-sysmon)\n'
    printf 'Timestamp : %s\nHost      : %s\nMount     : %s\n' \
        "${M_TIMESTAMP}" "${M_HOST}" "${M_MOUNT}"
    printf '%s\n' "${sep}"
    printf '%-10s %-29s %-10s %s\n' "METRIC" "VALUE" "LIMIT" "STATUS"
    printf '%-10s %-29s %-10s %s\n' "----------" "-----------------------------" "----------" "------"
    printf '%-10s %-29s %-10s %s\n' "CPU" "${M_CPU_PCT}%" ">=${CFG_CPU_WARN_PCT}%" "${M_CPU_STATUS}"
    printf '%-10s %-29s %-10s %s\n' "Memory" "${M_MEM_USED}/${M_MEM_TOTAL} MB (${M_MEM_PCT}%)" ">=${CFG_MEM_WARN_PCT}%" "${M_MEM_STATUS}"
    printf '%-10s %-29s %-10s %s\n' "MemAvail" "${M_MEM_AVAIL} MB" "-" "INFO"
    printf '%-10s %-29s %-10s %s\n' "Swap" "${M_SWAP_USED}/${M_SWAP_TOTAL} MB (${M_SWAP_PCT}%)" ">=${CFG_SWAP_WARN_PCT}%" "${M_SWAP_STATUS}"
    printf '%-10s %-29s %-10s %s\n' "LoadAvg" "${M_LOAD_1} / ${M_LOAD_5} / ${M_LOAD_15}" ">=${CFG_LOAD_1M_WARN}" "${M_LOAD_STATUS}"
    printf '%-10s %-29s %-10s %s\n' "Procs" "${M_PROCS_RUN} run / ${M_PROCS_TOT} total" "-" "INFO"
    printf '%-10s %-29s %-10s %s\n' "Disk" "${M_DISK_USED}/${M_DISK_TOTAL} GB (${M_DISK_PCT}%)" ">=${CFG_DISK_WARN_PCT}%" "${M_DISK_STATUS}"
    printf '%-10s %-29s %-10s %s\n' "DiskAvail" "${M_DISK_AVAIL} GB" "-" "INFO"
    printf '%s\n' "${sep}"
    printf 'Summary   : %d threshold warning(s)\n' "${M_WARN_COUNT}"
}

generate_report() {
    collect_metrics "$1" || return 1
    ensure_dirs
    LAST_REPORT_FILE="${REPORT_DIR}/sysmon_$(date '+%Y%m%d_%H%M%S').txt"
    build_report_text > "${LAST_REPORT_FILE}"
    log_info "report saved: ${LAST_REPORT_FILE} (warnings=${M_WARN_COUNT})"
}

extract_warnings() {
    grep -E '[[:space:]]WARN$' \
        | sed -E 's/[[:space:]]+/ | /g' \
        | awk '{ print "ALERT: " $0 }' || true
}

get_recent_logs() {
    local lines="$1"
    ensure_dirs
    printf '=== %s (last %s) ===\n' "${LOG_FILE}" "${lines}"
    if [[ -s "${LOG_FILE}" ]]; then
        tail -n "${lines}" "${LOG_FILE}"
    else
        printf '(empty)\n'
    fi
    printf '\n=== %s (last %s) ===\n' "${ERR_LOG_FILE}" "${lines}"
    if [[ -s "${ERR_LOG_FILE}" ]]; then
        tail -n "${lines}" "${ERR_LOG_FILE}"
    else
        printf '(empty)\n'
    fi
}

show_config_text() {
    printf 'Config file    : %s\n' "${CONFIG_FILE}"
    printf 'TARGET_MOUNT   : %s\n' "${CFG_TARGET_MOUNT}"
    printf 'CPU_WARN_PCT   : %s%%\n' "${CFG_CPU_WARN_PCT}"
    printf 'MEM_WARN_PCT   : %s%%\n' "${CFG_MEM_WARN_PCT}"
    printf 'SWAP_WARN_PCT  : %s%%\n' "${CFG_SWAP_WARN_PCT}"
    printf 'DISK_WARN_PCT  : %s%%\n' "${CFG_DISK_WARN_PCT}"
    printf 'LOAD_1M_WARN   : %s\n' "${CFG_LOAD_1M_WARN}"
    printf 'LOG_TAIL_LINES : %s\n' "${CFG_LOG_TAIL_LINES}"
}

cron_status() {
    local existing line
    existing="$(crontab -l 2>/dev/null || true)"
    line="$(printf '%s\n' "${existing}" | grep -F "${CRON_TAG}" || true)"
    if [[ -n "${line}" ]]; then
        printf 'ACTIVE: %s\n' "${line}"
    else
        printf 'INACTIVE: no managed crontab entry\n'
    fi
}

cron_add() {
    local interval="$1" mount_path="$2"
    local schedule script_path entry existing filtered new_tab
    if [[ ! "${interval}" =~ ^[0-9]+$ ]] || (( interval < 1 || interval > 60 )); then
        log_error "invalid cron interval '${interval}' (expected 1-60 minutes)"
        return 1
    fi
    if [[ ! -d "${mount_path}" ]]; then
        log_error "mount path does not exist: ${mount_path}"
        return 1
    fi
    if (( interval == 60 )); then
        schedule="0 * * * *"
    else
        schedule="*/${interval} * * * *"
    fi
    script_path="${SCRIPT_DIR}/$(basename -- "${BASH_SOURCE[0]}")"
    entry="${schedule} \"${script_path}\" --cli --mount \"${mount_path}\" --report --quiet ${CRON_TAG}"
    existing="$(crontab -l 2>/dev/null || true)"
    filtered="$(printf '%s\n' "${existing}" | grep -vF "${CRON_TAG}" | awk 'NF' || true)"
    if [[ -n "${filtered}" ]]; then
        new_tab="$(printf '%s\n%s\n' "${filtered}" "${entry}")"
    else
        new_tab="${entry}"
    fi
    if ! printf '%s\n' "${new_tab}" | crontab - 2>> "${ERR_LOG_FILE}"; then
        log_error "failed to install crontab entry (see ${ERR_LOG_FILE})"
        return 1
    fi
    log_info "installed crontab entry: interval=${interval}m mount=${mount_path}"
    printf 'Crontab updated (%s min, mount=%s).\n' "${interval}" "${mount_path}"
}

cron_remove() {
    local existing filtered
    existing="$(crontab -l 2>/dev/null || true)"
    if [[ "${existing}" != *"${CRON_TAG}"* ]]; then
        printf 'No managed crontab entry found.\n'
        return 0
    fi
    filtered="$(printf '%s\n' "${existing}" | grep -vF "${CRON_TAG}" | awk 'NF' || true)"
    if [[ -z "${filtered}" ]]; then
        crontab -r 2>> "${ERR_LOG_FILE}" || true
    elif ! printf '%s\n' "${filtered}" | crontab - 2>> "${ERR_LOG_FILE}"; then
        log_error "failed to update crontab (see ${ERR_LOG_FILE})"
        return 1
    fi
    log_info "removed crontab entry"
    printf 'Crontab entry removed.\n'
}

print_usage() {
    cat << 'USAGE'
Usage: sysmon.sh [MODE] [OPTIONS]

Modes:
  --cli                  Headless CLI mode (default if non-TTY)
  --tui                  Interactive whiptail terminal menu (default on TTY)
  --gui                  Desktop GUI menu (yad preferred, zenity fallback)
  -h, --help             Show this help message

CLI Options:
  -m, --mount PATH       Target mount point (default: config TARGET_MOUNT)
  -r, --report           Save report file under reports/
  -q, --quiet            Suppress report stdout (useful for cron)
      --check            Exit with code 2 when any threshold is WARN
      --config           Print active threshold configuration
      --logs [N]         Show last N lines of stdout/error logs
      --cron-add MIN     Install/update managed cron job (1-60 minutes)
      --cron-remove      Remove managed cron job
      --cron-status      Show managed cron job status

GUI Options (after --gui):
      --gui-tool TOOL    Force GUI backend (yad or zenity)
USAGE
}

run_cli() {
    local mount_path="${CFG_TARGET_MOUNT}"
    local do_report=0 do_quiet=0 do_check=0 do_config=0 do_logs=0
    local log_lines="${CFG_LOG_TAIL_LINES}"
    local cron_action="" cron_interval="" action_done=0
    while (( $# > 0 )); do
        case "$1" in
            -m|--mount)
                if (( $# < 2 )) || [[ -z "$2" ]]; then
                    log_error "--mount requires PATH"
                    return 1
                fi
                mount_path="$2"
                shift 2
                ;;
            -r|--report) do_report=1; shift ;;
            -q|--quiet) do_quiet=1; shift ;;
            --check) do_check=1; shift ;;
            --config) do_config=1; shift ;;
            --logs)
                if [[ "${2:-}" =~ ^[0-9]+$ ]]; then
                    log_lines="$2"
                    shift 2
                else
                    shift
                fi
                do_logs=1
                ;;
            --cron-add)
                if (( $# < 2 )) || [[ -z "$2" ]]; then
                    log_error "--cron-add requires MINUTES"
                    return 1
                fi
                cron_action="add"
                cron_interval="$2"
                shift 2
                ;;
            --cron-remove) cron_action="remove"; shift ;;
            --cron-status) cron_action="status"; shift ;;
            -h|--help) print_usage; return 0 ;;
            *) log_error "unknown option: $1"; return 1 ;;
        esac
    done
    if (( do_config == 1 )); then
        show_config_text
        action_done=1
    fi
    if (( do_logs == 1 )); then
        get_recent_logs "${log_lines}"
        action_done=1
    fi
    case "${cron_action}" in
        add) cron_add "${cron_interval}" "${mount_path}"; action_done=1 ;;
        remove) cron_remove; action_done=1 ;;
        status) cron_status; action_done=1 ;;
        *) ;;
    esac
    if (( do_report == 1 || do_check == 1 || action_done == 0 )); then
        if (( do_report == 1 )); then
            generate_report "${mount_path}"
            if (( do_quiet == 0 )); then
                cat -- "${LAST_REPORT_FILE}"
            fi
        else
            collect_metrics "${mount_path}"
            if (( do_quiet == 0 )); then
                build_report_text
            fi
        fi
        if (( do_quiet == 0 && M_WARN_COUNT > 0 )); then
            build_report_text | extract_warnings
        fi
        if (( do_check == 1 && M_WARN_COUNT > 0 )); then
            return 2
        fi
    fi
}

tui_show_text() {
    local title="$1" content="$2" tmp_file
    tmp_file="$(mktemp)"
    printf '%s\n' "${content}" > "${tmp_file}"
    whiptail --title "${title}" --scrolltext --textbox "${tmp_file}" 22 78 || true
    rm -f -- "${tmp_file}"
}

tui_cron_menu() {
    local mount_path="$1" choice interval out
    while true; do
        if ! choice="$(whiptail --title "pardus-sysmon - Crontab" \
            --menu "Select crontab action (mount: ${mount_path})" 15 68 5 \
            "status" "Show current managed cron status" \
            "add"    "Install or update cron interval (1-60 min)" \
            "remove" "Remove managed cron job" \
            "back"   "Return to main menu" \
            3>&1 1>&2 2>&3)"; then
            break
        fi
        case "${choice}" in
            status)
                out="$(cron_status)"
                whiptail --title "Crontab Status" --msgbox "${out}" 10 72 || true
                ;;
            add)
                if interval="$(whiptail --title "Cron Interval" \
                    --inputbox "Run interval in minutes (1-60):" 10 56 "15" \
                    3>&1 1>&2 2>&3)"; then
                    if out="$(cron_add "${interval}" "${mount_path}" 2>&1)"; then
                        whiptail --title "Crontab Updated" --msgbox "${out}" 10 64 || true
                    else
                        whiptail --title "Error" --msgbox "${out}" 10 64 || true
                    fi
                fi
                ;;
            remove)
                out="$(cron_remove 2>&1 || true)"
                whiptail --title "Crontab Removed" --msgbox "${out}" 10 64 || true
                ;;
            back) break ;;
            *) ;;
        esac
    done
}

run_tui() {
    local mount_path="$1" choice content new_mount
    if ! command -v whiptail >/dev/null 2>&1; then
        log_error "whiptail is not installed"
        return 1
    fi
    while true; do
        if ! choice="$(whiptail --title "pardus-sysmon TUI" \
            --menu "Pardus System Monitor (mount: ${mount_path})" 18 70 7 \
            "live"   "View live telemetry and threshold status" \
            "report" "Generate and save report under reports/" \
            "mount"  "Change target mount point" \
            "logs"   "View recent stdout and error logs" \
            "config" "View active threshold configuration" \
            "cron"   "Manage scheduled crontab job" \
            "exit"   "Exit" \
            3>&1 1>&2 2>&3)"; then
            break
        fi
        case "${choice}" in
            live)
                if collect_metrics "${mount_path}"; then
                    content="$(build_report_text)"
                    tui_show_text "Live System Status" "${content}"
                else
                    whiptail --title "Error" --msgbox "Probe failed. Check ${ERR_LOG_FILE}." 10 64 || true
                fi
                ;;
            report)
                if generate_report "${mount_path}"; then
                    content="$(printf 'Saved: %s\n\n' "${LAST_REPORT_FILE}"; cat -- "${LAST_REPORT_FILE}")"
                    tui_show_text "Report Saved" "${content}"
                else
                    whiptail --title "Error" --msgbox "Report failed. Check ${ERR_LOG_FILE}." 10 64 || true
                fi
                ;;
            mount)
                if new_mount="$(whiptail --title "Target Mount Point" \
                    --inputbox "Enter filesystem mount path:" 10 56 "${mount_path}" \
                    3>&1 1>&2 2>&3)"; then
                    if [[ -d "${new_mount}" ]]; then
                        mount_path="${new_mount}"
                    else
                        whiptail --title "Invalid Path" --msgbox "Directory not found: ${new_mount}" 10 58 || true
                    fi
                fi
                ;;
            logs)
                tui_show_text "Recent Logs" "$(get_recent_logs "${CFG_LOG_TAIL_LINES}")"
                ;;
            config)
                tui_show_text "Active Configuration" "$(show_config_text)"
                ;;
            cron)
                tui_cron_menu "${mount_path}"
                ;;
            exit) break ;;
            *) ;;
        esac
    done
}

detect_gui_tool() {
    local preferred="${1:-}"
    if [[ -n "${preferred}" ]]; then
        if command -v "${preferred}" >/dev/null 2>&1; then
            printf '%s\n' "${preferred}"
            return 0
        fi
        log_error "requested GUI tool not installed: ${preferred}"
        return 1
    fi
    if command -v yad >/dev/null 2>&1; then
        printf 'yad\n'
    elif command -v zenity >/dev/null 2>&1; then
        printf 'zenity\n'
    else
        log_error "neither yad nor zenity is installed"
        return 1
    fi
}

gui_msg() {
    local tool="$1" kind="$2" title="$3" text="$4"
    if [[ "${kind}" == "error" ]]; then
        "${tool}" --error --title="${title}" --text="${text}" --width=420 || true
    else
        "${tool}" --info --title="${title}" --text="${text}" --width=420 || true
    fi
}

gui_textbox() {
    local tool="$1" title="$2" content="$3" tmp_file
    tmp_file="$(mktemp)"
    printf '%s\n' "${content}" > "${tmp_file}"
    if [[ "${tool}" == "yad" ]]; then
        yad --text-info --title="${title}" --filename="${tmp_file}" \
            --fontname="Monospace 10" --width=740 --height=480 || true
    else
        zenity --text-info --title="${title}" --filename="${tmp_file}" \
            --width=740 --height=480 || true
    fi
    rm -f -- "${tmp_file}"
}

gui_input() {
    local tool="$1" title="$2" prompt="$3" default_val="$4"
    "${tool}" --entry --title="${title}" --text="${prompt}" \
        --entry-text="${default_val}" --width=420
}

gui_pick() {
    local tool="$1" title="$2" prompt="$3" out c
    shift 3
    ensure_dirs
    out="$("${tool}" --list --title="${title}" --text="${prompt}" \
        --column="ID" --column="Action" --hide-column=1 --print-column=1 \
        --separator="|" --width=500 --height=360 "$@" 2>>"${ERR_LOG_FILE}")" || return 1
    c="$(printf '%s\n' "${out}" | awk -F'|' 'NR==1{sub(/\r$/,"",$1);gsub(/^[[:space:]]+|[[:space:]]+$/,"",$1);print $1}')"
    [[ -n "${c}" ]] || return 1
    printf '%s\n' "${c}"
}

gui_cron_menu() {
    local tool="$1" mount_path="$2" choice interval out
    while true; do
        if ! choice="$(gui_pick "${tool}" "pardus-sysmon - Crontab" "Mount: ${mount_path}" \
            "status" "Show current managed cron status" \
            "add"    "Install or update cron interval (1-60 min)" \
            "remove" "Remove managed cron job" \
            "back"   "Return to main menu")"; then
            break
        fi
        case "${choice}" in
            status)
                gui_msg "${tool}" "info" "Crontab Status" "$(cron_status)"
                ;;
            add)
                if interval="$(gui_input "${tool}" "Cron Interval" "Run interval in minutes (1-60):" "15")"; then
                    if out="$(cron_add "${interval}" "${mount_path}" 2>&1)"; then
                        gui_msg "${tool}" "info" "Crontab Updated" "${out}"
                    else
                        gui_msg "${tool}" "error" "Crontab Error" "${out}"
                    fi
                fi
                ;;
            remove)
                gui_msg "${tool}" "info" "Crontab Removed" "$(cron_remove 2>&1 || true)"
                ;;
            back) break ;;
            *) log_error "unexpected GUI choice: ${choice}"; break ;;
        esac
    done
}

run_gui() {
    local mount_path="$1" preferred="${2:-}" tool choice content new_mount
    if [[ -z "${DISPLAY:-}" && -z "${WAYLAND_DISPLAY:-}" ]]; then
        log_error "no graphical display detected (use --cli or --tui)"
        return 1
    fi
    if ! tool="$(detect_gui_tool "${preferred}")"; then
        return 1
    fi
    while true; do
        if ! choice="$(gui_pick "${tool}" "pardus-sysmon (${tool})" "Target mount: ${mount_path}" \
            "live"   "View live telemetry and threshold status" \
            "report" "Generate and save report under reports/" \
            "mount"  "Change target mount point" \
            "logs"   "View recent stdout and error logs" \
            "config" "View active threshold configuration" \
            "cron"   "Manage scheduled crontab job" \
            "exit"   "Exit")"; then
            break
        fi
        case "${choice}" in
            live)
                if collect_metrics "${mount_path}"; then
                    gui_textbox "${tool}" "Live System Status" "$(build_report_text)"
                else
                    gui_msg "${tool}" "error" "Probe Error" "Probe failed. Check ${ERR_LOG_FILE}."
                fi
                ;;
            report)
                if generate_report "${mount_path}"; then
                    content="$(printf 'Saved: %s\n\n' "${LAST_REPORT_FILE}"; cat -- "${LAST_REPORT_FILE}")"
                    gui_textbox "${tool}" "Report Saved" "${content}"
                else
                    gui_msg "${tool}" "error" "Report Error" "Report failed. Check ${ERR_LOG_FILE}."
                fi
                ;;
            mount)
                if new_mount="$(gui_input "${tool}" "Target Mount Point" "Enter mount path:" "${mount_path}")"; then
                    if [[ -d "${new_mount}" ]]; then
                        mount_path="${new_mount}"
                    else
                        gui_msg "${tool}" "error" "Invalid Path" "Directory not found: ${new_mount}"
                    fi
                fi
                ;;
            logs)
                gui_textbox "${tool}" "Recent Logs" "$(get_recent_logs "${CFG_LOG_TAIL_LINES}")"
                ;;
            config)
                gui_textbox "${tool}" "Active Configuration" "$(show_config_text)"
                ;;
            cron)
                gui_cron_menu "${tool}" "${mount_path}"
                ;;
            exit) break ;;
            *) log_error "unexpected GUI choice: ${choice}"; break ;;
        esac
    done
}

main() {
    local mode="" gui_pref=""
    load_config
    if (( $# == 0 )); then
        if [[ -t 0 && -t 1 ]] && command -v whiptail >/dev/null 2>&1; then
            mode="--tui"
        else
            mode="--cli"
        fi
    else
        case "$1" in
            --cli) shift; mode="--cli" ;;
            --tui) shift; mode="--tui" ;;
            --gui)
                shift
                mode="--gui"
                if [[ "${1:-}" == "--gui-tool" ]]; then
                    shift
                    gui_pref="${1:-}"
                    if [[ "${gui_pref}" != "yad" && "${gui_pref}" != "zenity" ]]; then
                        log_error "invalid --gui-tool value (expected yad or zenity)"
                        return 1
                    fi
                    shift
                fi
                ;;
            -h|--help) print_usage; return 0 ;;
            *) mode="--cli" ;;
        esac
    fi
    case "${mode}" in
        --cli) run_cli "$@" ;;
        --tui) run_tui "${CFG_TARGET_MOUNT}" ;;
        --gui) run_gui "${CFG_TARGET_MOUNT}" "${gui_pref}" ;;
        *) log_error "unknown mode: ${mode}"; return 1 ;;
    esac
}

main "$@"
