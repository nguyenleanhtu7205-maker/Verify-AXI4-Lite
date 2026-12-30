//==============================================================================
// File        : axil_master_driver.sv
// Description : AXI4-Lite master driver.
//               - Write and read paths run in parallel threads, so a read can
//                 be in flight while a write is in flight (AXI channels are
//                 independent). Each path carries one transaction at a time.
//               - AW and W are driven by two parallel sub-threads with their
//                 own start delay -> AW-before-W, W-before-AW and same-cycle
//                 cases are all generated.
//               - BREADY / RREADY can be delayed to create back-pressure.
//               - item.done is set when the response handshake completes;
//                 sequences may wait on it for blocking behaviour.
//==============================================================================
class axil_master_driver extends uvm_driver #(axil_item);
  `uvm_component_utils(axil_master_driver)

  axil_agent_cfg   cfg;
  virtual axil_if  vif;

  semaphore        wr_sem;
  semaphore        rd_sem;
  semaphore        b_sem;     // one response phase at a time (early_addr)
  semaphore        r_sem;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg == null) `uvm_fatal("NOCFG", "axil_master_driver: cfg is null")
    vif    = cfg.vif;
    wr_sem = new(1);
    rd_sem = new(1);
    b_sem  = new(1);
    r_sem  = new(1);
  endfunction

  task run_phase(uvm_phase phase);
    reset_signals();
    @(posedge vif.aresetn);
    repeat (2) @(vif.mst_cb);

    forever begin
      axil_item req;
      seq_item_port.get_next_item(req);
      `uvm_info("DRV", {"start ", req.convert2string()}, UVM_HIGH)
      if (req.kind == AXIL_WRITE) begin
        wr_sem.get(1);
        fork
          automatic axil_item t = req;
          automatic bit early = cfg.early_addr;
          begin drive_write(t, early); if (!early) wr_sem.put(1); end
        join_none
      end else begin
        rd_sem.get(1);
        fork
          automatic axil_item t = req;
          automatic bit early = cfg.early_addr;
          begin drive_read(t, early); if (!early) rd_sem.put(1); end
        join_none
      end
      seq_item_port.item_done();
    end
  endtask

  task reset_signals();
    vif.awvalid <= 1'b0; vif.awaddr <= '0; vif.awprot <= '0;
    vif.wvalid  <= 1'b0; vif.wdata  <= '0; vif.wstrb  <= '0;
    vif.bready  <= 1'b0;
    vif.arvalid <= 1'b0; vif.araddr <= '0; vif.arprot <= '0;
    vif.rready  <= 1'b0;
  endtask

  //--------------------------------------------------------------------------
  task drive_write(axil_item t, bit early);
    fork
      // ---- AW channel
      begin
        repeat (t.aw_delay) @(vif.mst_cb);
        vif.awaddr  <= t.addr;
        vif.awprot  <= t.prot;
        vif.awvalid <= 1'b1;
        do @(vif.mst_cb); while (vif.mst_cb.awready !== 1'b1);
        vif.awvalid <= 1'b0;
      end
      // ---- W channel
      begin
        repeat (t.w_delay) @(vif.mst_cb);
        vif.wdata  <= t.data;
        vif.wstrb  <= t.strb;
        vif.wvalid <= 1'b1;
        do @(vif.mst_cb); while (vif.mst_cb.wready !== 1'b1);
        vif.wvalid <= 1'b0;
      end
    join
    if (early) wr_sem.put(1);        // next write may present AW/W now
    // ---- B channel
    b_sem.get(1);
    repeat (t.bready_delay) @(vif.mst_cb);
    vif.bready <= 1'b1;
    do @(vif.mst_cb); while (vif.mst_cb.bvalid !== 1'b1);
    t.resp = vif.mst_cb.bresp;
    vif.bready <= 1'b0;
    b_sem.put(1);
    t.done = 1'b1;
    `uvm_info("DRV", {"done  ", t.convert2string()}, UVM_HIGH)
  endtask

  //--------------------------------------------------------------------------
  task drive_read(axil_item t, bit early);
    // ---- AR channel
    repeat (t.ar_delay) @(vif.mst_cb);
    vif.araddr  <= t.addr;
    vif.arprot  <= t.prot;
    vif.arvalid <= 1'b1;
    do @(vif.mst_cb); while (vif.mst_cb.arready !== 1'b1);
    vif.arvalid <= 1'b0;
    if (early) rd_sem.put(1);        // next read may present AR now
    // ---- R channel
    r_sem.get(1);
    repeat (t.rready_delay) @(vif.mst_cb);
    vif.rready <= 1'b1;
    do @(vif.mst_cb); while (vif.mst_cb.rvalid !== 1'b1);
    t.data = vif.mst_cb.rdata;
    t.resp = vif.mst_cb.rresp;
    vif.rready <= 1'b0;
    r_sem.put(1);
    t.done = 1'b1;
    `uvm_info("DRV", {"done  ", t.convert2string()}, UVM_HIGH)
  endtask

endclass : axil_master_driver
