# Asmvel build: every .s file is assembled with GNU as, then linked against SQLite and zlib.
AS      := as
CC      := gcc
SQLITE  ?= $(firstword $(wildcard /usr/lib/x86_64-linux-gnu/libsqlite3.so /usr/lib/x86_64-linux-gnu/libsqlite3.so.0 /usr/lib64/libsqlite3.so.0 /usr/lib/libsqlite3.so.0))
ZLIB    ?= $(firstword $(wildcard /usr/lib/x86_64-linux-gnu/libz.so /usr/lib/x86_64-linux-gnu/libz.so.1 /usr/lib64/libz.so.1 /usr/lib/libz.so.1))
ASFLAGS := -I framework --fatal-warnings
GO      ?= $(firstword $(wildcard .toolchain/go/bin/go) go)

VIEW_SRC := $(wildcard storage/framework/views/compiled_views.s)
SRCS := $(shell find framework app routes -name '*.s' | sort) $(VIEW_SRC)
OBJS := $(patsubst %.s,build/obj/%.o,$(SRCS))

.PHONY: all clean tls test
all: build/app

build/obj/%.o: %.s framework/asmvel.inc
	@mkdir -p $(dir $@)
	$(AS) $(ASFLAGS) $< -o $@

build/app: $(OBJS)
	$(CC) -no-pie -o $@ $(OBJS) $(SQLITE) $(ZLIB)

tls: build/asmvel-tls
build/asmvel-tls: $(wildcard tls/*.go) tls/go.mod
	cd tls && CGO_ENABLED=0 $(abspath $(GO)) build -trimpath -ldflags='-s -w' -o ../build/asmvel-tls .

test: build/app
	python3 tests/e2e.py

clean:
	rm -rf build
