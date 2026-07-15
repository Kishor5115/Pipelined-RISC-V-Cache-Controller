# =============================================================================
# Makefile — RISC-V 5-Stage Pipelined Processor with Cache Hierarchy
# =============================================================================

.PHONY: help build run run-cache run-nocache run-asic compare vcd view clean info \
	openlane-run openlane-clean openlane-info

# ─── Directories ─────────────────────────────────────────────────────────────
RTL_CORE   := rtl/core

# ─── Tools ───────────────────────────────────────────────────────────────────
IVERILOG       ?= iverilog
VVP            ?= vvp
GTKWAVE        ?= gtkwave
IVERILOG_FLAGS ?= -g2012

RTL_CACHE  := rtl/cache
RTL_MEM    := rtl/memory
RTL_COMMON := rtl/common
TB_DIR     := tb
SIM_DIR    := sim
OPENLANE_DIR ?= $(HOME)/OpenLane
OPENLANE_DESIGN ?= openlane/Pipeline_Top
PDK_ROOT ?= $(HOME)/pdk

# ─── Source Files ────────────────────────────────────────────────────────────
RTL_SRCS := \
	$(RTL_COMMON)/pc_adder.v \
	$(RTL_COMMON)/program_counter.v \
	$(RTL_COMMON)/mux.v \
	$(RTL_COMMON)/mux_4_1.v \
	$(RTL_COMMON)/alu.v \
	$(RTL_COMMON)/alu_decoder.v \
	$(RTL_COMMON)/main_decoder.v \
	$(RTL_COMMON)/control_unit_top.v \
	$(RTL_COMMON)/Register_files.v \
	$(RTL_COMMON)/sign_extend.v \
	$(RTL_CACHE)/L1_Cache.v \
	$(RTL_CACHE)/L2_Cache.v \
	$(RTL_CACHE)/AXI4_Adapter.v \
	$(RTL_CACHE)/Write_Buffer.v \
	$(RTL_MEM)/Main_Memory.v \
	$(RTL_MEM)/Mem_ReadOnly.v \
	$(RTL_CORE)/Branch_Predictor.v \
	$(RTL_CORE)/Hazard_unit.v \
	$(RTL_CORE)/Fetch_cycle.v \
	$(RTL_CORE)/Decode_cycle.v \
	$(RTL_CORE)/Execute_cycle.v \
	$(RTL_CORE)/Memory_cycle.v \
	$(RTL_CORE)/WriteBack_cycle.v \
	$(RTL_CORE)/Pipeline_Top.v

TB_FILE := $(TB_DIR)/Pipeline_Top_tb.v

# ─── ASIC hard-block sources (core + cache, no Main_Memory) ──────────────────
# ASIC_Core_Top is the standalone macro; Main_Memory is supplied externally by
# the testbench only.
ASIC_RTL_SRCS := \
	$(RTL_COMMON)/pc_adder.v \
	$(RTL_COMMON)/program_counter.v \
	$(RTL_COMMON)/mux.v \
	$(RTL_COMMON)/mux_4_1.v \
	$(RTL_COMMON)/alu.v \
	$(RTL_COMMON)/alu_decoder.v \
	$(RTL_COMMON)/main_decoder.v \
	$(RTL_COMMON)/control_unit_top.v \
	$(RTL_COMMON)/Register_files.v \
	$(RTL_COMMON)/sign_extend.v \
	$(RTL_CACHE)/L1_Cache.v \
	$(RTL_CACHE)/L2_Cache.v \
	$(RTL_CACHE)/AXI4_Adapter.v \
	$(RTL_CACHE)/Write_Buffer.v \
	$(RTL_CORE)/Branch_Predictor.v \
	$(RTL_CORE)/Hazard_unit.v \
	$(RTL_CORE)/Fetch_cycle.v \
	$(RTL_CORE)/Decode_cycle.v \
	$(RTL_CORE)/Execute_cycle.v \
	$(RTL_CORE)/Memory_cycle.v \
	$(RTL_CORE)/WriteBack_cycle.v \
	$(RTL_CORE)/ASIC_Core_Top.v

