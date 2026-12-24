//==============================================================================
// File        : axil_slave_bfm.sv
// Description : Lightweight AXI4-Lite slave memory model for the non-UVM
//               sanity testbench (runs on any simulator, incl. Icarus).
//               - Random READY on AW / W / AR (may be high before VALID)
//               - Random BVALID / RVALID latency
//               - SLVERR for offsets in [ERR_LO:ERR_HI] when ERR_EN = 1
//               - Counts accepted transactions and records the last address
//                 so the testbench can check routing.
//==============================================================================
`timescale 1ns/1ps

module axil_slave_bfm #(
  parameter integer      ID      = 0,
  parameter [31:0]       BASE    = 32'h0,
  parameter [31:0]       MASK    = 32'hFFFF_F000,
  parameter integer      WORDS   = 1024,       // memory depth (words)
  parameter              ERR_EN  = 0,
  parameter [31:0]       ERR_LO  = 32'h0,
  parameter [31:0]       ERR_HI  = 32'h0,
  parameter integer      RDY_PCT = 60          // % chance READY is high per cycle
)(
  input  wire        aclk,
  input  wire        aresetn,
  input  wire [31:0] awaddr,
  input  wire [2:0]  awprot,
  input  wire        awvalid,
  output reg         awready,
  input  wire [31:0] wdata,
  input  wire [3:0]  wstrb,
  input  wire        wvalid,
  output reg         wready,
  output reg  [1:0]  bresp,
  output reg         bvalid,
  input  wire        bready,
  input  wire [31:0] araddr,
  input  wire [2:0]  arprot,
  input  wire        arvalid,
  output reg         arready,
  output reg  [31:0] rdata,
  output reg  [1:0]  rresp,
  output reg         rvalid,
  input  wire        rready
);

  reg [31:0] mem [0:WORDS-1];

  // statistics / routing observation
  integer    wr_cnt, rd_cnt;
  reg [31:0] last_wr_addr, last_rd_addr;

  // write path state
  reg        aw_got, w_got;
  reg [31:0] aw_addr_q, w_data_q;
  reg [3:0]  w_strb_q;
  integer    b_dly;
  // read path state
  reg        ar_got;
  reg [31:0] ar_addr_q;
  integer    r_dly;

  integer i;

  function [31:0] init_value(input [31:0] a);
    init_value = {a[31:2], 2'b00} ^ 32'hA5A5_5A5A;
  endfunction

  function is_err(input [31:0] a);
    reg [31:0] off;
    begin
      off    = a & ~MASK;
      is_err = (ERR_EN != 0) && (off >= ERR_LO) && (off <= ERR_HI);
    end
  endfunction

  function integer widx(input [31:0] a);
    widx = ((a & ~MASK) >> 2) % WORDS;
  endfunction

  function rnd_rdy(input dummy);
    rnd_rdy = (($random & 32'h7FFF_FFFF) % 100) < RDY_PCT;
  endfunction

  initial begin
    for (i = 0; i < WORDS; i = i + 1) mem[i] = init_value(BASE + 4*i);
    wr_cnt = 0; rd_cnt = 0;
    last_wr_addr = 32'hFFFF_FFFF; last_rd_addr = 32'hFFFF_FFFF;
  end

  //--------------------------------------------------------------- write path
  always @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      awready <= 1'b0; wready <= 1'b0; bvalid <= 1'b0; bresp <= 2'b00;
      aw_got  <= 1'b0; w_got  <= 1'b0; b_dly  <= 0;
    end else begin
      // AW accept
      if (awvalid && awready) begin
        aw_got <= 1'b1; aw_addr_q <= awaddr; awready <= 1'b0;
      end else
        awready <= !aw_got && !bvalid && rnd_rdy(0);
      // W accept
      if (wvalid && wready) begin
        w_got <= 1'b1; w_data_q <= wdata; w_strb_q <= wstrb; wready <= 1'b0;
      end else
        wready <= !w_got && !bvalid && rnd_rdy(0);
      // Response
      if (aw_got && w_got && !bvalid) begin
        if (b_dly == 0) begin
          if (is_err(aw_addr_q)) bresp <= 2'b10;
          else begin
            bresp <= 2'b00;
            if (w_strb_q[0]) mem[widx(aw_addr_q)][7:0]   <= w_data_q[7:0];
            if (w_strb_q[1]) mem[widx(aw_addr_q)][15:8]  <= w_data_q[15:8];
            if (w_strb_q[2]) mem[widx(aw_addr_q)][23:16] <= w_data_q[23:16];
            if (w_strb_q[3]) mem[widx(aw_addr_q)][31:24] <= w_data_q[31:24];
          end
          bvalid       <= 1'b1;
          wr_cnt       <= wr_cnt + 1;
          last_wr_addr <= aw_addr_q;
          b_dly        <= ($random & 32'h7FFF_FFFF) % 4;
        end else
          b_dly <= b_dly - 1;
      end
      if (bvalid && bready) begin
        bvalid <= 1'b0; aw_got <= 1'b0; w_got <= 1'b0;
      end
    end
  end

  //--------------------------------------------------------------- read path
  always @(posedge aclk or negedge aresetn) begin
    if (!aresetn) begin
      arready <= 1'b0; rvalid <= 1'b0; rresp <= 2'b00; rdata <= 32'h0;
      ar_got  <= 1'b0; r_dly  <= 0;
    end else begin
      if (arvalid && arready) begin
        ar_got <= 1'b1; ar_addr_q <= araddr; arready <= 1'b0;
      end else
        arready <= !ar_got && rnd_rdy(0);
      if (ar_got && !rvalid) begin
        if (r_dly == 0) begin
          if (is_err(ar_addr_q)) begin
            rresp <= 2'b10; rdata <= 32'hDEAD_BEEF;
          end else begin
            rresp <= 2'b00; rdata <= mem[widx(ar_addr_q)];
          end
          rvalid       <= 1'b1;
          rd_cnt       <= rd_cnt + 1;
          last_rd_addr <= ar_addr_q;
          r_dly        <= ($random & 32'h7FFF_FFFF) % 4;
        end else
          r_dly <= r_dly - 1;
      end
      if (rvalid && rready) begin
        rvalid <= 1'b0; ar_got <= 1'b0;
      end
    end
  end

endmodule
