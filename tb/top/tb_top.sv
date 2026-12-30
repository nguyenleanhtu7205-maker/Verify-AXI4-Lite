//==============================================================================
// File        : tb_top.sv
// Description : Top-level testbench: clock/reset, DUT, interfaces, protocol
//               checkers and UVM start-up.
//
// Plusargs    : +UVM_TESTNAME=<test>   select the test
//               +VCD                   dump a VCD file (tb_top.vcd)
//               +TIMEOUT_NS=<n>        watchdog (default 5 ms)
//==============================================================================
`timescale 1ns/1ps

module tb_top;

  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import axil_addr_map_pkg::*;
  import axil_tb_pkg::*;

  localparam int NS = AXIL_NUM_SLV;

  //--------------------------------------------------------------------------
  // Clock and reset
  //--------------------------------------------------------------------------
  logic aclk    = 1'b0;
  logic aresetn = 1'b1;

  always #5 aclk = ~aclk;           // 100 MHz, first rising edge at 5 ns

  // Active-low asynchronous reset. The falling edge at 1 ns (before the first
  // clock edge) resets the DUT asynchronously, so no X is sampled on VALID.
  initial begin
    #1 aresetn = 1'b0;
    repeat (10) @(posedge aclk);
    aresetn <= 1'b1;
  end

  //--------------------------------------------------------------------------
  // Interfaces
  //--------------------------------------------------------------------------
  axil_if m_if          (.aclk(aclk), .aresetn(aresetn));   // upstream port
  axil_if s_if [NS]     (.aclk(aclk), .aresetn(aresetn));   // downstream ports

  // Packed downstream buses of the DUT
  logic [NS*32-1:0] m_awaddr,  m_wdata,  m_araddr, m_rdata;
  logic [NS*3-1:0]  m_awprot,  m_arprot;
  logic [NS*4-1:0]  m_wstrb;
  logic [NS*2-1:0]  m_bresp,   m_rresp;
  logic [NS-1:0]    m_awvalid, m_awready, m_wvalid, m_wready, m_bvalid, m_bready;
  logic [NS-1:0]    m_arvalid, m_arready, m_rvalid, m_rready;

  //--------------------------------------------------------------------------
  // DUT
  //--------------------------------------------------------------------------
  // +define+DUT_DEFAULT_MAP: keep the address map given by the RTL defaults
  axil_interconnect_1x4 #(
`ifndef DUT_DEFAULT_MAP
    .SLV_BASE(SLV_BASE_PACKED),
    .SLV_MASK(SLV_MASK_PACKED),
