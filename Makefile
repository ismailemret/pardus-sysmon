CC      := gcc
CFLAGS  := -std=c99 -Wall -Wextra -Werror -pedantic -O2 -D_POSIX_C_SOURCE=200809L
SRC_DIR := src
BIN_DIR := build
TARGET  := $(BIN_DIR)/sysprobe
SRC     := $(SRC_DIR)/sysprobe.c

.PHONY: all clean check

all: $(TARGET)

$(TARGET): $(SRC)
	@mkdir -p $(BIN_DIR)
	$(CC) $(CFLAGS) $(SRC) -o $(TARGET)

check:
	shellcheck bin/sysmon.sh

clean:
	rm -rf $(BIN_DIR)