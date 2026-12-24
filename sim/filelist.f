// Compile order for the AXI4-Lite interconnect DV project.
// Paths are relative to this file's directory (use: xrun -F filelist.f).
+incdir+../tb/agent
+incdir+../tb/env
+incdir+../tb/seq
+incdir+../tb/test

// ---------------- RTL (DUT)
../rtl/axil_interconnect_1x4.sv

// ---------------- Testbench
../tb/pkg/axil_addr_map_pkg.sv
../tb/if/axil_if.sv
../tb/sva/axil_protocol_checker.sv
../tb/pkg/axil_tb_pkg.sv
../tb/top/tb_top.sv
