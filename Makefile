# Asmvel framework & native CLI build (100% x86-64 assembly — zero Go).
AS           := as
CC           := gcc
ASFLAGS      := -I tools/artisan --fatal-warnings
ARTISAN_SRCS := $(sort $(wildcard tools/artisan/*.s))
ARTISAN_OBJS := $(patsubst tools/artisan/%.s,build/artisan/%.o,$(ARTISAN_SRCS))

.PHONY: all artisan demo chirper realistic http-arena test clean

all: artisan demo

artisan: $(ARTISAN_OBJS)
	$(CC) -no-pie -o artisan $(ARTISAN_OBJS)

build/artisan/%.o: tools/artisan/%.s tools/artisan/common.inc
	@mkdir -p build/artisan
	$(AS) $(ASFLAGS) $< -o $@

demo: artisan
	cd examples/demo && ../../artisan build

chirper: artisan
	cd benchmarks/chirper && ../../artisan build

realistic: artisan
	cd benchmarks/realistic && ../../artisan build

http-arena: artisan
	cd benchmarks/http-arena && ../../artisan build

test: artisan
	cd examples/demo && ../../artisan test

clean:
	rm -rf build artisan examples/demo/build benchmarks/chirper/build benchmarks/realistic/build benchmarks/http-arena/build
