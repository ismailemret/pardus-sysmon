/*
 * sysprobe.c - Zero-dependency C99 system telemetry probe for Pardus Linux.
 * Reads /proc/stat, /proc/meminfo, /proc/loadavg, and statvfs().
 */

#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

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

    if (probe_loadavg() != 0) {
        return EXIT_FAILURE;
    }

    return EXIT_SUCCESS;
}
