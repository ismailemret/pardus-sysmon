#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG_FILE="${PROJECT_ROOT}/config/sysmon.conf"
PROBE_BIN="${PROJECT_ROOT}/build/sysprobe"

if [[ -f "${CONFIG_FILE}" ]]; then
    # shellcheck source=/dev/null
    source "${CONFIG_FILE}"
fi

usage() {
    cat << 'USAGE'
Usage: sysmon.sh [MODE]
Modes:
  --cli       Run headless CLI report mode
  --tui       Launch whiptail terminal UI
  --gui       Launch Zenity/YAD graphical UI
  --help      Show this help message
USAGE
}

main() {
    local mode="${1:---help}"
    case "${mode}" in
        --cli)
            echo "[CLI] Stub mode active (TARGET_MOUNT=${TARGET_MOUNT:-/}, PROBE=${PROBE_BIN})"
            ;;
        --tui)
            echo "[TUI] Stub mode active"
            ;;
        --gui)
            echo "[GUI] Stub mode active"
            ;;
        --help|-h)
            usage
            ;;
        *)
            echo "Error: Invalid argument '${mode}'" >&2
            usage >&2
            exit 1
            ;;
    esac
}

main "$@"