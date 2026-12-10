#include <stdio.h>
#include <string.h>

#define SYSPROBE_VERSION "0.1.0"

static void print_usage(const char *prog) {
    fprintf(stderr, "Usage: %s [--version | --help]\n", prog);
}

int main(int argc, char *argv[]) {
    if (argc > 1) {
        if (strcmp(argv[1], "--version") == 0) {
            printf("sysprobe %s\n", SYSPROBE_VERSION);
            return 0;
        }
        if (strcmp(argv[1], "--help") == 0) {
            print_usage(argv[0]);
            return 0;
        }
        fprintf(stderr, "Error: unknown option '%s'\n", argv[1]);
        print_usage(argv[0]);
        return 1;
    }

    /* Placeholder output until /proc and statvfs readers are implemented */
    printf("STATUS=READY\n");
    return 0;
}