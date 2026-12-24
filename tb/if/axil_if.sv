//==============================================================================
// File        : axil_if.sv
// Description : AXI4-Lite interface with clocking blocks for the master
//               driver, the slave (responder) driver and the passive monitor.
//               Drivers write the signals directly (see note below).
//==============================================================================
`timescale 1ns/1ps

interface axil_if #(parameter int ADDR_W = 32, parameter int DATA_W = 32)
                   (input logic aclk, input logic aresetn);

  // Write address channel
  logic [ADDR_W-1:0]   awaddr;
  logic [2:0]          awprot;
  logic                awvalid;
  logic                awready;
  // Write data channel
  logic [DATA_W-1:0]   wdata;
  logic [DATA_W/8-1:0] wstrb;
  logic                wvalid;
  logic                wready;
  // Write response channel
  logic [1:0]          bresp;
  logic                bvalid;
  logic                bready;
  // Read address channel
  logic [ADDR_W-1:0]   araddr;
  logic [2:0]          arprot;
  logic                arvalid;
  logic                arready;
  // Read data channel
  logic [DATA_W-1:0]   rdata;
  logic [1:0]          rresp;
  logic                rvalid;
  logic                rready;

  // NOTE: the clocking blocks are used for SAMPLING only. Drivers write the
  // interface variables directly with non-blocking assignments right after
  // the clocking event. Declaring clocking-block outputs would make every
  // signal a procedural target in every instance, which conflicts with the
  // continuous assignments that connect the DUT ports (multiple drivers).

  // Master side: signals the master driver samples
  clocking mst_cb @(posedge aclk);
    default input #1step;
    input awready, wready, bresp, bvalid, arready, rdata, rresp, rvalid;
  endclocking

  // Slave side: signals the slave (responder) driver samples
  clocking slv_cb @(posedge aclk);
    default input #1step;
    input awaddr, awprot, awvalid, wdata, wstrb, wvalid, bready,
          araddr, arprot, arvalid, rready;
  endclocking

  // Passive monitor
  clocking mon_cb @(posedge aclk);
    default input #1step;
    input awaddr, awprot, awvalid, awready, wdata, wstrb, wvalid, wready,
          bresp, bvalid, bready, araddr, arprot, arvalid, arready,
          rdata, rresp, rvalid, rready, aresetn;
  endclocking

  modport mst_mp (clocking mst_cb, input aclk, input aresetn);
  modport slv_mp (clocking slv_cb, input aclk, input aresetn);
  modport mon_mp (clocking mon_cb, input aclk, input aresetn);

endinterface : axil_if
