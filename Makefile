# ============================================================
# Makefile — RV32I Pipelined Core (Verilator 5+)
# ============================================================
VERILATOR  = verilator
PYTHON     ?= python3
TOP_MODULE ?= tb_core
BUILD_DIR  = obj_dir
SIM_BIN    = $(BUILD_DIR)/V$(TOP_MODULE)

PROGRAM    ?= tb/programs/sample_hazards.s
MAX_CYCLES ?= 1000

# List rv32i_pkg.sv first so all modules see shared types
RTL_SRCS = rtl/rv32i_pkg.sv \
           rtl/regfile.sv \
           rtl/alu.sv \
           rtl/imem.sv \
           rtl/dmem.sv \
		   rtl/mem_backend.sv \
           rtl/if_stage.sv \
           rtl/id_stage.sv \
           rtl/ex_stage.sv \
           rtl/mem_stage.sv \
           rtl/wb_stage.sv \
           rtl/hazard_unit.sv \
           rtl/branch_predictor.sv \
           rtl/cache.sv \
           rtl/tlb.sv \
		   rtl/ptw.sv \
           rtl/core_top.sv

TB_SRCS  = tb/tb_core.sv

# Verilator 5 flags
VFLAGS = --binary --timing --trace --assert -Wall \
         --timescale 1ns/1ps \
         -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
         --top-module $(TOP_MODULE) \
         --Mdir $(BUILD_DIR)

.PHONY: all build test assemble clean test_cache test_tlb bench

test_cache:
	$(VERILATOR) --binary --timing --trace --assert -Wall -Wno-fatal \
	  --timescale 1ns/1ps -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	  --top-module tb_cache --Mdir obj_dir_cache \
	  rtl/dmem.sv rtl/mem_backend.sv rtl/cache.sv tb/tb_cache.sv
	./obj_dir_cache/Vtb_cache
	
test_tlb:
	$(VERILATOR) --binary --timing --trace --assert -Wall -Wno-fatal \
	  --timescale 1ns/1ps -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
	  --top-module tb_tlb --Mdir obj_dir_tlb \
	  rtl/tlb.sv rtl/ptw.sv tb/tb_tlb.sv
	./obj_dir_tlb/Vtb_tlb

all: test

build: $(SIM_BIN)

$(SIM_BIN): $(RTL_SRCS) $(TB_SRCS)
	$(VERILATOR) $(VFLAGS) $(RTL_SRCS) $(TB_SRCS)

test: build
	$(PYTHON) sw/run_test.py $(PROGRAM) --sim $(SIM_BIN) --max-cycles $(MAX_CYCLES)

assemble:
	$(PYTHON) sw/asm.py $(PROGRAM)

bench: build
	$(PYTHON) sw/bench.py

clean:
	rm -rf $(BUILD_DIR) obj_dir_cache obj_dir_tlb *.vcd retire_log.txt golden_log.txt
