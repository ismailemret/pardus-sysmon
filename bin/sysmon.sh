#!/usr/bin/env bash
# sysmon.sh - CLI/TUI/GUI monitor for Pardus Linux.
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

CFG_TARGET_MOUNT="/"
CFG_CPU_WARN_PCT="80.0"
CFG_MEM_WARN_PCT="80.0"
CFG_SWAP_WARN_PCT="70.0"
CFG_DISK_WARN_PCT="85.0"
CFG_LOAD_1M_WARN="2.0"
CFG_LOG_TAIL_LINES="25"

ensure_dirs() { mkdir -p -- "${LOG_DIR}" "${REPORT_DIR}"; }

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
        log_error "missing probe: ${PROBE_BIN}"
        return 1
    fi
    if ! raw="$("${PROBE_BIN}" "${mount_path}" 2>> "${ERR_LOG_FILE}")"; then
        log_error "sysprobe failed for '${mount_path}'"
        return 1
    fi
    [[ -n "${raw}" ]] || { log_error "empty probe output"; return 1; }
    log_info "probe ok mount=${mount_path}"
    printf '%s\n' "${raw}"
}

# === ENTRYPOINT ===
main() {
    local mode="${1:---cli}"
    load_config
    case "${mode}" in
        --cli)
            printf 'mount=%s cpu=%s mem=%s ' \
                "${CFG_TARGET_MOUNT}" "${CFG_CPU_WARN_PCT}" "${CFG_MEM_WARN_PCT}"
            printf 'swap=%s disk=%s load=%s tail=%s\n' \
                "${CFG_SWAP_WARN_PCT}" "${CFG_DISK_WARN_PCT}" "${CFG_LOAD_1M_WARN}" \
                "${CFG_LOG_TAIL_LINES}"
            run_probe "${CFG_TARGET_MOUNT}" ;;
        --tui|--gui) printf 'Mode %s pending.\n' "${mode}" ;;
        *) log_error "unknown option: ${mode}"; return 1 ;;
    esac
}

main "$@"
