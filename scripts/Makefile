# Open-source RTL compile & simulation flow for the MIPS core.
#
# Supports two free VHDL toolchains:
#   nvc  - https://www.nickg.me.uk/nvc/   (default)
#   ghdl - https://ghdl.github.io/ghdl/
#
# Usage (from the repo root):  make -C scripts <target> [VAR=value ...]
#   make -C scripts setup              check prerequisites (setup_tools.sh)
#   make -C scripts compile            analyse all sources (syntax/semantic check)
#   make -C scripts elab               elaborate the top level
#   make -C scripts sim                run the simulation
#   make -C scripts sim WAVES=1        ... and dump waveforms
#   make -C scripts waves              open the waveform in Surfer / GTKWave
#   make -C scripts clean              remove all generated files and logs
#
# Outputs:
#   comp/<SIM>/work/          compiled libraries
#   comp/<SIM>/logs/          compile.log, elab.log
#   sim/<SIM>/                run directory, SRAM_SP_WRAPPER.mif copy, waveform
#   sim/<SIM>/logs/           sim.log
#
# Variables:
#   SIM        nvc | ghdl                      (default: nvc)
#   TOP        top-level entity                (default: TB)
#   STD        93 | 08  VHDL revision           (default: 93, matching Vivado)
#   STOP_TIME  simulation length               (default: 10us; the TB never stops itself)
#   WAVES      1 to dump waveforms             (default: 0)
#   MIF        memory image, one binary word per line
#                                              (default: mem/SRAM_SP_WRAPPER.mif)

SHELL       := /bin/bash
# .SHELLFLAGS needs GNU Make >= 3.82 (macOS ships 3.81), so recipes that pipe
# through tee also run 'set -o pipefail' themselves.
.SHELLFLAGS := -o pipefail -c

SIM       ?= nvc
TOP       ?= TB
STD       ?= 93
STOP_TIME ?= 10us
WAVES     ?= 0

SCRIPTS   := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
ROOT      := $(abspath $(SCRIPTS)/..)
FILELIST  := $(SCRIPTS)/sources.f
MIF       ?= $(ROOT)/mem/SRAM_SP_WRAPPER.mif

COMP_OUT  := $(ROOT)/comp/$(SIM)
COMP_LOGS := $(COMP_OUT)/logs
WORK      := $(COMP_OUT)/work
SIM_OUT   := $(ROOT)/sim/$(SIM)
SIM_LOGS  := $(SIM_OUT)/logs

SOURCES   := $(addprefix $(ROOT)/,$(shell sed -e 's/\#.*//' $(FILELIST)))
TOP_LC    := $(shell echo $(TOP) | tr A-Z a-z)
IS_2008   := $(filter 08 2008,$(STD))

# ---------------------------------------------------------------- nvc ----
ifeq ($(SIM),nvc)
  NVC         := nvc --std=$(if $(IS_2008),2008,1993) --work=work:$(WORK)
  ANALYSE     = $(NVC) -a --relaxed $(SOURCES)
  ELABORATE   = $(NVC) -e $(TOP)
  MKWORK      :=
  WAVE_FILE   := $(SIM_OUT)/$(TOP_LC).fst
  RUN         = $(NVC) -r $(TOP) --stop-time=$(STOP_TIME) \
                $(if $(filter 1,$(WAVES)),--wave=$(WAVE_FILE))
# --------------------------------------------------------------- ghdl ----
else ifeq ($(SIM),ghdl)
  GHDL_FLAGS  := --std=$(if $(IS_2008),08,93c) -fsynopsys --workdir=$(WORK)
  ANALYSE     = ghdl -a $(GHDL_FLAGS) $(SOURCES)
  ELABORATE   = ghdl -e $(GHDL_FLAGS) $(TOP)
  MKWORK      := $(WORK)
  WAVE_FILE   := $(SIM_OUT)/$(TOP_LC).ghw
  RUN         = ghdl -r $(GHDL_FLAGS) $(TOP) --stop-time=$(STOP_TIME) \
                $(if $(filter 1,$(WAVES)),--wave=$(WAVE_FILE))
else
  $(error SIM must be 'nvc' or 'ghdl', got '$(SIM)')
endif

ANALYSED   := $(COMP_OUT)/.analysed
ELABORATED := $(COMP_OUT)/.elaborated-$(TOP_LC)

.PHONY: help setup check-tool list compile elab sim waves clean

help:
	@sed -n '1,/^$$/p' $(lastword $(MAKEFILE_LIST)) | sed 's/^# \{0,1\}//'

setup:
	@$(SCRIPTS)/setup_tools.sh --sim $(SIM)

check-tool:
	@command -v $(SIM) >/dev/null 2>&1 || $(SCRIPTS)/setup_tools.sh --sim $(SIM)

list:
	@printf '%s\n' $(SOURCES)

compile: $(ANALYSED)
elab:    $(ELABORATED)

$(ANALYSED): $(SOURCES) $(FILELIST) | check-tool
	@mkdir -p $(MKWORK) $(COMP_LOGS)
	@echo "[$(SIM)] analysing $(words $(SOURCES)) files (VHDL-$(STD)) -> $(COMP_LOGS)/compile.log"
	@cd $(COMP_OUT) && set -o pipefail && $(ANALYSE) 2>&1 | tee $(COMP_LOGS)/compile.log
	@touch $@

# SRAM_SP_WRAPPER initialises its contents from SRAM_SP_WRAPPER.mif in the
# current directory. nvc does this during elaboration and GHDL at run time, so
# the image is copied into the run directory and both steps run there. (GHDL's
# LLVM/GCC backends also write the executable to the cwd at elaboration.)
$(ELABORATED): $(ANALYSED) $(MIF)
	@mkdir -p $(SIM_OUT)
	@cp $(MIF) $(SIM_OUT)/SRAM_SP_WRAPPER.mif
	@echo "[$(SIM)] elaborating $(TOP) with $(notdir $(MIF)) -> $(COMP_LOGS)/elab.log"
	@cd $(SIM_OUT) && set -o pipefail && $(ELABORATE) 2>&1 | tee $(COMP_LOGS)/elab.log
	@echo "$(MIF)" > $@

# Re-elaborate when a different MIF is selected.
ifneq ($(shell cat $(ELABORATED) 2>/dev/null),$(MIF))
.PHONY: $(ELABORATED)
endif

sim: $(ELABORATED)
	@mkdir -p $(SIM_LOGS)
	@echo "[$(SIM)] running $(TOP) for $(STOP_TIME) -> $(SIM_LOGS)/sim.log"
	@cd $(SIM_OUT) && set -o pipefail && $(RUN) 2>&1 | tee $(SIM_LOGS)/sim.log
	@$(if $(filter 1,$(WAVES)),echo "waveform: $(WAVE_FILE)")

waves:
	@test -f $(WAVE_FILE) || { echo "no waveform yet; run: make -C scripts sim WAVES=1"; exit 1; }
	@if command -v surfer >/dev/null 2>&1; then surfer $(WAVE_FILE); \
	elif command -v gtkwave >/dev/null 2>&1; then gtkwave $(WAVE_FILE); \
	else echo "install a viewer (make -C scripts setup lists options) and open $(WAVE_FILE)"; fi

clean:
	rm -rf $(ROOT)/comp/nvc $(ROOT)/comp/ghdl $(ROOT)/sim/nvc $(ROOT)/sim/ghdl
