TOP=rv32x_simulation
NSXC ?= $(or $(shell command -v nsxc 2>/dev/null),$(wildcard $(abspath ../../../build/nsxc)),nsxc)
NSX_INCLUDES := -I../core -I../integration -Iout/mmcspi/src
NSX_FLAGS := --reset-polarity active-low -DSIM $(NSX_INCLUDES)
CORE_NSX_SRCS := $(sort $(wildcard ../core/*.nsx) $(wildcard ../integration/*.nsx) $(wildcard ../simulation/*.nsx))
MMCSPI_ORIG_SRCS := $(sort $(wildcard ../integration/mmcspi/src/*.nsl))
NSX_HDRS := $(wildcard ../core/*.h ../core/*.inc ../integration/*.h ../integration/*.inc ../integration/mmcspi/src/*.h)
SVFILES := out/$(TOP).sv
RISCV_PREFIX ?= /tmp/bin/riscv32-unknown-elf-
AS=$(RISCV_PREFIX)as
LD=$(RISCV_PREFIX)ld
OBJCOPY=$(RISCV_PREFIX)objcopy
SIMOPT=
TRACE_FLAGS ?=
MMCSPI_PATCH := $(abspath ../scripts/nsx/patches/mmcspi-nsx.patch)

.PHONY: clean all obj_dir $(TOP) lint
.SUFFIXES: .nsx .nsl .sv

all: $(TOP)
lint: $(SVFILES)
	verilator --lint-only -sv -Wall -Wno-UNUSED -Wno-UNDRIVEN --Wno-DECLFILENAME --Wno-VARHIDDEN --top-module $(TOP) $(SVFILES)
	
run_riscv_tests: $(TOP) bootrom.hex
	PATH="/tmp/bin:$$PATH" make -C ../software/riscv-tests/isa XLEN=32 -j$$(nproc)
	./run_riscv_tests.py no_log
check: run_riscv_tests
out/$(TOP).sv: $(CORE_NSX_SRCS) $(MMCSPI_ORIG_SRCS) $(NSX_HDRS) bootrom.hex
	@rm -rf out/mmcspi && mkdir -p out/mmcspi
	@cp -a ../integration/mmcspi/src out/mmcspi/
	@if [ -f "$(MMCSPI_PATCH)" ] && patch --dry-run -N -s -p1 -d out/mmcspi < "$(MMCSPI_PATCH)" >/dev/null 2>&1; then \
		patch -N -s -p1 -d out/mmcspi < "$(MMCSPI_PATCH)"; \
	fi
	@for f in $(CORE_NSX_SRCS) out/mmcspi/src/*.nsl; do \
		"$(NSXC)" $(NSX_FLAGS) --check "$$f" || exit $$?; \
	done
	"$(NSXC)" $(NSX_FLAGS) --target sim --top $(TOP) --output $@ $(CORE_NSX_SRCS) out/mmcspi/src/*.nsl
obj_dir: $(TOP).cpp $(SVFILES)
	make -C elfloader libelfloader.a
	verilator --cc -sv -Wno-lint -Wno-UNOPTFLAT $(TRACE_FLAGS) $(SVFILES) --top-module $(TOP) --exe $(TOP).cpp -O3 --autoflush -LDFLAGS "-L../elfloader -lelfloader -lopcodes-multiarch -lbfd-multiarch -liberty -lz -ldl" -CFLAGS "-O2 -DFAST_SIM -DHTIF $(SIMOPT)"

$(TOP): $(TOP).cpp obj_dir $(SVFILES) bootrom.hex
	cd obj_dir && $(MAKE) -f V$(TOP).mk V$(TOP) OPT_FAST="-O3"
	cp obj_dir/V$(TOP) $(TOP)
$(TOP)_test:
	make $(TOP) SIMOPT="-DHTIF" -B

bootrom.hex:
	PATH="/tmp/bin:$$PATH" make -C bootrom RISCV_PREFIX=$(RISCV_PREFIX) -B
	cp bootrom/bootrom.hex ./
clean:
	@rm -rf out 
	@rm -rf $(TOP).v $(TOP).sv
	@rm -rf obj_dir $(TOP) $(TOP).vcd
	@rm -rf failed
	@rm -rf bootrom.hex
	@rm -rf logs
	make clean -C elfloader 
	make clean -C bootrom
