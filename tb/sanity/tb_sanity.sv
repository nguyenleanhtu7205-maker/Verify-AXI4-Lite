//==============================================================================
// File        : tb_sanity.sv
// Description : Non-UVM, self-checking sanity testbench for the AXI4-Lite
//               interconnect. It is meant as a quick "does the RTL work"
//               check that runs on any simulator (Xcelium, Questa, Icarus).
//               The full verification is done by the UVM testbench (tb_top).
//
//   Phase 1 : directed - region edges of every slave, holes (DECERR),
//             SLVERR windows of S1/S3, all 16 WSTRB patterns
//   Phase 2 : constrained-random sequential traffic with random delays
//   Phase 3 : concurrent read + write threads on disjoint addresses
//
//   Checks  : response code, read data vs reference model, routing (exactly
//             the decoded slave saw the access, with the same address)
//
// Run     : xrun -sv ../rtl/axil_interconnect_1x4.sv axil_slave_bfm.sv tb_sanity.sv
//           iverilog -g2012 -o sanity.vvp <same files> && vvp sanity.vvp
//==============================================================================
`timescale 1ns/1ps

module tb_sanity;

  //--------------------------------------------------------------- params
  localparam [31:0] S0_BASE = 32'h0000_0000, S0_MASK = 32'hFFFF_F000;
  localparam [31:0] S1_BASE = 32'h0000_1000, S1_MASK = 32'hFFFF_F000;
  localparam [31:0] S2_BASE = 32'h0001_0000, S2_MASK = 32'hFFFF_0000;
  localparam [31:0] S3_BASE = 32'h8000_0000, S3_MASK = 32'hFFFF_FF00;
  localparam integer REF_WORDS = 16384;         // per slave in the ref model

  integer N_RANDOM = 2000;
  integer N_CONC   = 400;

  //--------------------------------------------------------------- clock/reset
  reg aclk = 1'b0;
  reg aresetn = 1'b0;
  always #5 aclk = ~aclk;

  //--------------------------------------------------------------- upstream
  reg  [31:0] awaddr;  reg [2:0] awprot;  reg awvalid;  wire awready;
  reg  [31:0] wdata;   reg [3:0] wstrb;   reg wvalid;   wire wready;
  wire [1:0]  bresp;   wire bvalid;       reg bready;
  reg  [31:0] araddr;  reg [2:0] arprot;  reg arvalid;  wire arready;
  wire [31:0] rdata;   wire [1:0] rresp;  wire rvalid;  reg rready;

  //--------------------------------------------------------------- downstream
  wire [127:0] m_awaddr, m_wdata, m_araddr, m_rdata;
  wire [11:0]  m_awprot, m_arprot;
  wire [15:0]  m_wstrb;
  wire [7:0]   m_bresp, m_rresp;
  wire [3:0]   m_awvalid, m_awready, m_wvalid, m_wready, m_bvalid, m_bready;
  wire [3:0]   m_arvalid, m_arready, m_rvalid, m_rready;

  axil_interconnect_1x4 #(
`ifndef DUT_DEFAULT_MAP
    .SLV_BASE({S3_BASE, S2_BASE, S1_BASE, S0_BASE}),
    .SLV_MASK({S3_MASK, S2_MASK, S1_MASK, S0_MASK}),
