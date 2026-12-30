//==============================================================================
// File        : axil_protocol_checker.sv
// Description : AXI4-Lite protocol checker (SystemVerilog Assertions).
//               Instantiated once per AXI4-Lite interface in tb_top: on the
//               upstream (master) port and on each downstream (slave) port.
//
//   AXIL_RST_*   : VALID signals are low while ARESETn is asserted
//   AXIL_*_STABLE: once VALID is high, VALID and payload are held until READY
//   AXIL_*_X     : no X/Z on VALID/READY, nor on payload while VALID is high
//   AXIL_B_AFTER_AW_W : BVALID only after both AW and W handshakes
//   AXIL_R_AFTER_AR   : RVALID only after an AR handshake
//   AXIL_*_RESP  : EXOKAY is illegal in AXI4-Lite
//
//   At the end of simulation one [SVA_HIT] line per port reports which
//   assertions were activated and which cover properties were hit, so that the
//   numbers are available from the log without a coverage database viewer.
//==============================================================================
`timescale 1ns/1ps

module axil_protocol_checker #(
  parameter int    PORT_ID = -1,      // -1 = upstream master port, i = slave i
  parameter int    ADDR_W = 32,
  parameter int    DATA_W = 32
)(
  input logic                aclk,
  input logic                aresetn,
  input logic [ADDR_W-1:0]   awaddr,
  input logic [2:0]          awprot,
  input logic                awvalid,
  input logic                awready,
  input logic [DATA_W-1:0]   wdata,
  input logic [DATA_W/8-1:0] wstrb,
  input logic                wvalid,
  input logic                wready,
  input logic [1:0]          bresp,
  input logic                bvalid,
  input logic                bready,
  input logic [ADDR_W-1:0]   araddr,
  input logic [2:0]          arprot,
  input logic                arvalid,
  input logic                arready,
  input logic [DATA_W-1:0]   rdata,
  input logic [1:0]          rresp,
  input logic                rvalid,
  input logic                rready
);

  string NAME;
  initial NAME = (PORT_ID < 0) ? "MST" : $sformatf("S%0d", PORT_ID);

  //--------------------------------------------------------------------------
  // Generic properties
  //--------------------------------------------------------------------------
  property p_valid_stable(valid, ready);
    @(posedge aclk) disable iff (!aresetn)
      (valid && !ready) |=> valid;
  endproperty

  property p_payload_stable(valid, ready, payload);
    @(posedge aclk) disable iff (!aresetn)
      (valid && !ready) |=> $stable(payload);
  endproperty

  property p_no_x(sig);
    @(posedge aclk) disable iff (!aresetn)
      !$isunknown(sig);
  endproperty

  property p_payload_no_x(valid, payload);
    @(posedge aclk) disable iff (!aresetn)
      valid |-> !$isunknown(payload);
  endproperty

  //--------------------------------------------------------------------------
  // Reset behaviour
  //--------------------------------------------------------------------------
  AXIL_RST_VALID_LOW: assert property (@(posedge aclk)
      !aresetn |-> (!awvalid && !wvalid && !bvalid && !arvalid && !rvalid))
    else $error("[%s] VALID asserted during reset", NAME);

  //--------------------------------------------------------------------------
  // Handshake stability
  //--------------------------------------------------------------------------
  AXIL_AW_STABLE  : assert property (p_valid_stable(awvalid, awready))
    else $error("[%s] AWVALID dropped before AWREADY", NAME);
  AXIL_AW_PAYLOAD : assert property (p_payload_stable(awvalid, awready, {awaddr, awprot}))
    else $error("[%s] AWADDR/AWPROT changed while waiting for AWREADY", NAME);

  AXIL_W_STABLE   : assert property (p_valid_stable(wvalid, wready))
    else $error("[%s] WVALID dropped before WREADY", NAME);
  AXIL_W_PAYLOAD  : assert property (p_payload_stable(wvalid, wready, {wdata, wstrb}))
    else $error("[%s] WDATA/WSTRB changed while waiting for WREADY", NAME);

  AXIL_B_STABLE   : assert property (p_valid_stable(bvalid, bready))
    else $error("[%s] BVALID dropped before BREADY", NAME);
  AXIL_B_PAYLOAD  : assert property (p_payload_stable(bvalid, bready, bresp))
    else $error("[%s] BRESP changed while waiting for BREADY", NAME);

  AXIL_AR_STABLE  : assert property (p_valid_stable(arvalid, arready))
    else $error("[%s] ARVALID dropped before ARREADY", NAME);
  AXIL_AR_PAYLOAD : assert property (p_payload_stable(arvalid, arready, {araddr, arprot}))
    else $error("[%s] ARADDR/ARPROT changed while waiting for ARREADY", NAME);

  AXIL_R_STABLE   : assert property (p_valid_stable(rvalid, rready))
    else $error("[%s] RVALID dropped before RREADY", NAME);
  AXIL_R_PAYLOAD  : assert property (p_payload_stable(rvalid, rready, {rdata, rresp}))
    else $error("[%s] RDATA/RRESP changed while waiting for RREADY", NAME);

  //--------------------------------------------------------------------------
  // X checks
  //--------------------------------------------------------------------------
  AXIL_CTRL_X : assert property (p_no_x({awvalid, awready, wvalid, wready, bvalid,
                                          bready, arvalid, arready, rvalid, rready}))
    else $error("[%s] X/Z on a VALID/READY signal", NAME);
  AXIL_AW_X   : assert property (p_payload_no_x(awvalid, {awaddr, awprot}))
    else $error("[%s] X/Z on AW payload", NAME);
  AXIL_W_X    : assert property (p_payload_no_x(wvalid, {wdata, wstrb}))
    else $error("[%s] X/Z on W payload", NAME);
  AXIL_B_X    : assert property (p_payload_no_x(bvalid, bresp))
    else $error("[%s] X/Z on B payload", NAME);
  AXIL_AR_X   : assert property (p_payload_no_x(arvalid, {araddr, arprot}))
    else $error("[%s] X/Z on AR payload", NAME);
  AXIL_R_X    : assert property (p_payload_no_x(rvalid, {rdata, rresp}))
    else $error("[%s] X/Z on R payload", NAME);

  //--------------------------------------------------------------------------
  // Response legality (EXOKAY not allowed in AXI4-Lite)
  //--------------------------------------------------------------------------
  AXIL_B_RESP : assert property (@(posedge aclk) disable iff (!aresetn)
                                 bvalid |-> (bresp != 2'b01))
    else $error("[%s] EXOKAY on B channel", NAME);
  AXIL_R_RESP : assert property (@(posedge aclk) disable iff (!aresetn)
                                 rvalid |-> (rresp != 2'b01))
    else $error("[%s] EXOKAY on R channel", NAME);

  //--------------------------------------------------------------------------
  // Transaction ordering: count completed handshakes per channel
  //--------------------------------------------------------------------------
  int unsigned aw_cnt, w_cnt, b_cnt, ar_cnt, r_cnt;

  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      aw_cnt <= 0; w_cnt <= 0; b_cnt <= 0; ar_cnt <= 0; r_cnt <= 0;
    end else begin
      if (awvalid && awready) aw_cnt <= aw_cnt + 1;
      if (wvalid  && wready ) w_cnt  <= w_cnt  + 1;
      if (bvalid  && bready ) b_cnt  <= b_cnt  + 1;
      if (arvalid && arready) ar_cnt <= ar_cnt + 1;
      if (rvalid  && rready ) r_cnt  <= r_cnt  + 1;
    end
  end

  AXIL_B_AFTER_AW_W : assert property (@(posedge aclk) disable iff (!aresetn)
                                       bvalid |-> ((aw_cnt > b_cnt) && (w_cnt > b_cnt)))
    else $error("[%s] BVALID before both AW and W handshakes", NAME);

  AXIL_R_AFTER_AR   : assert property (@(posedge aclk) disable iff (!aresetn)
                                       rvalid |-> (ar_cnt > r_cnt))
    else $error("[%s] RVALID without a pending AR", NAME);

  //--------------------------------------------------------------------------
  // Cover points for interesting protocol scenarios
  //--------------------------------------------------------------------------
  COV_AW_WAIT     : cover property (@(posedge aclk) disable iff (!aresetn) awvalid && !awready);
  COV_W_WAIT      : cover property (@(posedge aclk) disable iff (!aresetn) wvalid  && !wready);
  COV_B_WAIT      : cover property (@(posedge aclk) disable iff (!aresetn) bvalid  && !bready);
  COV_AR_WAIT     : cover property (@(posedge aclk) disable iff (!aresetn) arvalid && !arready);
  COV_R_WAIT      : cover property (@(posedge aclk) disable iff (!aresetn) rvalid  && !rready);
  COV_AW_W_SAME   : cover property (@(posedge aclk) disable iff (!aresetn)
                                    awvalid && awready && wvalid && wready);
  COV_W_BEFORE_AW : cover property (@(posedge aclk) disable iff (!aresetn)
                                    wvalid && wready && !(awvalid && awready) &&
                                    (aw_cnt == w_cnt));
  COV_RD_WR_SAME  : cover property (@(posedge aclk) disable iff (!aresetn)
                                    awvalid && awready && arvalid && arready);

  //--------------------------------------------------------------------------
  // Activity summary (sticky flags, one bit per property, in source order).
  // An assertion counts as activated once its antecedent has been true.
  //--------------------------------------------------------------------------
  bit [20:0] a_hit;   // assertions
  bit [7:0]  c_hit;   // cover properties

  always @(posedge aclk) begin
    if (!aresetn) begin
      a_hit[0] = 1'b1;                                     // RST_VALID_LOW
    end else begin
      if (awvalid && !awready) begin a_hit[2:1]  = '1; c_hit[0] = 1'b1; end
      if (wvalid  && !wready ) begin a_hit[4:3]  = '1; c_hit[1] = 1'b1; end
      if (bvalid  && !bready ) begin a_hit[6:5]  = '1; c_hit[2] = 1'b1; end
      if (arvalid && !arready) begin a_hit[8:7]  = '1; c_hit[3] = 1'b1; end
      if (rvalid  && !rready ) begin a_hit[10:9] = '1; c_hit[4] = 1'b1; end
      a_hit[11] = 1'b1;                                    // CTRL_X
      if (awvalid) a_hit[12] = 1'b1;                       // AW_X
      if (wvalid ) a_hit[13] = 1'b1;                       // W_X
      if (bvalid ) begin a_hit[14] = 1'b1; a_hit[17] = 1'b1; a_hit[19] = 1'b1; end // B_X, B_RESP, B_AFTER_AW_W
      if (arvalid) a_hit[15] = 1'b1;                       // AR_X
      if (rvalid ) begin a_hit[16] = 1'b1; a_hit[18] = 1'b1; a_hit[20] = 1'b1; end // R_X, R_RESP, R_AFTER_AR
      if (awvalid && awready && wvalid && wready)    c_hit[5] = 1'b1; // AW_W_SAME
      if (wvalid && wready && !(awvalid && awready) &&
          (aw_cnt == w_cnt))                         c_hit[6] = 1'b1; // W_BEFORE_AW
      if (awvalid && awready && arvalid && arready)  c_hit[7] = 1'b1; // RD_WR_SAME
    end
  end

  final $display("[SVA_HIT] %s assert=%0d/21 cover=%0d/8 A=%b C=%b",
                 NAME, $countones(a_hit), $countones(c_hit), a_hit, c_hit);

endmodule : axil_protocol_checker
