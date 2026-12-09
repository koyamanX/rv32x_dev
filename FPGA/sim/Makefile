################################################################################
# Makefile : sof file generation using Quartus II
# Usage:
#		make compile for synthesis all files
#       make download for download .sof file to FPGA board
################################################################################
# 2011-09-12,13 Initial version by Y.Okuyama (based on PICO's makefile)
# 2012-10-08    CABLE is modified for linux environment
# 2013-07-09    Modified for DE0/windows environment
################################################################################

SRCDIR ?= .

NSXC		?= $(or $(shell command -v nsxc 2>/dev/null),$(wildcard $(abspath $(SRCDIR)/../../../../build/nsxc)),nsxc)
NSXFLAGS	= --reset-polarity active-low --target sim -I$(SRCDIR) \
-I$(SRCDIR)/../../core \
-I$(SRCDIR)/../../integration \
-Iout/mmcspi/src \
-I$(SRCDIR)/../SDRAM_Controler
MMCSPI_PATCH := $(abspath $(SRCDIR)/../../scripts/nsx/patches/mmcspi-nsx.patch)
MMCSPI_ORIG_SRCS := $(sort $(wildcard $(SRCDIR)/../../integration/mmcspi/src/*.nsl))
NSX_SRCS := $(sort $(wildcard $(SRCDIR)/../../core/*.nsx) \
 $(wildcard $(SRCDIR)/../../integration/*.nsx) \
 $(wildcard $(SRCDIR)/*.nsx) \
 $(wildcard $(SRCDIR)/../SDRAM_Controler/*.nsx) \
 $(wildcard $(SRCDIR)/../SDRAM_Controler/*.nsl))
SIMTOP = topsd_sim
SIMSVFILE = out/$(SIMTOP).sv
TESTBENCH=rv32x_simulation

########

all: sim

########

.SUFFIXES: .sv .nsx .nsl
.PHONY: test sim clean


sim: $(SIMSVFILE)
	cp $(SRCDIR)/sdr.v out/
	verilator -Wno-UNSIGNED -Wno-STMTDLY -Wno-TIMESCALEMOD -Wno-REALCVT -Wno-INFINITELOOP -Wno-IMPLICIT -Wno-WIDTH -cc -sv --trace --trace-underscore $(SIMSVFILE) out/sdr.v -Isimulation --top-module $(SIMTOP) -exe $(TESTBENCH).cpp -O3
	make -C $(SRCDIR)/obj_dir/ -f V$(SIMTOP).mk
	cp $(SRCDIR)/obj_dir/V$(SIMTOP) $(SRCDIR)/rv32x_simulation
	make -C ../program BOOTROM=bootloader.c -B BROPT="-DBINSIZE=18340"
	cp ../program/bootrom.hex .

out/$(SIMTOP).sv: $(NSX_SRCS) $(MMCSPI_ORIG_SRCS)
	@rm -rf out/mmcspi && mkdir -p out/mmcspi
	@cp -a "$(SRCDIR)/../../integration/mmcspi/src" out/mmcspi/
	@if [ -f "$(MMCSPI_PATCH)" ] && patch --dry-run -N -s -p1 -d out/mmcspi < "$(MMCSPI_PATCH)" >/dev/null 2>&1; then \
		patch -N -s -p1 -d out/mmcspi < "$(MMCSPI_PATCH)"; \
	fi
	"$(NSXC)" $(NSXFLAGS) --top $(SIMTOP) --output $@ $(NSX_SRCS) out/mmcspi/src/*.nsl
	
test:
	@echo $(NSX_SRCS)

clean:
	@rm -rf out/ obj_dir/