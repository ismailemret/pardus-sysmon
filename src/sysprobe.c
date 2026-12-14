/*
 * sysprobe.c - Zero-dependency C99 system telemetry probe for Pardus Linux.
 * Reads /proc/stat, /proc/meminfo, /proc/loadavg, and statvfs().
 */

#define _POSIX_C_SOURCE 200809L

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char *argv[]) {
    if (argc > 1 && (strcmp(argv[1], "-h") == 0 || strcmp(argv[1], "--help") == 0)) {
        printf("Usage: %s [MOUNT_POINT]\n", argv[0]);
        return EXIT_SUCCESS;
    }

    const char *mount_path = (argc > 1 && argv[1][0] != '\0') ? argv[1] : "/";
    (void)mount_path;

    return EXIT_SUCCESS;
}