`endif
    .NUM_SLV(4)
  ) dut (
    .aclk(aclk), .aresetn(aresetn),
    .s_axil_awaddr(awaddr), .s_axil_awprot(awprot), .s_axil_awvalid(awvalid), .s_axil_awready(awready),
    .s_axil_wdata(wdata), .s_axil_wstrb(wstrb), .s_axil_wvalid(wvalid), .s_axil_wready(wready),
    .s_axil_bresp(bresp), .s_axil_bvalid(bvalid), .s_axil_bready(bready),
    .s_axil_araddr(araddr), .s_axil_arprot(arprot), .s_axil_arvalid(arvalid), .s_axil_arready(arready),
    .s_axil_rdata(rdata), .s_axil_rresp(rresp), .s_axil_rvalid(rvalid), .s_axil_rready(rready),
    .m_axil_awaddr(m_awaddr), .m_axil_awprot(m_awprot), .m_axil_awvalid(m_awvalid), .m_axil_awready(m_awready),
    .m_axil_wdata(m_wdata), .m_axil_wstrb(m_wstrb), .m_axil_wvalid(m_wvalid), .m_axil_wready(m_wready),
    .m_axil_bresp(m_bresp), .m_axil_bvalid(m_bvalid), .m_axil_bready(m_bready),
    .m_axil_araddr(m_araddr), .m_axil_arprot(m_arprot), .m_axil_arvalid(m_arvalid), .m_axil_arready(m_arready),
    .m_axil_rdata(m_rdata), .m_axil_rresp(m_rresp), .m_axil_rvalid(m_rvalid), .m_axil_rready(m_rready)
  );

  // Four slave models (S1 and S3 have a SLVERR window)
  `define SLV_PORTS(i) \
    .aclk(aclk), .aresetn(aresetn), \
    .awaddr(m_awaddr[i*32 +: 32]), .awprot(m_awprot[i*3 +: 3]), .awvalid(m_awvalid[i]), .awready(m_awready[i]), \
    .wdata(m_wdata[i*32 +: 32]), .wstrb(m_wstrb[i*4 +: 4]), .wvalid(m_wvalid[i]), .wready(m_wready[i]), \
    .bresp(m_bresp[i*2 +: 2]), .bvalid(m_bvalid[i]), .bready(m_bready[i]), \
    .araddr(m_araddr[i*32 +: 32]), .arprot(m_arprot[i*3 +: 3]), .arvalid(m_arvalid[i]), .arready(m_arready[i]), \
    .rdata(m_rdata[i*32 +: 32]), .rresp(m_rresp[i*2 +: 2]), .rvalid(m_rvalid[i]), .rready(m_rready[i])

  axil_slave_bfm #(.ID(0), .BASE(S0_BASE), .MASK(S0_MASK), .WORDS(1024))  u_s0 (`SLV_PORTS(0));
  axil_slave_bfm #(.ID(1), .BASE(S1_BASE), .MASK(S1_MASK), .WORDS(1024),
                   .ERR_EN(1), .ERR_LO(32'hF00), .ERR_HI(32'hFFF))         u_s1 (`SLV_PORTS(1));
  axil_slave_bfm #(.ID(2), .BASE(S2_BASE), .MASK(S2_MASK), .WORDS(16384)) u_s2 (`SLV_PORTS(2));
  axil_slave_bfm #(.ID(3), .BASE(S3_BASE), .MASK(S3_MASK), .WORDS(64),
                   .ERR_EN(1), .ERR_LO(32'h0F0), .ERR_HI(32'h0FF))         u_s3 (`SLV_PORTS(3));

  //--------------------------------------------------------------- ref model
  reg [31:0] ref_mem [0:4*REF_WORDS-1];
  integer n_pass, n_fail, n_wr, n_rd, n_okay, n_slverr, n_decerr;
  integer i;

  function integer decode(input [31:0] a);
    if      ((a & S0_MASK) == S0_BASE) decode = 0;
    else if ((a & S1_MASK) == S1_BASE) decode = 1;
    else if ((a & S2_MASK) == S2_BASE) decode = 2;
    else if ((a & S3_MASK) == S3_BASE) decode = 3;
    else                               decode = 4;
  endfunction

  function [31:0] base_of(input integer s);
    case (s) 0: base_of = S0_BASE; 1: base_of = S1_BASE; 2: base_of = S2_BASE; default: base_of = S3_BASE; endcase
  endfunction
  function [31:0] mask_of(input integer s);
    case (s) 0: mask_of = S0_MASK; 1: mask_of = S1_MASK; 2: mask_of = S2_MASK; default: mask_of = S3_MASK; endcase
  endfunction
  function integer words_of(input integer s);
    case (s) 0: words_of = 1024; 1: words_of = 1024; 2: words_of = 16384; default: words_of = 64; endcase
  endfunction

  function integer ref_idx(input [31:0] a);
    integer s;
    begin
      s = decode(a);
      ref_idx = s * REF_WORDS + (((a & ~mask_of(s)) >> 2) % words_of(s));
    end
  endfunction

  function [1:0] exp_resp(input [31:0] a);
    reg [31:0] off;
    integer s;
    begin
      s   = decode(a);
      off = (s < 4) ? (a & ~mask_of(s)) : 0;
      if (s == 4)                                       exp_resp = 2'b11;
      else if (s == 1 && off >= 32'hF00 && off <= 32'hFFF) exp_resp = 2'b10;
      else if (s == 3 && off >= 32'h0F0 && off <= 32'h0FF) exp_resp = 2'b10;
      else                                              exp_resp = 2'b00;
    end
  endfunction

  function integer slv_wr_cnt(input integer s);
    case (s) 0: slv_wr_cnt = u_s0.wr_cnt; 1: slv_wr_cnt = u_s1.wr_cnt;
             2: slv_wr_cnt = u_s2.wr_cnt; default: slv_wr_cnt = u_s3.wr_cnt; endcase
  endfunction
  function integer slv_rd_cnt(input integer s);
    case (s) 0: slv_rd_cnt = u_s0.rd_cnt; 1: slv_rd_cnt = u_s1.rd_cnt;
             2: slv_rd_cnt = u_s2.rd_cnt; default: slv_rd_cnt = u_s3.rd_cnt; endcase
  endfunction
  function [31:0] slv_last_wr(input integer s);
    case (s) 0: slv_last_wr = u_s0.last_wr_addr; 1: slv_last_wr = u_s1.last_wr_addr;
             2: slv_last_wr = u_s2.last_wr_addr; default: slv_last_wr = u_s3.last_wr_addr; endcase
  endfunction
  function [31:0] slv_last_rd(input integer s);
    case (s) 0: slv_last_rd = u_s0.last_rd_addr; 1: slv_last_rd = u_s1.last_rd_addr;
             2: slv_last_rd = u_s2.last_rd_addr; default: slv_last_rd = u_s3.last_rd_addr; endcase
  endfunction

  task check(input cond, input [8*80-1:0] msg);
    begin
      if (cond) n_pass = n_pass + 1;
      else begin
        n_fail = n_fail + 1;
        $display("[%0t] ERROR: %0s", $time, msg);
      end
    end
  endtask

  //--------------------------------------------------------------- master BFM
  integer rnd_dly_max = 3;   // 0 = no random delays

  function integer rdly(input dummy);
    rdly = (rnd_dly_max == 0) ? 0 : (($random & 32'h7FFF_FFFF) % (rnd_dly_max + 1));
  endfunction

  task axi_write(input [31:0] a, input [31:0] d, input [3:0] s, input routing_chk);
    integer aw_d, w_d, b_d, t, c_before [0:3];
    reg [1:0] r;
    begin
      aw_d = rdly(0); w_d = rdly(0); b_d = rdly(0);
      for (t = 0; t < 4; t = t + 1) c_before[t] = slv_wr_cnt(t);
      fork
        begin
          repeat (aw_d) @(posedge aclk);
          awaddr <= a; awprot <= 3'b000; awvalid <= 1'b1;
          @(posedge aclk); while (!awready) @(posedge aclk);
          awvalid <= 1'b0;
        end
        begin
          repeat (w_d) @(posedge aclk);
          wdata <= d; wstrb <= s; wvalid <= 1'b1;
          @(posedge aclk); while (!wready) @(posedge aclk);
          wvalid <= 1'b0;
        end
      join
      repeat (b_d) @(posedge aclk);
      bready <= 1'b1;
      @(posedge aclk); while (!bvalid) @(posedge aclk);
      r = bresp;
      bready <= 1'b0;
      // ---- checks
      n_wr = n_wr + 1;
      check(r === exp_resp(a), "write response");
      if (r !== exp_resp(a))
        $display("        write @%h exp_resp=%0d got=%0d", a, exp_resp(a), r);
      if (r == 2'b00) n_okay = n_okay + 1; else if (r == 2'b10) n_slverr = n_slverr + 1; else n_decerr = n_decerr + 1;
      if (exp_resp(a) == 2'b00) begin
        if (s[0]) ref_mem[ref_idx(a)][7:0]   = d[7:0];
        if (s[1]) ref_mem[ref_idx(a)][15:8]  = d[15:8];
        if (s[2]) ref_mem[ref_idx(a)][23:16] = d[23:16];
        if (s[3]) ref_mem[ref_idx(a)][31:24] = d[31:24];
      end
      if (routing_chk) begin
        #1;
        for (t = 0; t < 4; t = t + 1) begin
          if (t == decode(a)) begin
            check(slv_wr_cnt(t) == c_before[t] + 1, "write routed to decoded slave");
            check(slv_last_wr(t) == a,              "write address forwarded unchanged");
          end else
            check(slv_wr_cnt(t) == c_before[t],     "write did not reach other slaves");
        end
      end
    end
  endtask

  task axi_read(input [31:0] a, input routing_chk);
    integer ar_d, r_d, t, c_before [0:3];
    reg [1:0]  r;
    reg [31:0] d, e;
    begin
      ar_d = rdly(0); r_d = rdly(0);
      for (t = 0; t < 4; t = t + 1) c_before[t] = slv_rd_cnt(t);
      repeat (ar_d) @(posedge aclk);
      araddr <= a; arprot <= 3'b000; arvalid <= 1'b1;
      @(posedge aclk); while (!arready) @(posedge aclk);
      arvalid <= 1'b0;
      repeat (r_d) @(posedge aclk);
      rready <= 1'b1;
      @(posedge aclk); while (!rvalid) @(posedge aclk);
      r = rresp; d = rdata;
      rready <= 1'b0;
      // ---- checks
      n_rd = n_rd + 1;
      check(r === exp_resp(a), "read response");
      if (r == 2'b00) n_okay = n_okay + 1; else if (r == 2'b10) n_slverr = n_slverr + 1; else n_decerr = n_decerr + 1;
      if (exp_resp(a) == 2'b00) begin
        e = ref_mem[ref_idx(a)];
        check(d === e, "read data matches reference model");
        if (d !== e) $display("        read @%h exp=%h got=%h", a, e, d);
      end else if (exp_resp(a) == 2'b11)
        check(d === 32'h0, "DECERR read returns zero");
      if (routing_chk) begin
        #1;
        for (t = 0; t < 4; t = t + 1) begin
          if (t == decode(a)) begin
            check(slv_rd_cnt(t) == c_before[t] + 1, "read routed to decoded slave");
            check(slv_last_rd(t) == a,              "read address forwarded unchanged");
          end else
            check(slv_rd_cnt(t) == c_before[t],     "read did not reach other slaves");
        end
      end
    end
  endtask

  //--------------------------------------------------------------- random addr
  function [31:0] rand_addr(input dummy);
    integer s;
    reg [31:0] r;
    begin
      s = ($random & 32'h7FFF_FFFF) % 10;
      r = $random;
      case (s)
        0, 1: rand_addr = S0_BASE | (r & ~S0_MASK & 32'hFFFF_FFFC);
        2, 3: rand_addr = S1_BASE | (r & ~S1_MASK & 32'hFFFF_FFFC);
        4, 5: rand_addr = S2_BASE | (r & 32'h0000_00FC);   // small window -> hits
        6, 7: rand_addr = S3_BASE | (r & ~S3_MASK & 32'hFFFF_FFFC);
        8:    rand_addr = S1_BASE | 32'hF00 | (r & 32'hFC); // SLVERR window
        default: rand_addr = 32'h0000_2000 | (r & 32'h0000_DFFC); // hole
      endcase
    end
  endfunction

  //--------------------------------------------------------------- main
  reg [31:0] a;
  integer k, st;
  reg [31:0] holes [0:5];

  initial begin
    if ($test$plusargs("VCD")) begin
      $dumpfile("tb_sanity.vcd");
      $dumpvars(0, tb_sanity);
    end
    n_pass = 0; n_fail = 0; n_wr = 0; n_rd = 0; n_okay = 0; n_slverr = 0; n_decerr = 0;
    for (i = 0; i < 4*REF_WORDS; i = i + 1) begin
      a = base_of(i / REF_WORDS) + 4*(i % REF_WORDS);
      ref_mem[i] = {a[31:2], 2'b00} ^ 32'hA5A5_5A5A;
    end
    awvalid = 0; wvalid = 0; bready = 0; arvalid = 0; rready = 0;
    awaddr = 0; wdata = 0; wstrb = 0; araddr = 0; awprot = 0; arprot = 0;
    holes[0] = 32'h0000_2000; holes[1] = 32'h0000_FFFC; holes[2] = 32'h0002_0000;
    holes[3] = 32'h7FFF_FFFC; holes[4] = 32'h8000_0100; holes[5] = 32'hFFFF_FFFC;

    repeat (5) @(posedge aclk);
    aresetn <= 1'b1;
    repeat (3) @(posedge aclk);

    //------------------------------------------------ Phase 1: directed
    $display("[%0t] Phase 1: directed tests", $time);
    rnd_dly_max = 0;
    for (k = 0; k < 4; k = k + 1) begin
      a = base_of(k);
      axi_write(a, 32'h1100_0000 + k, 4'hF, 1);                       axi_read(a, 1);
      a = base_of(k) + ((~mask_of(k)) + 1) - 4;                       // last word
      axi_write(a, 32'h22FF_0000 + k, 4'hF, 1);                       axi_read(a, 1);
      a = base_of(k) + (((~mask_of(k)) + 1) >> 1);                    // middle
      axi_write(a, 32'h3388_0000 + k, 4'hF, 1);                       axi_read(a, 1);
    end
    for (k = 0; k < 6; k = k + 1) begin
      axi_write(holes[k], 32'hDEC0_0000 + k, 4'hF, 1);
      axi_read(holes[k], 1);
    end
    for (k = 0; k < 4; k = k + 1)
      for (st = 0; st < 16; st = st + 1) begin
        a = base_of(k) + 32'h40 + 4*st;
        axi_write(a, 32'h0000_0000, 4'hF, 1);
        axi_write(a, 32'hA1B2_C3D4, st[3:0], 1);
        axi_read(a, 1);
      end
    if ($test$plusargs("VCD")) $dumpoff;

    //------------------------------------------------ Phase 2: random
    $display("[%0t] Phase 2: %0d random sequential transactions", $time, N_RANDOM);
    rnd_dly_max = 4;
    for (k = 0; k < N_RANDOM; k = k + 1) begin
      a = rand_addr(0);
      if ($random & 1) axi_write(a, $random, $random, 1);
      else             axi_read(a, 1);
    end

    //------------------------------------------------ Phase 3: concurrent
    $display("[%0t] Phase 3: %0d concurrent write/read pairs", $time, N_CONC);
    if ($test$plusargs("VCD")) $dumpon;
    fork
      begin : wr_thread
        integer j;
        for (j = 0; j < N_CONC; j = j + 1)
          axi_write(base_of(j % 4) + 8 * (($random & 32'h7FFF_FFFF) % 8), $random, 4'hF, 0);
      end
      begin : rd_thread
        integer j;
        for (j = 0; j < N_CONC; j = j + 1)
          axi_read(base_of((j + 1) % 4) + 8 * (($random & 32'h7FFF_FFFF) % 8) + 4, 0);
      end
    join

    repeat (10) @(posedge aclk);
    $display("");
    $display("==================== SANITY SUMMARY ====================");
    $display(" Writes / Reads            : %0d / %0d", n_wr, n_rd);
    $display(" OKAY / SLVERR / DECERR    : %0d / %0d / %0d", n_okay, n_slverr, n_decerr);
    $display(" S0..S3 writes             : %0d %0d %0d %0d", u_s0.wr_cnt, u_s1.wr_cnt, u_s2.wr_cnt, u_s3.wr_cnt);
    $display(" S0..S3 reads              : %0d %0d %0d %0d", u_s0.rd_cnt, u_s1.rd_cnt, u_s2.rd_cnt, u_s3.rd_cnt);
    $display(" Checks passed / failed    : %0d / %0d", n_pass, n_fail);
    if (n_fail == 0) $display(" *** SANITY TEST PASSED ***");
    else             $display(" *** SANITY TEST FAILED ***");
    $display("========================================================");
    $finish;
  end

  initial begin
    #20_000_000;
    $display("ERROR: watchdog timeout");
    $finish;
  end

endmodule
