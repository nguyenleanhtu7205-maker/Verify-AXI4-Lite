//==============================================================================
// File        : axil_monitor.sv
// Description : Passive AXI4-Lite monitor. Rebuilds complete transactions from
//               the five channels and publishes them on 'ap' when the
//               response handshake (B or R) occurs. Pipelined traffic is
//               supported (address/data beats are queued in order).
//               Also measures timing information used by functional coverage.
//==============================================================================
class axil_monitor extends uvm_monitor;
  `uvm_component_utils(axil_monitor)

  axil_agent_cfg                 cfg;
  virtual axil_if                vif;
  uvm_analysis_port #(axil_item) ap;

  // Beat records
  typedef struct {
    bit [31:0]       addr;
    bit [2:0]        prot;
    longint unsigned vld_cycle;
    longint unsigned hs_cycle;
    int unsigned     wait_cyc;
  } addr_beat_t;

  typedef struct {
    bit [31:0]       data;
    bit [3:0]        strb;
    longint unsigned vld_cycle;
    longint unsigned hs_cycle;
    int unsigned     wait_cyc;
  } data_beat_t;

  addr_beat_t aw_q[$];
  data_beat_t w_q[$];
  addr_beat_t ar_q[$];

  longint unsigned cycle;
  // first-VALID cycle and wait counters of the beat currently presented
  longint unsigned aw_vld_c, w_vld_c, ar_vld_c;
  bit              aw_pend,  w_pend,  ar_pend;
  int unsigned     aw_wait,  w_wait,  ar_wait, b_wait, r_wait;

  int unsigned     n_wr, n_rd;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg == null) `uvm_fatal("NOCFG", "axil_monitor: cfg is null")
    vif = cfg.vif;
  endfunction

  function void clear();
    aw_q.delete(); w_q.delete(); ar_q.delete();
    aw_pend = 0; w_pend = 0; ar_pend = 0;
    aw_wait = 0; w_wait = 0; ar_wait = 0; b_wait = 0; r_wait = 0;
  endfunction

  task run_phase(uvm_phase phase);
    clear();
    cycle = 0;
    forever begin
      @(vif.mon_cb);
      cycle++;
      if (vif.mon_cb.aresetn !== 1'b1) begin
        clear();
        continue;
      end
      sample_aw();
      sample_w();
      sample_ar();
      sample_b();
      sample_r();
    end
  endtask

  //--------------------------------------------------------------------------
  function void sample_aw();
    if (vif.mon_cb.awvalid === 1'b1) begin
      addr_beat_t b;
      if (!aw_pend) begin aw_pend = 1; aw_vld_c = cycle; aw_wait = 0; end
      if (vif.mon_cb.awready === 1'b1) begin
        b.addr = vif.mon_cb.awaddr; b.prot = vif.mon_cb.awprot;
        b.vld_cycle = aw_vld_c; b.hs_cycle = cycle; b.wait_cyc = aw_wait;
        aw_q.push_back(b);
        aw_pend = 0;
      end else aw_wait++;
    end
  endfunction

  function void sample_w();
    if (vif.mon_cb.wvalid === 1'b1) begin
      data_beat_t b;
      if (!w_pend) begin w_pend = 1; w_vld_c = cycle; w_wait = 0; end
      if (vif.mon_cb.wready === 1'b1) begin
        b.data = vif.mon_cb.wdata; b.strb = vif.mon_cb.wstrb;
        b.vld_cycle = w_vld_c; b.hs_cycle = cycle; b.wait_cyc = w_wait;
        w_q.push_back(b);
        w_pend = 0;
      end else w_wait++;
    end
  endfunction

  function void sample_ar();
    if (vif.mon_cb.arvalid === 1'b1) begin
      addr_beat_t b;
      if (!ar_pend) begin ar_pend = 1; ar_vld_c = cycle; ar_wait = 0; end
      if (vif.mon_cb.arready === 1'b1) begin
        b.addr = vif.mon_cb.araddr; b.prot = vif.mon_cb.arprot;
        b.vld_cycle = ar_vld_c; b.hs_cycle = cycle; b.wait_cyc = ar_wait;
        ar_q.push_back(b);
        ar_pend = 0;
      end else ar_wait++;
    end
  endfunction

  function void sample_b();
    if (vif.mon_cb.bvalid === 1'b1) begin
      if (vif.mon_cb.bready === 1'b1) begin
        axil_item   t;
        addr_beat_t a;
        data_beat_t d;
        if (aw_q.size() == 0 || w_q.size() == 0) begin
          `uvm_error("MON", $sformatf("[%s] B handshake without AW/W beat (aw_q=%0d w_q=%0d)",
                                      port_name(), aw_q.size(), w_q.size()))
          b_wait = 0;
          return;
        end
        a = aw_q.pop_front();
        d = w_q.pop_front();
        t = axil_item::type_id::create("t");
        t.kind = AXIL_WRITE;
        t.addr = a.addr;  t.prot = a.prot;
        t.data = d.data;  t.strb = d.strb;
        t.resp = vif.mon_cb.bresp;
        t.src_id       = cfg.id;
        t.aw_vld_cycle = a.vld_cycle; t.aw_hs_cycle = a.hs_cycle;
        t.w_vld_cycle  = d.vld_cycle; t.w_hs_cycle  = d.hs_cycle;
        t.start_cycle  = (a.vld_cycle < d.vld_cycle) ? a.vld_cycle : d.vld_cycle;
        t.end_cycle    = cycle;
        t.aw_wait = a.wait_cyc; t.w_wait = d.wait_cyc; t.b_wait = b_wait;
        t.target  = decode(t.addr);
        b_wait = 0;
        n_wr++;
        `uvm_info("MON", t.convert2string(), UVM_MEDIUM)
        ap.write(t);
      end else b_wait++;
    end
  endfunction

  function void sample_r();
    if (vif.mon_cb.rvalid === 1'b1) begin
      if (vif.mon_cb.rready === 1'b1) begin
        axil_item   t;
        addr_beat_t a;
        if (ar_q.size() == 0) begin
          `uvm_error("MON", $sformatf("[%s] R handshake without AR beat", port_name()))
          r_wait = 0;
          return;
        end
        a = ar_q.pop_front();
        t = axil_item::type_id::create("t");
        t.kind = AXIL_READ;
        t.addr = a.addr;  t.prot = a.prot;
        t.data = vif.mon_cb.rdata;
        t.strb = 4'h0;
        t.resp = vif.mon_cb.rresp;
        t.src_id      = cfg.id;
        t.start_cycle = a.vld_cycle;
        t.end_cycle   = cycle;
        t.ar_wait = a.wait_cyc; t.r_wait = r_wait;
        t.target  = decode(t.addr);
        r_wait = 0;
        n_rd++;
        `uvm_info("MON", t.convert2string(), UVM_MEDIUM)
        ap.write(t);
      end else r_wait++;
    end
  endfunction

  function string port_name();
    return (cfg.id < 0) ? "MST" : $sformatf("S%0d", cfg.id);
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("MON", $sformatf("[%s] observed %0d writes, %0d reads",
                               port_name(), n_wr, n_rd), UVM_LOW)
  endfunction

endclass : axil_monitor
