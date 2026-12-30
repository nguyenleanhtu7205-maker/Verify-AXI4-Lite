#==============================================================================
# Makefile - Cadence Xcelium flow for the AXI4-Lite interconnect DV project
#
#   make run   TEST=axil_smoke_test SEED=1        one UVM test (batch)
#   make gui   TEST=axil_random_test              same, opens SimVision
#   make regress                                  all tests x several seeds
#   make merge                                    merge coverage of all runs
#   make report                                   text coverage report (IMC)
#   make sanity                                   non-UVM sanity testbench
#   make clean
#
# Variables: TEST, SEED (number or "random"), VERB (UVM_LOW/MEDIUM/HIGH),
#            COV=1/0, WAVE=1/0, UVM_HOME (default CDNS-1.2),
#            DEFMAP=1: DUT keeps the default address map of the RTL
#==============================================================================

TEST     ?= axil_smoke_test
SEED     ?= 1
VERB     ?= UVM_LOW
COV      ?= 1
WAVE     ?= 0
UVM_HOME ?= CDNS-1.2
DEFMAP   ?= 0

LOG_DIR  := logs
COV_DIR  := cov_work
RPT_DIR  := reports

XRUN_OPTS := -64bit -sv -uvm -uvmhome $(UVM_HOME) \
             -timescale 1ns/1ps -access +rwc \
             -F filelist.f -top tb_top \
             -licqueue

COV_OPTS  := -coverage all -covoverwrite \
             -covworkdir $(COV_DIR) -covscope scope -covtest $(TEST)_$(SEED)

RUN_OPTS  := +UVM_TESTNAME=$(TEST) +UVM_VERBOSITY=$(VERB) -svseed $(SEED) \
             +UVM_NO_RELNOTES

ifeq ($(COV),1)
  XRUN_OPTS += $(COV_OPTS)
endif
ifeq ($(WAVE),1)
  RUN_OPTS += -input waves.tcl
endif

ifeq ($(DEFMAP),1)
  DEFMAP_OPT := +define+DUT_DEFAULT_MAP
  XRUN_OPTS  += $(DEFMAP_OPT)
endif

.PHONY: run gui regress merge report sanity clean dirs

dirs:
	@mkdir -p $(LOG_DIR) $(RPT_DIR)

run: dirs
	xrun $(XRUN_OPTS) $(RUN_OPTS) -l $(LOG_DIR)/$(TEST)_$(SEED).log
	@grep -E "TEST (PASSED|FAILED)" $(LOG_DIR)/$(TEST)_$(SEED).log || echo "*** no PASS/FAIL line found ***"

gui: dirs
	xrun $(XRUN_OPTS) $(RUN_OPTS) -gui -l $(LOG_DIR)/$(TEST)_$(SEED)_gui.log

regress: dirs
	./run_regression.sh

merge:
	imc -execcmd "merge $(COV_DIR)/scope/* -out merged -overwrite"

report: dirs
	imc -exec cov_report.tcl

sanity: dirs
	xrun -64bit -sv -timescale 1ns/1ps -access +rwc $(DEFMAP_OPT) \
	     ../rtl/axil_interconnect_1x4.sv ../tb/sanity/axil_slave_bfm.sv \
	     ../tb/sanity/tb_sanity.sv -top tb_sanity -l $(LOG_DIR)/sanity.log

clean:
	rm -rf xcelium.d xrun.history xrun.log xrun.key waves.shm .simvision \
	       $(LOG_DIR) $(COV_DIR) $(RPT_DIR) *.vcd *.diag imc.log imc.key mdv.log
