# Asmvel framework & native CLI build (100% x86-64 assembly — zero Go).
AS      := as
CC      := gcc
ASFLAGS := --fatal-warnings

.PHONY: all artisan demo chirper test clean

all: artisan demo

artisan: build/artisan.o
	$(CC) -no-pie -o artisan build/artisan.o

build/artisan.o: tools/artisan.s
	@mkdir -p build
	$(AS) $(ASFLAGS) tools/artisan.s -o $@

demo: artisan
	cd examples/demo && ../../artisan build

chirper: artisan
	cd benchmarks/chirper && ../../artisan build

test: artisan
	cd examples/demo && ../../artisan test

clean:
	rm -rf build artisan examples/demo/build benchmarks/chirper/build
