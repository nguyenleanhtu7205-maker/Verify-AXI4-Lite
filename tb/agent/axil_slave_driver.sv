//==============================================================================
// File        : axil_slave_driver.sv
// Description : Reactive AXI4-Lite slave (responder) with a sparse memory
//               model. Used to emulate the 4 peripherals connected to the
//               interconnect master ports.
//               - Random READY delays, either READY-before-VALID or
//                 VALID-before-READY (controlled by cfg.ready_first_pct).
//               - AW and W are accepted independently (W may arrive first).
//               - Random BVALID / RVALID latency.
//               - Optional SLVERR window (cfg.err_en / err_lo / err_hi).
//                 A write that gets SLVERR does not modify the memory.
//==============================================================================
class axil_slave_driver extends uvm_component;
  `uvm_component_utils(axil_slave_driver)

  axil_agent_cfg   cfg;
  virtual axil_if  vif;

  // Sparse memory: word address -> data
  bit [31:0]       mem [bit [31:0]];

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg == null) `uvm_fatal("NOCFG", "axil_slave_driver: cfg is null")
    vif = cfg.vif;
  endfunction

  function bit [31:0] mem_read(bit [31:0] addr);
    bit [31:0] wa = {addr[31:2], 2'b00};
    return mem.exists(wa) ? mem[wa] : mem_init_value(wa);
  endfunction

  function void mem_write(bit [31:0] addr, bit [31:0] data, bit [3:0] strb);
    bit [31:0] wa  = {addr[31:2], 2'b00};
    bit [31:0] cur = mem_read(wa);
    for (int b = 0; b < 4; b++)
      if (strb[b]) cur[b*8 +: 8] = data[b*8 +: 8];
    mem[wa] = cur;
  endfunction

  function int unsigned rand_range(int unsigned lo, int unsigned hi);
    if (hi <= lo) return lo;
    return $urandom_range(hi, lo);
  endfunction

  task run_phase(uvm_phase phase);
    reset_signals();
    forever begin
      @(posedge vif.aresetn);
      fork
        write_loop();
        read_loop();
        @(negedge vif.aresetn);
      join_any
      disable fork;
      reset_signals();
    end
  endtask

  task reset_signals();
    vif.awready <= 1'b0;
    vif.wready  <= 1'b0;
    vif.bvalid  <= 1'b0; vif.bresp <= 2'b00;
    vif.arready <= 1'b0;
    vif.rvalid  <= 1'b0; vif.rresp <= 2'b00; vif.rdata <= '0;
  endtask

  //--------------------------------------------------------------------------
  // Generic "accept one beat" helper for AW / W / AR:
  //   ready_first = 1 : raise READY after a delay, then wait for VALID
  //   ready_first = 0 : wait for VALID, then raise READY after a delay
  //--------------------------------------------------------------------------
  task accept_aw(output bit [31:0] addr, output bit [2:0] prot);
    int unsigned d = rand_range(cfg.awready_dly_min, cfg.awready_dly_max);
    if ($urandom_range(99, 0) < cfg.ready_first_pct) begin
      repeat (d) @(vif.slv_cb);
      vif.awready <= 1'b1;
      do @(vif.slv_cb); while (vif.slv_cb.awvalid !== 1'b1);
    end else begin
      do @(vif.slv_cb); while (vif.slv_cb.awvalid !== 1'b1);
      repeat (d) @(vif.slv_cb);
      vif.awready <= 1'b1;
      @(vif.slv_cb);
    end
    addr = vif.slv_cb.awaddr;
    prot = vif.slv_cb.awprot;
    vif.awready <= 1'b0;
  endtask

  task accept_w(output bit [31:0] data, output bit [3:0] strb);
    int unsigned d = rand_range(cfg.wready_dly_min, cfg.wready_dly_max);
    if ($urandom_range(99, 0) < cfg.ready_first_pct) begin
      repeat (d) @(vif.slv_cb);
      vif.wready <= 1'b1;
      do @(vif.slv_cb); while (vif.slv_cb.wvalid !== 1'b1);
    end else begin
      do @(vif.slv_cb); while (vif.slv_cb.wvalid !== 1'b1);
      repeat (d) @(vif.slv_cb);
      vif.wready <= 1'b1;
      @(vif.slv_cb);
    end
    data = vif.slv_cb.wdata;
    strb = vif.slv_cb.wstrb;
    vif.wready <= 1'b0;
  endtask

  task accept_ar(output bit [31:0] addr, output bit [2:0] prot);
    int unsigned d = rand_range(cfg.arready_dly_min, cfg.arready_dly_max);
    if ($urandom_range(99, 0) < cfg.ready_first_pct) begin
      repeat (d) @(vif.slv_cb);
      vif.arready <= 1'b1;
      do @(vif.slv_cb); while (vif.slv_cb.arvalid !== 1'b1);
    end else begin
      do @(vif.slv_cb); while (vif.slv_cb.arvalid !== 1'b1);
      repeat (d) @(vif.slv_cb);
      vif.arready <= 1'b1;
      @(vif.slv_cb);
    end
    addr = vif.slv_cb.araddr;
    prot = vif.slv_cb.arprot;
    vif.arready <= 1'b0;
  endtask

  //--------------------------------------------------------------------------
  task write_loop();
    forever begin
      bit [31:0] addr, data;
      bit [2:0]  prot;
      bit [3:0]  strb;
      bit [1:0]  resp;
      fork
        accept_aw(addr, prot);
        accept_w(data, strb);
      join
      resp = cfg.is_err_addr(addr) ? AXI_SLVERR : AXI_OKAY;
      if (resp == AXI_OKAY) mem_write(addr, data, strb);
      `uvm_info("SLV", $sformatf("S%0d write addr=0x%08h data=0x%08h strb=%04b resp=%0d",
                                 cfg.id, addr, data, strb, resp), UVM_HIGH)
      repeat (rand_range(cfg.bvalid_dly_min, cfg.bvalid_dly_max)) @(vif.slv_cb);
      vif.bresp  <= resp;
      vif.bvalid <= 1'b1;
      do @(vif.slv_cb); while (vif.slv_cb.bready !== 1'b1);
      vif.bvalid <= 1'b0;
    end
  endtask

  task read_loop();
    forever begin
      bit [31:0] addr, data;
      bit [2:0]  prot;
      bit [1:0]  resp;
      accept_ar(addr, prot);
      resp = cfg.is_err_addr(addr) ? AXI_SLVERR : AXI_OKAY;
      data = (resp == AXI_OKAY) ? mem_read(addr) : 32'hDEAD_BEEF;
      `uvm_info("SLV", $sformatf("S%0d read  addr=0x%08h data=0x%08h resp=%0d",
                                 cfg.id, addr, data, resp), UVM_HIGH)
      repeat (rand_range(cfg.rvalid_dly_min, cfg.rvalid_dly_max)) @(vif.slv_cb);
      vif.rdata  <= data;
      vif.rresp  <= resp;
      vif.rvalid <= 1'b1;
      do @(vif.slv_cb); while (vif.slv_cb.rready !== 1'b1);
      vif.rvalid <= 1'b0;
    end
  endtask

endclass : axil_slave_driver