# Testbench adds the external AXI4-Full Main_Memory slave
ASIC_TB_FILE := $(RTL_MEM)/Main_Memory.v $(TB_DIR)/ASIC_Core_Top_tb.v

# ─── OpenLane Docker Settings ────────────────────────────────────────────────
OPENLANE_ROOT  ?= $(HOME)/OpenLane
OPENLANE_IMAGE ?= ghcr.io/the-openroad-project/openlane:latest
PDK_ROOT       ?= $(HOME)/pdk
PDK            ?= sky130A
STD_CELL_LIBRARY ?= sky130_fd_sc_hd

# Design mapping for Docker
# The design is located at $(CURDIR)/openlane/Pipeline_Top
# We mount $(CURDIR) to /project in the container
DESIGN_NAME    := ASIC_Core_Top
PROJECT_INT    := /project
DESIGN_PATH_INT := $(PROJECT_INT)/openlane/$(DESIGN_NAME)

DOCKER_RUN := docker run --rm \
	-v $(OPENLANE_ROOT):/openlane \
	-v $(CURDIR):$(PROJECT_INT) \
	-v $(PDK_ROOT):$(PDK_ROOT) \
	$(shell [ -d /home/kishor/riscv-soc ] && echo "-v /home/kishor/riscv-soc:/home/kishor/riscv-soc") \
	-w $(PROJECT_INT) \
	-e PWD=$(PROJECT_INT) \
	-e PDK_ROOT=$(PDK_ROOT) \
	-e PDK=$(PDK) \
	-e STD_CELL_LIBRARY=$(STD_CELL_LIBRARY)

# ═════════════════════════════════════════════════════════════════════════════
# Targets
# ═════════════════════════════════════════════════════════════════════════════

help:
	@echo ""
	@echo "╔════════════════════════════════════════════════════════════╗"
	@echo "║  RISC-V Pipelined Processor — Build System                 ║"
	@echo "╠════════════════════════════════════════════════════════════╣"
	@echo "║                                                            ║"
	@echo "║  Build & Run:                                              ║"
	@echo "║    make run           Run cache + nocache comparison       ║"
	@echo "║    make run-cache     Run cache mode only                  ║"
	@echo "║    make run-nocache   Run no-cache mode only               ║"
	@echo "║    make run-asic      Run ASIC_Core_Top + external AXI4 mem ║"
	@echo "║    make compare       Run both and compare results         ║"
	@echo "║                                                            ║"
	@echo "║  Waveform:                                                 ║"
	@echo "║    make vcd           Run with VCD waveform dump           ║"
	@echo "║    make view          Open waveform in GTKWave             ║"
	@echo "║                                                            ║"
	@echo "║  Cleanup:                                                  ║"
	@echo "║    make clean         Remove all build artifacts           ║"
	@echo "║                                                            ║"
	@echo "║  Info:                                                     ║"
	@echo "║    make info          Show project configuration           ║"
	@echo "║                                                            ║"
	@echo "║  OpenLane (Sky130):                                        ║"
	@echo "║    make openlane-run   Run OpenLane flow                   ║"
	@echo "║    make openlane-clean Remove OpenLane runs                ║"
	@echo "║    make openlane-info  Show OpenLane configuration         ║"
	@echo "║                                                            ║"
	@echo "╚════════════════════════════════════════════════════════════╝"
	@echo ""

## Build cache mode binary
$(SIM_DIR)/pipeline_cache: $(RTL_SRCS) $(TB_FILE)
	@mkdir -p $(SIM_DIR)
	$(IVERILOG) $(IVERILOG_FLAGS) -o $@ $(RTL_SRCS) $(TB_FILE)