`endif
    .ADDR_W  (32),
    .DATA_W  (32),
    .NUM_SLV (NS)
  ) dut (
    .aclk           (aclk),
    .aresetn        (aresetn),
    .s_axil_awaddr  (m_if.awaddr),
    .s_axil_awprot  (m_if.awprot),
    .s_axil_awvalid (m_if.awvalid),
    .s_axil_awready (m_if.awready),
    .s_axil_wdata   (m_if.wdata),
    .s_axil_wstrb   (m_if.wstrb),
    .s_axil_wvalid  (m_if.wvalid),
    .s_axil_wready  (m_if.wready),
    .s_axil_bresp   (m_if.bresp),
    .s_axil_bvalid  (m_if.bvalid),
    .s_axil_bready  (m_if.bready),
    .s_axil_araddr  (m_if.araddr),
    .s_axil_arprot  (m_if.arprot),
    .s_axil_arvalid (m_if.arvalid),
    .s_axil_arready (m_if.arready),
    .s_axil_rdata   (m_if.rdata),
    .s_axil_rresp   (m_if.rresp),
    .s_axil_rvalid  (m_if.rvalid),
    .s_axil_rready  (m_if.rready),
    .m_axil_awaddr  (m_awaddr),
    .m_axil_awprot  (m_awprot),
    .m_axil_awvalid (m_awvalid),
    .m_axil_awready (m_awready),
    .m_axil_wdata   (m_wdata),
    .m_axil_wstrb   (m_wstrb),
    .m_axil_wvalid  (m_wvalid),
    .m_axil_wready  (m_wready),
    .m_axil_bresp   (m_bresp),
    .m_axil_bvalid  (m_bvalid),
    .m_axil_bready  (m_bready),
    .m_axil_araddr  (m_araddr),
    .m_axil_arprot  (m_arprot),
    .m_axil_arvalid (m_arvalid),
    .m_axil_arready (m_arready),
    .m_axil_rdata   (m_rdata),
    .m_axil_rresp   (m_rresp),
    .m_axil_rvalid  (m_rvalid),
    .m_axil_rready  (m_rready)
  );

  //--------------------------------------------------------------------------
  // Unpack downstream buses into the slave interfaces + protocol checkers
  //--------------------------------------------------------------------------
  genvar g;
  generate
    for (g = 0; g < NS; g++) begin : g_slv
      assign s_if[g].awaddr  = m_awaddr [g*32 +: 32];
      assign s_if[g].awprot  = m_awprot [g*3  +: 3 ];
      assign s_if[g].awvalid = m_awvalid[g];
      assign m_awready[g]    = s_if[g].awready;
      assign s_if[g].wdata   = m_wdata  [g*32 +: 32];
      assign s_if[g].wstrb   = m_wstrb  [g*4  +: 4 ];
      assign s_if[g].wvalid  = m_wvalid [g];
      assign m_wready[g]     = s_if[g].wready;
      assign m_bresp[g*2 +: 2] = s_if[g].bresp;
      assign m_bvalid[g]     = s_if[g].bvalid;
      assign s_if[g].bready  = m_bready [g];
      assign s_if[g].araddr  = m_araddr [g*32 +: 32];
      assign s_if[g].arprot  = m_arprot [g*3  +: 3 ];
      assign s_if[g].arvalid = m_arvalid[g];
      assign m_arready[g]    = s_if[g].arready;
      assign m_rdata[g*32 +: 32] = s_if[g].rdata;
      assign m_rresp[g*2  +: 2 ] = s_if[g].rresp;
      assign m_rvalid[g]     = s_if[g].rvalid;
      assign s_if[g].rready  = m_rready [g];

      axil_protocol_checker #(.PORT_ID(g)) u_chk (
        .aclk(aclk), .aresetn(aresetn),
        .awaddr(s_if[g].awaddr), .awprot(s_if[g].awprot),
        .awvalid(s_if[g].awvalid), .awready(s_if[g].awready),
        .wdata(s_if[g].wdata), .wstrb(s_if[g].wstrb),
        .wvalid(s_if[g].wvalid), .wready(s_if[g].wready),
        .bresp(s_if[g].bresp), .bvalid(s_if[g].bvalid), .bready(s_if[g].bready),
        .araddr(s_if[g].araddr), .arprot(s_if[g].arprot),
        .arvalid(s_if[g].arvalid), .arready(s_if[g].arready),
        .rdata(s_if[g].rdata), .rresp(s_if[g].rresp),
        .rvalid(s_if[g].rvalid), .rready(s_if[g].rready)
      );

    end
  endgenerate

  axil_protocol_checker #(.PORT_ID(-1)) u_chk_mst (
    .aclk(aclk), .aresetn(aresetn),
    .awaddr(m_if.awaddr), .awprot(m_if.awprot),
    .awvalid(m_if.awvalid), .awready(m_if.awready),
    .wdata(m_if.wdata), .wstrb(m_if.wstrb),
    .wvalid(m_if.wvalid), .wready(m_if.wready),
    .bresp(m_if.bresp), .bvalid(m_if.bvalid), .bready(m_if.bready),
    .araddr(m_if.araddr), .arprot(m_if.arprot),
    .arvalid(m_if.arvalid), .arready(m_if.arready),
    .rdata(m_if.rdata), .rresp(m_if.rresp),
    .rvalid(m_if.rvalid), .rready(m_if.rready)
  );

  //--------------------------------------------------------------------------
  // Interconnect-level assertions
  //--------------------------------------------------------------------------
  IC_AW_ONEHOT: assert property (@(posedge aclk) disable iff (!aresetn) $onehot0(m_awvalid))
    else $error("[IC] more than one AWVALID asserted downstream");
  IC_W_ONEHOT : assert property (@(posedge aclk) disable iff (!aresetn) $onehot0(m_wvalid))
    else $error("[IC] more than one WVALID asserted downstream");
  IC_AR_ONEHOT: assert property (@(posedge aclk) disable iff (!aresetn) $onehot0(m_arvalid))
    else $error("[IC] more than one ARVALID asserted downstream");
  IC_B_ONEHOT : assert property (@(posedge aclk) disable iff (!aresetn) $onehot0(m_bready))
    else $error("[IC] more than one BREADY asserted downstream");
  IC_R_ONEHOT : assert property (@(posedge aclk) disable iff (!aresetn) $onehot0(m_rready))
    else $error("[IC] more than one RREADY asserted downstream");

  // Unmapped accesses never produce downstream activity.
  // wr_unmapped / rd_unmapped are set by the upstream address handshake of an
  // unmapped access and cleared by its upstream response handshake.
  logic wr_unmapped, rd_unmapped;
  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      wr_unmapped <= 1'b0;
      rd_unmapped <= 1'b0;
    end else begin
      if (m_if.awvalid && m_if.awready)
        wr_unmapped <= (decode(m_if.awaddr) == UNMAPPED);
      else if (m_if.bvalid && m_if.bready)
        wr_unmapped <= 1'b0;
      if (m_if.arvalid && m_if.arready)
        rd_unmapped <= (decode(m_if.araddr) == UNMAPPED);
      else if (m_if.rvalid && m_if.rready)
        rd_unmapped <= 1'b0;
    end
  end

  IC_UNMAPPED_AW: assert property (@(posedge aclk) disable iff (!aresetn)
      wr_unmapped |-> (m_awvalid == '0) && (m_wvalid == '0) && (m_bready == '0))
    else $error("[IC] unmapped write reached a slave");

  IC_UNMAPPED_AR: assert property (@(posedge aclk) disable iff (!aresetn)
      rd_unmapped |-> (m_arvalid == '0) && (m_rready == '0))
    else $error("[IC] unmapped read reached a slave");

  COV_IC_UNMAPPED_WR: cover property (@(posedge aclk) disable iff (!aresetn) $rose(wr_unmapped));
  COV_IC_UNMAPPED_RD: cover property (@(posedge aclk) disable iff (!aresetn) $rose(rd_unmapped));

  // Activity summary of the properties above (see axil_protocol_checker.sv)
  bit [6:0] ic_a_hit;
  bit [1:0] ic_c_hit;
  always @(posedge aclk) begin
    if (aresetn) begin
      ic_a_hit[4:0] = '1;                                  // IC_*_ONEHOT
      if (wr_unmapped) begin ic_a_hit[5] = 1'b1; ic_c_hit[0] = 1'b1; end
      if (rd_unmapped) begin ic_a_hit[6] = 1'b1; ic_c_hit[1] = 1'b1; end
    end
  end

  final $display("[SVA_HIT] IC assert=%0d/7 cover=%0d/2 A=%b C=%b",
                 $countones(ic_a_hit), $countones(ic_c_hit), ic_a_hit, ic_c_hit);

  //--------------------------------------------------------------------------
  // UVM start-up, waveform, watchdog
  //--------------------------------------------------------------------------
  initial begin
    // Publish the virtual interfaces before the UVM phases start
    uvm_config_db #(virtual axil_if)::set(null, "uvm_test_top", "mst_vif",  m_if);
    uvm_config_db #(virtual axil_if)::set(null, "uvm_test_top", "slv_vif0", s_if[0]);
    uvm_config_db #(virtual axil_if)::set(null, "uvm_test_top", "slv_vif1", s_if[1]);
    uvm_config_db #(virtual axil_if)::set(null, "uvm_test_top", "slv_vif2", s_if[2]);
    uvm_config_db #(virtual axil_if)::set(null, "uvm_test_top", "slv_vif3", s_if[3]);
    run_test();
  end

  initial begin
    if ($test$plusargs("VCD")) begin
      $dumpfile("tb_top.vcd");
      $dumpvars(0, tb_top);
    end
  end

  longint unsigned timeout_ns = 5_000_000;
  initial begin
    void'($value$plusargs("TIMEOUT_NS=%d", timeout_ns));
    #(timeout_ns * 1ns);
    `uvm_fatal("TIMEOUT", $sformatf("Simulation watchdog expired after %0d ns", timeout_ns))
  end

endmodule : tb_top
