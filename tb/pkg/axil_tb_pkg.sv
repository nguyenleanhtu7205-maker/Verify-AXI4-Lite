//==============================================================================
// File        : axil_tb_pkg.sv
// Description : UVM package of the AXI4-Lite interconnect testbench.
//               Compile with +incdir+<tb>/agent +incdir+<tb>/env
//                            +incdir+<tb>/seq   +incdir+<tb>/test
//==============================================================================
package axil_tb_pkg;

  import uvm_pkg::*;
  `include "uvm_macros.svh"

  import axil_addr_map_pkg::*;

  // Agent
  `include "axil_item.sv"
  `include "axil_agent_cfg.sv"
  `include "axil_master_driver.sv"
  `include "axil_slave_driver.sv"
  `include "axil_monitor.sv"
  `include "axil_agent.sv"

  // Environment
  `include "axil_env_cfg.sv"
  `include "axil_scoreboard.sv"
  `include "axil_coverage.sv"
  `include "axil_env.sv"

  // Sequences and tests
  `include "axil_seq_lib.sv"
  `include "axil_test_lib.sv"

endpackage : axil_tb_pkg