## Build no-cache mode binary
$(SIM_DIR)/pipeline_nocache: $(RTL_SRCS) $(TB_FILE)
	@mkdir -p $(SIM_DIR)
	$(IVERILOG) $(IVERILOG_FLAGS) -DTEST_NOCACHE -o $@ $(RTL_SRCS) $(TB_FILE)

## Run cache mode
run-cache: $(SIM_DIR)/pipeline_cache
	@echo ""
	@echo "┌──────────────────────────────────────────┐"
	@echo "│  Running Cache Mode Benchmark...         │"
	@echo "└──────────────────────────────────────────┘"
	@$(VVP) $(SIM_DIR)/pipeline_cache

## Run no-cache mode
run-nocache: $(SIM_DIR)/pipeline_nocache
	@echo ""
	@echo "┌──────────────────────────────────────────┐"
	@echo "│  Running No-Cache Mode Benchmark...      │"
	@echo "└──────────────────────────────────────────┘"
	@$(VVP) $(SIM_DIR)/pipeline_nocache

## Build ASIC hard-block sim (ASIC_Core_Top + external AXI4-Full Main_Memory)
$(SIM_DIR)/asic_core: $(ASIC_RTL_SRCS) $(ASIC_TB_FILE)
	@mkdir -p $(SIM_DIR)
	$(IVERILOG) $(IVERILOG_FLAGS) -o $@ $(ASIC_RTL_SRCS) $(ASIC_TB_FILE)

## Run ASIC hard-block sim
run-asic: $(SIM_DIR)/asic_core
	@echo ""
	@echo "┌──────────────────────────────────────────┐"
	@echo "│  Running ASIC_Core_Top (external AXI4)...│"
	@echo "└──────────────────────────────────────────┘"
	@$(VVP) $(SIM_DIR)/asic_core

## Run both and compare (sequential)
run: run-cache run-nocache
	@echo ""
	@echo "╔══════════════════════════════════════════════════════════════╗"
	@echo "║  Comparison complete — see results above                     ║"
	@echo "╚══════════════════════════════════════════════════════════════╝"

compare: run

## Build with VCD enabled (cache mode)
vcd:
	@mkdir -p $(SIM_DIR)
	$(IVERILOG) $(IVERILOG_FLAGS) -DDUMP_VCD -o $(SIM_DIR)/pipeline_vcd $(RTL_SRCS) $(TB_FILE)
	@$(VVP) $(SIM_DIR)/pipeline_vcd

## Open waveform
view:
	@if [ -f $(SIM_DIR)/Pipeline.vcd ]; then \
		gtkwave $(SIM_DIR)/Pipeline.vcd &; \
	else \
		echo "[!] No VCD found. Run: make vcd"; \
	fi

## Clean
clean:
	@echo "[*] Cleaning..."
	@rm -rf $(SIM_DIR)
	@echo "[✓] Cleaned"

## Info
info:
	@echo ""
	@echo "Project: RISC-V 5-Stage Pipelined Processor"
	@echo "Architecture: Harvard Cache with AXI4-Lite Interconnect"
	@echo ""
	@echo "Features:"
	@echo "  ✓ L1 I-Cache (1KB, Direct-Mapped, Read-Only)"
	@echo "  ✓ L1 D-Cache (1KB, Direct-Mapped, Read/Write)"
	@echo "  ✓ L2 Cache (8KB, 4-Way Set-Associative, True LRU)"
	@echo "  ✓ AXI4-Lite Memory Interconnect (5 channels)"
	@echo "  ✓ D-Cache Write Buffer (4-entry FIFO)"
	@echo "  ✓ Store-to-Load Forwarding (CAM lookup)"
	@echo "  ✓ Branch Predictor (2-bit saturating + BTB)"
	@echo "  ✓ USE_CACHE parameterized benchmarking"
	@echo ""

.DEFAULT_GOAL := help
