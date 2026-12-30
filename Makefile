PYTHON ?= python3
VERILATOR ?= verilator
VIVADO ?= vivado
FRAMES ?= 80000
SEED ?= 20261230
PART ?= xc7k325tffg900-2

RTL := rtl/itch_pkg.sv rtl/market_data_parser.sv
TB := sim/tb_market_data_parser.sv
OBJ := build/obj_dir
BIN := $(OBJ)/Vtb_market_data_parser

.PHONY: all test unit vectors lint sim timing clean
all: test
test: unit lint sim
unit:
	$(PYTHON) -m unittest discover -s tests -v
vectors:
	$(PYTHON) python/generate_vectors.py --transactions $(FRAMES) --seed $(SEED)
lint:
	$(VERILATOR) --lint-only --timing --assert -DASSERTIONS -Wall --top-module market_data_parser $(RTL)
$(BIN): $(RTL) $(TB) Makefile
	mkdir -p build
	$(VERILATOR) --binary -CFLAGS -std=c++20 --timing --assert -DASSERTIONS -Wall -Wno-BLKSEQ -j 2 --top-module tb_market_data_parser --Mdir $(OBJ) $(RTL) $(TB)
sim: vectors $(BIN)
	$(BIN) +VECTORS=build/stimulus.txt +verilator+seed+$(SEED)
timing:
	$(VIVADO) -mode batch -source vivado/implement.tcl -tclargs $(PART)
clean:
	rm -rf build
