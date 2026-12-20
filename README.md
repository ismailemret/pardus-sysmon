# pardus-sysmon

C-assisted system telemetry and monitoring tool for **Pardus 25.2 XFCE**, developed for **BLM0365 Linux Tools and Shell Programming** (Module 3.8 — *C-Assisted System Information Tool*, 2026-2027 Fall).

- **Author:** İsmail Emre Taşbilek (Bursa Technical University, Computer Engineering)
- **Repository:** https://github.com/ismailemret/pardus-sysmon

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

`src/sysprobe.c` compiles with zero external dependencies via `Makefile` and emits `KEY=VALUE` telemetry:
`CPU_USAGE_PCT`, `MEM_TOTAL_MB`, `MEM_USED_MB`, `MEM_AVAIL_MB`, `MEM_USAGE_PCT`, `SWAP_TOTAL_MB`, `SWAP_USED_MB`, `SWAP_USAGE_PCT`, `LOAD_1M`, `LOAD_5M`, `LOAD_15M`, `PROCS_RUNNING`, `PROCS_TOTAL`, `DISK_MOUNT`, `DISK_TOTAL_GB`, `DISK_USED_GB`, `DISK_AVAIL_GB`, `DISK_USAGE_PCT`.

## Mandatory Requirements Matrix (BLM0365 Section 4)

| # | Requirement | Implementation | File & Line(s) |
|---|---|---|---|
| 1 | Three execution modes (CLI, TUI, GUI) | Shared core functions invoked by `--cli`, `--tui` (`whiptail`), and `--gui` (`yad` / `zenity`) | `bin/sysmon.sh:312-388` (`run_cli`), `436-496` (`run_tui`), `591-649` (`run_gui`), `651-687` (`main`) |
| 2 | Cron scheduling | Idempotent `# pardus-sysmon-managed` add/remove/status via `crontab` | `bin/sysmon.sh:16`, `224-233` (`cron_status`), `235-266` (`cron_add`), `268-284` (`cron_remove`) |
| 3 | Dated logging (`>>`, `2>>`) | Timestamped stdout/stderr to `logs/sysmon.log` and `logs/sysmon-error.log` | `bin/sysmon.sh:40-45` (`log_info`), `47-53` (`log_error`), `87`, `260`, `277-278`, `553` |
| 4 | Functions (min. 3) | 30 modular functions covering config, probing, parsing, reporting, cron, and UI frontends | `bin/sysmon.sh:36-687` |
| 5 | Conditionals & loops (`if`, `case`, `for`/`while`) | `if` checks throughout; `case` dispatch; `for` threshold loop; `while` arg/menu loops | `bin/sysmon.sh:152-157` (`for`), `317-354` (`while`/`case`), `363-368`, `400-433`, `442-495`, `561-588`, `600-648`, `661-686` |
| 6 | Bash array | Pending — replace inline word list in `collect_metrics()` with a Bash array before final submission | `bin/sysmon.sh:152-157` |
| 7 | Pipe chain (min. 3 commands) | `grep -E \| sed -E \| awk` (and 4-stage `printf \| grep \| sed \| awk`) | `bin/sysmon.sh:61-63` (`read_config_value`), `101-104` (`extract_metric`), `191-193` (`extract_warnings`) |
| 8 | Regular expression (`grep`/`sed`/`awk`) | ERE config/metric/warning extraction, numeric validation in `awk`, Bash `=~` checks | `bin/sysmon.sh:61-62`, `75`, `102-104`, `111`, `191-192`, `238`, `332` |
| 9 | External configuration | Loads mount point, warning thresholds, and log tail size from `config/sysmon.conf` | `config/sysmon.conf:1-10`, `bin/sysmon.sh:11`, `55-78` (`read_config_value`, `load_config`) |
| 10 | Error handling | `set -euo pipefail`, exit-code checks, missing binary/GUI/display checks, invalid input handling, `strerror(errno)` reporting | `bin/sysmon.sh:5`, `57`, `75-77`, `83-94`, `238-245`, `320-323`, `341-344`, `352`, `438-441`, `498-516`, `593-596`, `670-673`; `src/sysprobe.c:29-38`, `47-50`, `85-88`, `108-111`, `130-133`, `138-141`, `152-155`, `179-190` |

### Module 3.8 Artifacts

- **C99 probe & build:** `src/sysprobe.c:1-192` (`/proc/stat` 200 ms delta, `/proc/meminfo`, `/proc/loadavg`, `statvfs()`), `Makefile:1-20`
- **Line-ending & ignore rules:** `.gitattributes`, `.gitignore`

## Configuration (`config/sysmon.conf`)

```ini
TARGET_MOUNT=/
CPU_WARN_PCT=80.0
MEM_WARN_PCT=80.0
SWAP_WARN_PCT=70.0
DISK_WARN_PCT=85.0
LOAD_1M_WARN=2.0
LOG_TAIL_LINES=25
```

Thresholds trigger `WARN` status when `metric >= threshold`. Reports are saved under `reports/sysmon_YYYYMMDD_HHMMSS.txt`.

## Dependencies (Pardus 25.2 XFCE)

```bash
sudo apt update && sudo apt install -y build-essential git zenity yad whiptail shellcheck
```

## Installation, Build & Static Check

```bash
git clone [https://github.com/ismailemret/pardus-sysmon.git](https://github.com/ismailemret/pardus-sysmon.git)
cd pardus-sysmon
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

`--check` exits with code `2` when any monitored metric triggers `WARN`.

## Verification Summary

- Tested on Pardus 25.2 XFCE (~4 GB RAM VM, `/` on `/dev/sda1`, `23.13 GiB` reported by `statvfs`).
- Error path verified: `./build/sysprobe /nonexistent` logs `ENOENT` to `stderr` (`rc=1`) and `run_probe` suppresses partial `stdout`.
- `make check` runs `shellcheck bin/sysmon.sh`.
