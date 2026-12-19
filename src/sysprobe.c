/*
 * sysprobe.c - Zero-dependency C99 system telemetry probe for Pardus Linux.
 * Reads /proc/stat, /proc/meminfo, /proc/loadavg, and statvfs().
 */

#ifndef _POSIX_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#endif

#include <errno.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/statvfs.h>
#include <time.h>

#define CPU_SAMPLE_MS 200L
#define LINE_BUF_SIZE 256

typedef struct {
    uint64_t total;
    uint64_t idle;
} cpu_sample_t;

static int read_cpu_sample(cpu_sample_t *out) {
    FILE *fp = fopen("/proc/stat", "r");
    if (!fp) {
        fprintf(stderr, "sysprobe: fopen(/proc/stat): %s\n", strerror(errno));
        return -1;
    }
    char line[LINE_BUF_SIZE];
    if (!fgets(line, sizeof(line), fp)) {
        fclose(fp);
        fprintf(stderr, "sysprobe: failed to read /proc/stat\n");
        return -1;
    }
    fclose(fp);
    uint64_t user = 0, nice = 0, system = 0, idle = 0;
    uint64_t iowait = 0, irq = 0, softirq = 0, steal = 0;
    int parsed = sscanf(line,
                        "cpu %" SCNu64 " %" SCNu64 " %" SCNu64 " %" SCNu64
                        " %" SCNu64 " %" SCNu64 " %" SCNu64 " %" SCNu64,
                        &user, &nice, &system, &idle,
                        &iowait, &irq, &softirq, &steal);
    if (parsed < 4) {
        fprintf(stderr, "sysprobe: unexpected /proc/stat format\n");
        return -1;
    }
    uint64_t idle_all = idle + iowait;
    uint64_t non_idle = user + nice + system + irq + softirq + steal;
    out->idle = idle_all;
    out->total = idle_all + non_idle;
    return 0;
}

static int probe_cpu(void) {
    cpu_sample_t s1, s2;
    if (read_cpu_sample(&s1) != 0) {
        return -1;
    }
    struct timespec ts = {
        .tv_sec = 0,
        .tv_nsec = CPU_SAMPLE_MS * 1000000L
    };
    while (nanosleep(&ts, &ts) == -1 && errno == EINTR) {
        /* Resume sleep if interrupted by a signal */
    }
    if (read_cpu_sample(&s2) != 0) {
        return -1;
    }
    uint64_t d_total = (s2.total >= s1.total) ? (s2.total - s1.total) : 0U;
    uint64_t d_idle  = (s2.idle  >= s1.idle)  ? (s2.idle  - s1.idle)  : 0U;
    uint64_t d_busy  = (d_total >= d_idle)    ? (d_total - d_idle)    : 0U;
    double usage_pct = (d_total > 0U)
                           ? ((double)d_busy / (double)d_total) * 100.0
                           : 0.0;
    printf("CPU_USAGE_PCT=%.2f\n", usage_pct);
    return 0;
}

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
    uint64_t mem_used_kb = (mem_total_kb >= mem_avail_kb) ? (mem_total_kb - mem_avail_kb) : 0U;
    uint64_t swap_used_kb = (swap_total_kb >= swap_free_kb) ? (swap_total_kb - swap_free_kb) : 0U;
    double mem_used_pct = ((double)mem_used_kb / (double)mem_total_kb) * 100.0;
    double swap_used_pct = (swap_total_kb > 0U)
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

static int probe_disk(const char *mount_path) {
    struct statvfs st;
    if (statvfs(mount_path, &st) != 0) {
        fprintf(stderr, "sysprobe: statvfs(%s): %s\n", mount_path, strerror(errno));
        return -1;
    }
    uint64_t block_size = (st.f_frsize > 0UL) ? (uint64_t)st.f_frsize : (uint64_t)st.f_bsize;
    uint64_t total_bytes = (uint64_t)st.f_blocks * block_size;
    uint64_t free_bytes  = (uint64_t)st.f_bfree  * block_size;
    uint64_t avail_bytes = (uint64_t)st.f_bavail * block_size;
    uint64_t used_bytes  = (total_bytes >= free_bytes) ? (total_bytes - free_bytes) : 0U;
    double used_pct = (total_bytes > 0U)
                          ? ((double)used_bytes / (double)total_bytes) * 100.0
                          : 0.0;
    const double gb_div = 1024.0 * 1024.0 * 1024.0;
    printf("DISK_MOUNT=%s\n", mount_path);
    printf("DISK_TOTAL_GB=%.2f\n", (double)total_bytes / gb_div);
    printf("DISK_USED_GB=%.2f\n", (double)used_bytes / gb_div);
    printf("DISK_AVAIL_GB=%.2f\n", (double)avail_bytes / gb_div);
    printf("DISK_USAGE_PCT=%.2f\n", used_pct);
    return 0;
}

int main(int argc, char *argv[]) {
    if (argc > 1 && (strcmp(argv[1], "-h") == 0 || strcmp(argv[1], "--help") == 0)) {
        printf("Usage: %s [MOUNT_POINT]\n", argv[0]);
        return EXIT_SUCCESS;
    }
    const char *mount_path = (argc > 1 && argv[1][0] != '\0') ? argv[1] : "/";
    if (probe_cpu() != 0) {
        return EXIT_FAILURE;
    }
    if (probe_memory() != 0) {
        return EXIT_FAILURE;
    }
    if (probe_loadavg() != 0) {
        return EXIT_FAILURE;
    }
    if (probe_disk(mount_path) != 0) {
        return EXIT_FAILURE;
    }
    return EXIT_SUCCESS;
}
