# Asmvel framework & native CLI build (100% pure assembly across all targets).
AS           := as
CC           := gcc
ASFLAGS      := -I tools/anvil --fatal-warnings
ANVIL_SRCS := $(sort $(wildcard tools/anvil/*.s))
ANVIL_OBJS := $(patsubst tools/anvil/%.s,build/anvil/%.o,$(ANVIL_SRCS))

.PHONY: all anvil demo chirper realistic http-arena test test-specs test-fuzz test-abi clean

all: anvil demo

anvil: $(ANVIL_OBJS)
	$(CC) -no-pie -Wl,--gc-sections -Wl,--as-needed -Wl,--build-id=none -Wl,-z,noseparate-code -Wl,-s -o anvil $(ANVIL_OBJS)

build/anvil/%.o: tools/anvil/%.s tools/anvil/common.inc
	@mkdir -p build/anvil
	$(AS) $(ASFLAGS) $< -o $@

demo: anvil
	cd examples/demo && ../../anvil build

chirper: anvil
	cd benchmarks/chirper && ../../anvil build

realistic: anvil
	cd benchmarks/realistic && ../../anvil build

http-arena: anvil
	cd benchmarks/http-arena && ../../anvil build

test: anvil
	cd examples/demo && ../../anvil test

test-specs: anvil demo http-arena
	./tests/specs/run_specs.sh

test-fuzz: demo
	python3 ./tests/specs/fuzz_http.py

test-abi:
	python3 ./tests/specs/check_abi_v1.py

clean:
	rm -rf build anvil examples/demo/build benchmarks/chirper/build benchmarks/realistic/build benchmarks/http-arena/build
