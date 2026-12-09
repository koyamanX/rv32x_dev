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

VPATH		= $(SRCDIR)
WORKDIR		= synth
DESIGN		= rv32x
BOARD		?= DE10_lite
NSXC		?= $(or $(shell command -v nsxc 2>/dev/null),$(wildcard $(abspath $(SRCDIR)/../../../build/nsxc)),nsxc)
NSXFLAGS	= --reset-polarity active-low --target synth -I$(SRCDIR)/../core \
-I$(SRCDIR)/../integration \
-Immcspi/src \
-I$(SRCDIR) \
-I$(SRCDIR)/bram \
-I$(SRCDIR)/pll \
-I$(SRCDIR)/SDRAM_Controler \
-DCV -D$(BOARD) -DCPU_FREQ=$(CPU_FREQ) -DPLL_DIV=$(PLL_DIV) -DPLL_MUL=$(PLL_MUL) -D$(RAM)
MKPROJ		= $(SRCDIR)/mkproj-$(BOARD).tcl
Q2SH		= $(QUARTUS_DIR)quartus_sh$(EXTENSION)
Q2PGM		= $(QUARTUS_DIR)quartus_pgm$(EXTENSION)
Q2CDB		= $(QUARTUS_DIR)quartus_cdb$(EXTENSION)
Q2ASM		= $(QUARTUS_DIR)quartus_asm$(EXTENSION)
CABLE		= "USB-Blaster [USB-0]"
PMODE		= JTAG
MMCSPI_PATCH := $(abspath $(SRCDIR)/../scripts/nsx/patches/mmcspi-nsx.patch)
ifeq ($(RAM),SDRAM)
RAM_SRCS := $(SRCDIR)/top_sdram.nsx $(wildcard $(SRCDIR)/SDRAM_Controler/*.nsx) $(wildcard $(SRCDIR)/SDRAM_Controler/*.nsl)
BRAM_SVS := bootrom_bram.sv
else
RAM_SRCS := $(SRCDIR)/top_bram.nsx
BRAM_SVS := bootrom_bram.sv mainmem.sv
endif
MMCSPI_ORIG_SRCS := $(sort $(wildcard $(SRCDIR)/../integration/mmcspi/src/*.nsl))
SOC_NSX_SRCS := $(sort $(wildcard $(SRCDIR)/../core/*.nsx) \
 $(wildcard $(SRCDIR)/../integration/*.nsx) \
 $(SRCDIR)/pll/pll.nsx \
 $(RAM_SRCS) \
 $(SRCDIR)/top.nsx)
SOC_HDRS := $(wildcard $(SRCDIR)/../core/*.h $(SRCDIR)/../core/*.inc \
 $(SRCDIR)/../integration/*.h $(SRCDIR)/../integration/*.inc \
 $(SRCDIR)/../integration/mmcspi/src/*.h \
 $(SRCDIR)/*.h $(SRCDIR)/bram/*.h $(SRCDIR)/pll/*.h)
SVFILES := $(DESIGN).sv $(BRAM_SVS)
HEXS := bootrom.hex
LIBS		= 
RESULT		= result.txt
TARGET	= mifSrc/test
_TARGET = $(SRCDIR)/$(TARGET)
TEST = $(filter-out %.hex,$(wildcard $(SRCDIR)/tests/*))
TEST2 = $(filter-out %.hex, $(wildcard $(SRCDIR)/bram/*.nsx))
TOP = top
SDC = $(DESIGN).sdc
STP = $(DESIGN).stp
SERIAL_CABLE_LEVEL = TTL
ifeq ($(BOARD),DE0_CV)
	DEVICE_FAMILY = "Cyclone V"
else ifeq ($(BOARD),DE10_lite)
	DEVICE_FAMILY = "MAX 10"
endif
_DEVICE_FAMILY=$(subst ",\",$(DEVICE_FAMILY))
PLL_INFREQ=50000000
PLL_DIV=5
PLL_MUL=4
CPU_FREQ=$(shell echo "scale=1; $(PLL_INFREQ) / $(PLL_DIV) * $(PLL_MUL)" | bc | awk -F"." '{print $$1}')	#40.0MHz
RAM ?= SDRAM
########

all:
	-@if [ ! -d $(WORKDIR) ]; then \
		echo mkdir $(WORKDIR); \
		mkdir $(WORKDIR); \
	else \
		rm -f $(WORKDIR)/$(DESIGN).sv $(WORKDIR)/bootrom_bram.sv $(WORKDIR)/mainmem.sv; \
	fi
	sed -i -e "s/NUM_PARALLEL_PROCESSORS.*/NUM_PARALLEL_PROCESSORS $(shell nproc)/g" $(MKPROJ)
	sed -i -e "s/IO_STANDARD.*RXD/IO_STANDARD \"3.3-V LV$(SERIAL_CABLE_LEVEL)\" -to RXD/g" $(MKPROJ)
	sed -i -e "s/IO_STANDARD.*TXD/IO_STANDARD \"3.3-V LV$(SERIAL_CABLE_LEVEL)\" -to TXD/g" $(MKPROJ)
	( cd $(WORKDIR); make -f ../Makefile SRCDIR=.. compile )

########

.SUFFIXES: .sv .nsx .nsl
.PHONY: riscv_tests test test2 mifs sdc pll synth_sv

ifeq ($(SRCDIR),.)
synth_sv:
	@mkdir -p $(WORKDIR)
	$(MAKE) -C $(WORKDIR) -f ../Makefile SRCDIR=.. RAM=$(RAM) BOARD=$(BOARD) synth_sv
else
synth_sv: $(SVFILES)
endif

$(DESIGN).sv: $(SOC_NSX_SRCS) $(MMCSPI_ORIG_SRCS) $(SOC_HDRS)
	@rm -rf mmcspi && mkdir -p mmcspi
	@cp -a "$(SRCDIR)/../integration/mmcspi/src" mmcspi/
	@if [ -f "$(MMCSPI_PATCH)" ] && patch --dry-run -N -s -p1 -d mmcspi < "$(MMCSPI_PATCH)" >/dev/null 2>&1; then \
		patch -N -s -p1 -d mmcspi < "$(MMCSPI_PATCH)"; \
	fi
	"$(NSXC)" $(NSXFLAGS) --top $(TOP) --output $@ $(SOC_NSX_SRCS) mmcspi/src/*.nsl

bootrom_bram.sv: $(SRCDIR)/bram/bootrom_bram.nsx $(SRCDIR)/bram/bootrom_bram.h
	sed -e "s/intended_device_family = .*/intended_device_family = $(_DEVICE_FAMILY),/g" $< > bootrom_bram.sed.nsx
	"$(NSXC)" $(NSXFLAGS) bootrom_bram.sed.nsx --output $@
	rm -f bootrom_bram.sed.nsx

mainmem.sv: $(SRCDIR)/bram/mainmem.nsx $(SRCDIR)/bram/mainmem.h
	sed -e "s/intended_device_family = .*/intended_device_family = $(_DEVICE_FAMILY),/g" $< > mainmem.sed.nsx
	"$(NSXC)" $(NSXFLAGS) mainmem.sed.nsx --output $@
	rm -f mainmem.sed.nsx
	
mifs:
	$(SRCDIR)/mifGen.sh $(SRCDIR) $(_TARGET)
#	ls *.mif | xargs -t -i mv {} $(SRCDIR)/synth/

update_mifs: mifs	#update main memory mifs without recompile
	cd $(WORKDIR); make -f ../Makefile _update_mifs

_update_mifs:
	$(Q2CDB) $(DESIGN) -c $(DESIGN) --update_mif
	$(Q2ASM) --read_settings_files=off --write_settings_files=off $(DESIGN) -c $(DESIGN)

sdc:
	cp $(SRCDIR)/$(SDC) .

# pll: 
# 	$(SRCDIR)/SDRAM_Controler/PLLgen.sh
# 	cp pll/pll.v ./
	
riscv-tests:
	make -C $(SRCDIR)/../software/riscv-tests/isa XLEN=32
	if [ ! -d $(SRCDIR)/tests ]; then \
		mkdir $(SRCDIR)/tests; \
	fi
	find $(SRCDIR)/../software/riscv-tests/isa -maxdepth 1 -perm -111 -type f | xargs -i cp -p {} $(SRCDIR)/tests
	ls $(TEST) | xargs -t -i riscv32-unknown-elf-objcopy -O verilog {} {}.hex

test:
	echo $(Q2SH)

test2:
	@echo $(CPU_FREQ)

$(DESIGN).qsf: $(SVFILES) $(LIBS)
	$(Q2SH) -t $(MKPROJ) -project $(DESIGN) $^

$(DESIGN).sof: $(DESIGN).qsf
	$(Q2SH) --flow compile $(DESIGN)

########

compile: sdc mifs $(DESIGN).sof	#.sofでPL作成、.qsfでquartusのGUI形式生成のみできる
#	@echo "**** $(DESIGN).fit.summary" | tee -a $(RESULT)
#	@cat $(DESIGN).fit.summary" | tee -a $(RESULT)
#	@echo "**** $(DESIGN).tan.rpt" | tee -a $(RESULT)
#	@grep "Info: Fmax" $(DESIGN).tan.rpt | tee -a $(RESULT)

download: config-n

config: all
	$(Q2PGM) -c $(CABLE) -m $(PMODE) -o "p;$(WORKDIR)/$(DESIGN).sof"
config-n: # without re-compile
	$(Q2PGM) -c $(CABLE) -m $(PMODE) -o "p;$(WORKDIR)/$(DESIGN).sof"

clean:
	rm -rf $(WORKDIR)

########

#$(DESIGN).sv	: top.nsx
