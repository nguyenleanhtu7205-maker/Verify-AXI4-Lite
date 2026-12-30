//==============================================================================
// File        : axil_seq_lib.sv
// Description : Sequence library for the AXI4-Lite interconnect.
//
//   axil_base_seq        : helper tasks (write/read, blocking or not)
//   axil_smoke_seq       : write + read-back on every slave, one unmapped access
//   axil_decode_seq      : first/last/middle word of every region and the
//                          addresses just outside each region
//   axil_wstrb_seq       : all 16 WSTRB patterns on every slave
//   axil_random_seq      : constrained-random reads/writes
//   axil_concurrent_seq  : reads and writes in flight at the same time
//   axil_b2b_seq         : non-blocking back-to-back traffic, zero delays
//   axil_order_seq       : AW-before-W, W-before-AW, same-cycle AW/W
//   axil_error_seq       : SLVERR windows (S1, S3) and DECERR holes
//   axil_early_addr_seq  : next AW/AR presented before the previous response,
//                          so AWVALID/ARVALID have to wait for READY
//==============================================================================

//------------------------------------------------------------------------------
class axil_base_seq extends uvm_sequence #(axil_item);
  `uvm_object_utils(axil_base_seq)

  axil_item  inflight[$];
  // addresses already written, reused to make reads meaningful
  bit [31:0] wr_addrs[$];

  function new(string name = "axil_base_seq");
    super.new(name);
  endfunction

  // Send an item that has been fully set up by the caller
  task send(axil_item t, bit blocking = 1);
    start_item(t);
    finish_item(t);
    if (blocking) wait (t.done);
    else          inflight.push_back(t);
  endtask

  // Write with zero handshake delays unless 'rand_dly' is set
  task write(bit [31:0] addr, bit [31:0] data, bit [3:0] strb = 4'hF,
             bit blocking = 1, bit rand_dly = 0, bit [2:0] prot = 3'b000);
    axil_item t = axil_item::type_id::create("wr");
    if (!t.randomize() with { kind == AXIL_WRITE; })
      `uvm_fatal("RAND", "write item randomization failed")
    t.addr = addr; t.data = data; t.strb = strb; t.prot = prot;
    if (!rand_dly) begin
      t.aw_delay = 0; t.w_delay = 0; t.bready_delay = 0;
    end
    wr_addrs.push_back(addr);
    send(t, blocking);
  endtask

  task read(bit [31:0] addr, bit blocking = 1, bit rand_dly = 0,
            bit [2:0] prot = 3'b000);
    axil_item t = axil_item::type_id::create("rd");
    if (!t.randomize() with { kind == AXIL_READ; })
      `uvm_fatal("RAND", "read item randomization failed")
    t.addr = addr; t.prot = prot;
    if (!rand_dly) begin
      t.ar_delay = 0; t.rready_delay = 0;
    end
    send(t, blocking);
  endtask

  // Wait until every non-blocking item has completed
  task wait_all();
    foreach (inflight[i]) wait (inflight[i].done);
    inflight.delete();
  endtask

  task body();
  endtask

endclass : axil_base_seq

//------------------------------------------------------------------------------
class axil_smoke_seq extends axil_base_seq;
  `uvm_object_utils(axil_smoke_seq)
  function new(string name = "axil_smoke_seq"); super.new(name); endfunction

  task body();
    for (int s = 0; s < AXIL_NUM_SLV; s++) begin
      bit [31:0] base = slv_base(s);
      write(base + 32'h0, 32'h1000_0000 + s);
      write(base + 32'h4, 32'hCAFE_0000 + s);
      read (base + 32'h0);
      read (base + 32'h4);
      read (base + 32'h8);          // never written -> init pattern
    end
    write(32'h0000_2000, 32'hBAD0_BAD0); // unmapped -> DECERR
    read (32'h0000_2000);
  endtask
endclass : axil_smoke_seq

//------------------------------------------------------------------------------
class axil_decode_seq extends axil_base_seq;
  `uvm_object_utils(axil_decode_seq)
  function new(string name = "axil_decode_seq"); super.new(name); endfunction

  task body();
    bit [31:0] holes[$] = '{32'h0000_2000, 32'h0000_FFFC, 32'h0002_0000,
                            32'h0FFF_FFFC, 32'h7FFF_FFFC, 32'h8000_0100,
                            32'hC000_0000, 32'hFFFF_FFFC};
    for (int s = 0; s < AXIL_NUM_SLV; s++) begin
      bit [31:0] base = slv_base(s);
      bit [31:0] last = base + slv_size(s) - 4;
      bit [31:0] mid  = base + (slv_size(s) / 2);
      write(base, {8'h5A, 8'(s), 16'h0000});
      write(mid,  {8'h5A, 8'(s), 16'h8888});
      write(last, {8'h5A, 8'(s), 16'hFFFF});
      read(base); read(mid); read(last);
      // byte addresses inside the first word (unaligned address, full strobe)
      read(base + 1); read(base + 2); read(base + 3);
      // just outside the region (may be another slave or a hole)
      read(base + slv_size(s));
      if (base != 0) read(base - 4);
    end
    foreach (holes[i]) begin
      write(holes[i], 32'hDEC0_0000 + i);
      read (holes[i]);
    end
  endtask
endclass : axil_decode_seq

//------------------------------------------------------------------------------
class axil_wstrb_seq extends axil_base_seq;
  `uvm_object_utils(axil_wstrb_seq)
  function new(string name = "axil_wstrb_seq"); super.new(name); endfunction

  task body();
    for (int s = 0; s < AXIL_NUM_SLV; s++) begin
      bit [31:0] a = slv_base(s) + 32'h40;
      for (int st = 0; st < 16; st++) begin
        write(a, 32'h0000_0000);              // clear
        write(a, 32'hA1B2_C3D4, st[3:0]);     // partial write
        read(a);                              // check merged bytes
        a += 4;
      end
    end
  endtask
endclass : axil_wstrb_seq

//------------------------------------------------------------------------------
class axil_random_seq extends axil_base_seq;
  `uvm_object_utils(axil_random_seq)

  int unsigned num_txn     = 400;
  int unsigned reuse_pct   = 60;   // % of reads that hit a written address
  bit          blocking    = 1;
  bit          heavy_bp    = 0;    // master always delays BREADY/RREADY

  function new(string name = "axil_random_seq"); super.new(name); endfunction

  task body();
    repeat (num_txn) begin
      axil_item t = axil_item::type_id::create("t");
      if (!t.randomize() with { kind dist { AXIL_WRITE := 50, AXIL_READ := 50 };
                                heavy_bp -> (bready_delay inside {[1:8]} &&
                                             rready_delay inside {[1:8]}); })
        `uvm_fatal("RAND", "random item randomization failed")
      if (t.kind == AXIL_WRITE)
        wr_addrs.push_back(t.addr);
      else if (wr_addrs.size() > 0 && $urandom_range(99, 0) < reuse_pct)
        t.addr = wr_addrs[$urandom_range(wr_addrs.size()-1, 0)];
      send(t, blocking);
    end
    wait_all();
  endtask
endclass : axil_random_seq

//------------------------------------------------------------------------------
// Reads and writes overlap in time. The write set (even words) and the read
// set (odd words) are disjoint so that the reference model stays exact.
//------------------------------------------------------------------------------
class axil_concurrent_seq extends axil_base_seq;
  `uvm_object_utils(axil_concurrent_seq)

  int unsigned num_pairs = 200;

  function new(string name = "axil_concurrent_seq"); super.new(name); endfunction

  task body();
    // pre-load the odd words that will be read
    for (int s = 0; s < AXIL_NUM_SLV; s++)
      for (int w = 0; w < 8; w++)
        write(slv_base(s) + 8*w + 4, $urandom);

    repeat (num_pairs) begin
      axil_item wr = axil_item::type_id::create("wr");
      axil_item rd = axil_item::type_id::create("rd");
      int sw = $urandom_range(AXIL_NUM_SLV-1, 0);
      int sr = $urandom_range(AXIL_NUM_SLV-1, 0);
      if (!wr.randomize() with { kind == AXIL_WRITE; })
        `uvm_fatal("RAND", "randomization failed")
      if (!rd.randomize() with { kind == AXIL_READ; })
        `uvm_fatal("RAND", "randomization failed")
      wr.addr = slv_base(sw) + 8 * $urandom_range(7, 0);       // even word
      rd.addr = slv_base(sr) + 8 * $urandom_range(7, 0) + 4;   // odd word
      send(wr, 0);
      send(rd, 0);
    end
    wait_all();
  endtask
endclass : axil_concurrent_seq

//------------------------------------------------------------------------------
class axil_b2b_seq extends axil_base_seq;
  `uvm_object_utils(axil_b2b_seq)

  int unsigned num_txn = 300;

  function new(string name = "axil_b2b_seq"); super.new(name); endfunction

  task body();
    // back-to-back writes then back-to-back reads of the same addresses
    bit [31:0] addrs[$];
    repeat (num_txn) begin
      int s = $urandom_range(AXIL_NUM_SLV-1, 0);
      addrs.push_back(slv_base(s) + 4 * $urandom_range(63, 0));
    end
    foreach (addrs[i]) write(addrs[i], $urandom, 4'hF, 0);
    wait_all();
    foreach (addrs[i]) read(addrs[i], 0);
    wait_all();
  endtask
endclass : axil_b2b_seq

//------------------------------------------------------------------------------
class axil_order_seq extends axil_base_seq;
  `uvm_object_utils(axil_order_seq)
  function new(string name = "axil_order_seq"); super.new(name); endfunction

  task body();
    int unsigned aw_d[$] = '{0, 0, 3, 0, 6, 1, 2};
    int unsigned w_d [$] = '{0, 3, 0, 6, 0, 1, 2};
    for (int s = 0; s < AXIL_NUM_SLV; s++) begin
      foreach (aw_d[i]) begin
        axil_item t = axil_item::type_id::create("t");
        if (!t.randomize() with { kind == AXIL_WRITE; strb == 4'hF; })
          `uvm_fatal("RAND", "randomization failed")
        t.addr     = slv_base(s) + 32'h20 + 4*i;   // inside every region
        t.aw_delay = aw_d[i];
        t.w_delay  = w_d[i];
        send(t, 1);
        read(t.addr);
      end
    end
  endtask
endclass : axil_order_seq

//------------------------------------------------------------------------------
class axil_error_seq extends axil_base_seq;
  `uvm_object_utils(axil_error_seq)

  axil_env_cfg env_cfg;

  function new(string name = "axil_error_seq"); super.new(name); endfunction

  task body();
    if (env_cfg == null) `uvm_fatal("NOCFG", "axil_error_seq needs env_cfg")
    for (int s = 0; s < AXIL_NUM_SLV; s++) begin
      axil_agent_cfg c = env_cfg.slv_cfg[s];
      if (!c.err_en) continue;
      // edges of the error window and the words just around it
      write(slv_base(s) + c.err_lo,     32'hE000_0000 + s);
      write(slv_base(s) + c.err_hi - 3, 32'hE100_0000 + s);
      read (slv_base(s) + c.err_lo);
      read (slv_base(s) + c.err_hi - 3);
      if (c.err_lo >= 4) begin
        write(slv_base(s) + c.err_lo - 4, 32'h0C0C_0000 + s);   // OKAY
        read (slv_base(s) + c.err_lo - 4);
      end
    end
    // DECERR holes with random delays
    repeat (20) begin
      axil_item t = axil_item::type_id::create("t");
      if (!t.randomize() with { target == AXIL_NUM_SLV; })
        `uvm_fatal("RAND", "randomization failed")
      send(t, 1);
    end
    // then a random mix that hits the error windows often
    repeat (200) begin
      axil_item t = axil_item::type_id::create("t");
      t.c_target.constraint_mode(0);
      if (!t.randomize() with { target inside {[0:4]};
                                target dist {0 := 5, 1 := 40, 2 := 5, 3 := 40, 4 := 10}; })
        `uvm_fatal("RAND", "randomization failed")
      // pull half of the S1/S3 accesses into the error window
      if (t.target inside {1, 3} && $urandom_range(1, 0)) begin
        axil_agent_cfg c = env_cfg.slv_cfg[t.target];
        if (c.err_en)
          t.addr = slv_base(t.target) + c.err_lo + 4 * $urandom_range((c.err_hi - c.err_lo) / 4, 0);
      end
      send(t, 1);
    end
  endtask
endclass : axil_error_seq

//------------------------------------------------------------------------------
class axil_early_addr_seq extends axil_base_seq;
  `uvm_object_utils(axil_early_addr_seq)

  axil_env_cfg env_cfg;
  int unsigned num_txn = 200;      // writes, then the same number of reads

  function new(string name = "axil_early_addr_seq"); super.new(name); endfunction

  task body();
    if (env_cfg == null) `uvm_fatal("NOCFG", "axil_early_addr_seq needs env_cfg")
    env_cfg.mst_cfg.early_addr = 1;
    repeat (num_txn) begin
      axil_item t = axil_item::type_id::create("t");
      if (!t.randomize() with { kind == AXIL_WRITE; aw_delay <= 2; w_delay <= 2; })
        `uvm_fatal("RAND", "randomization failed")
      wr_addrs.push_back(t.addr);
      send(t, 0);
    end
    wait_all();                    // no read/write overlap on the same word
    foreach (wr_addrs[i]) begin
      axil_item t = axil_item::type_id::create("t");
      if (!t.randomize() with { kind == AXIL_READ; ar_delay <= 2; })
        `uvm_fatal("RAND", "randomization failed")
      t.addr = wr_addrs[i];
      send(t, 0);
    end
    wait_all();
    env_cfg.mst_cfg.early_addr = 0;
  endtask
endclass : axil_early_addr_seq
