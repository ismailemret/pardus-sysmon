# pardus-sysmon

C-assisted system telemetry and monitoring tool for **Pardus 25.2 XFCE**, developed for **BLM0365 Linux Tools and Shell Programming** (Module 3.8 — *C-Assisted System Information Tool*, 2026-2027 Fall).

## Architecture

```text
/proc/{stat,meminfo,loadavg} + statvfs()
                 |
                 v
        build/sysprobe (C99)
                 |  KEY=VALUE (stdout) / errors (stderr -> logs/)
                 v
   bin/sysmon.sh (grep | sed | awk core)
      |            |             |
    --cli        --tui         --gui
  (headless)   (whiptail)   (yad/zenity)
```

## Mandatory Requirements Matrix

| Requirement | Implementation | Location |
|---|---|---|
| C99 zero-dependency probe | `/proc/stat` (200 ms delta), `/proc/meminfo`, `/proc/loadavg`, `statvfs()` | `src/sysprobe.c`, `Makefile` |
| Multi-stage pipeline & regex | `grep -E \| sed -E \| awk` (`read_config_value`, `extract_metric`, `extract_warnings`) | `bin/sysmon.sh` |
| Config thresholds & reports | Reads `config/sysmon.conf`; saves dated reports to `reports/` | `config/sysmon.conf`, `generate_report()` |
| Dated stdout/stderr logging | `>> logs/sysmon.log` and `2>> logs/sysmon-error.log` | `log_info()`, `log_error()`, `run_probe()`, `cron_*()` |
| Crontab management | Idempotent `# pardus-sysmon-managed` add/remove/status | `--cron-add`, `--cron-remove`, `--cron-status` |
| Single-core 3 modes | `--cli`, `--tui` (`whiptail`), `--gui` (`yad` / `zenity`) share core functions | `bin/sysmon.sh` |
| Pardus compatibility | Verified on Pardus 25.2 XFCE (64-bit) | See verification below |
| Demo video (>= 3 min, narrated) | `<YOUTUBE_VIDEO_URL>` | Update before final submission |

## Dependencies (Pardus 25.2 XFCE)

```bash
sudo apt update && sudo apt install -y build-essential git zenity yad whiptail shellcheck
```

## Build & Static Check

```bash
make clean && make && make check
```

Compiles `src/sysprobe.c` with `-std=c99 -Wall -Wextra -Werror -pedantic -O2 -D_POSIX_C_SOURCE=200809L` and runs `shellcheck bin/sysmon.sh`.

## Usage

```bash
# Default (opens whiptail TUI on interactive TTY, CLI otherwise)
./bin/sysmon.sh

# Headless CLI options
./bin/sysmon.sh --cli --mount / --report --check
./bin/sysmon.sh --cli --config
./bin/sysmon.sh --cli --logs 20
./bin/sysmon.sh --cli --cron-add 15
./bin/sysmon.sh --cli --cron-status
./bin/sysmon.sh --cli --cron-remove

# Interactive frontends
./bin/sysmon.sh --tui
./bin/sysmon.sh --gui
./bin/sysmon.sh --gui --gui-tool zenity
```

## Verification Summary

- Tested on Pardus 25.2 XFCE (~4 GB RAM VM, `/` on `/dev/sda1`, 23.13 GiB reported by `statvfs`).
- Error path verified: `./build/sysprobe /nonexistent` logs `ENOENT` to `stderr` (`rc=1`) and `run_probe` suppresses partial `stdout`.
- `make check` runs `shellcheck bin/sysmon.sh`.