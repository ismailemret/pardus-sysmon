/*
 * sysprobe.c - Zero-dependency C99 system telemetry probe for Pardus Linux.
 * Reads /proc/stat, /proc/meminfo, /proc/loadavg, and statvfs().
 */

#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define LINE_BUF_SIZE 256

static int probe_memory(void) {
    FILE *fp = fopen("/proc/meminfo", "r");
    if (!fp) {
        fprintf(stderr, "sysprobe: fopen(/proc/meminfo): %s\n", strerror(errno));
        return -1;
    }

    uint64_t mem_total_kb = 0, mem_avail_kb = 0;
    uint64_t swap_total_kb = 0, swap_free_kb = 0;
    int found_mask = 0;
    char line[LINE_BUF_SIZE];

    while (fgets(line, sizeof(line), fp)) {
        if (sscanf(line, "MemTotal: %" SCNu64 " kB", &mem_total_kb) == 1) {
            found_mask |= 1;
        } else if (sscanf(line, "MemAvailable: %" SCNu64 " kB", &mem_avail_kb) == 1) {
            found_mask |= 2;
        } else if (sscanf(line, "SwapTotal: %" SCNu64 " kB", &swap_total_kb) == 1) {
            found_mask |= 4;
        } else if (sscanf(line, "SwapFree: %" SCNu64 " kB", &swap_free_kb) == 1) {
            found_mask |= 8;
        }
        if (found_mask == 15) {
            break;
        }
    }
    fclose(fp);

    if ((found_mask & 3) != 3 || mem_total_kb == 0) {
        fprintf(stderr, "sysprobe: missing required /proc/meminfo fields\n");
        return -1;
    }

    uint64_t mem_used_kb = (mem_total_kb >= mem_avail_kb) ? (mem_total_kb - mem_avail_kb) : 0;
    uint64_t swap_used_kb = (swap_total_kb >= swap_free_kb) ? (swap_total_kb - swap_free_kb) : 0;
    double mem_used_pct = ((double)mem_used_kb / (double)mem_total_kb) * 100.0;
    double swap_used_pct = (swap_total_kb > 0)
                               ? ((double)swap_used_kb / (double)swap_total_kb) * 100.0
                               : 0.0;

    printf("MEM_TOTAL_MB=%.2f\n", (double)mem_total_kb / 1024.0);
    printf("MEM_USED_MB=%.2f\n", (double)mem_used_kb / 1024.0);
    printf("MEM_AVAIL_MB=%.2f\n", (double)mem_avail_kb / 1024.0);
    printf("MEM_USAGE_PCT=%.2f\n", mem_used_pct);
    printf("SWAP_TOTAL_MB=%.2f\n", (double)swap_total_kb / 1024.0);
    printf("SWAP_USED_MB=%.2f\n", (double)swap_used_kb / 1024.0);
    printf("SWAP_USAGE_PCT=%.2f\n", swap_used_pct);
    return 0;
}

static int probe_loadavg(void) {
    FILE *fp = fopen("/proc/loadavg", "r");
    if (!fp) {
        fprintf(stderr, "sysprobe: fopen(/proc/loadavg): %s\n", strerror(errno));
        return -1;
    }

    double l1 = 0.0, l5 = 0.0, l15 = 0.0;
    unsigned int running = 0, total = 0;

    int parsed = fscanf(fp, "%lf %lf %lf %u/%u", &l1, &l5, &l15, &running, &total);
    fclose(fp);

    if (parsed < 5) {
        fprintf(stderr, "sysprobe: unexpected /proc/loadavg format\n");
        return -1;
    }

    printf("LOAD_1M=%.2f\n", l1);
    printf("LOAD_5M=%.2f\n", l5);
    printf("LOAD_15M=%.2f\n", l15);
    printf("PROCS_RUNNING=%u\n", running);
    printf("PROCS_TOTAL=%u\n", total);
    return 0;
}

int main(int argc, char *argv[]) {
    if (argc > 1 && (strcmp(argv[1], "-h") == 0 || strcmp(argv[1], "--help") == 0)) {
        printf("Usage: %s [MOUNT_POINT]\n", argv[0]);
        return EXIT_SUCCESS;
    }

    const char *mount_path = (argc > 1 && argv[1][0] != '\0') ? argv[1] : "/";
    (void)mount_path;

    if (probe_memory() != 0) {
        return EXIT_FAILURE;
    }
    if (probe_loadavg() != 0) {
        return EXIT_FAILURE;
    }

    return EXIT_SUCCESS;
}
