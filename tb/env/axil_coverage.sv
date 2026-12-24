//==============================================================================
// File        : axil_coverage.sv
// Description : Functional coverage of the AXI4-Lite interconnect.
//   cg_mst : transactions on the upstream port (what the master asked for)
//   cg_slv : transactions on the downstream ports (what each slave saw)
//==============================================================================
typedef enum int {ORD_AW_FIRST = 0, ORD_W_FIRST = 1, ORD_SAME = 2} axil_order_e;

class axil_coverage extends uvm_component;
  `uvm_component_utils(axil_coverage)

  uvm_analysis_imp_mst #(axil_item, axil_coverage) mst_export;
  uvm_analysis_imp_slv #(axil_item, axil_coverage) slv_export;

  // Sampled variables
  axil_kind_e   kind;
  int           target;
  bit [1:0]     resp;
  bit [3:0]     strb;
  bit [2:0]     prot;
  int           pos;
  axil_order_e  vld_order;   // order of VALID assertion (master side)
  axil_order_e  hs_order;    // order of handshakes (slave side)
  int unsigned  aw_wait, w_wait, b_wait, ar_wait, r_wait;
  int unsigned  latency;
  int           slv_id;
  bit           back2back;
  longint unsigned last_end [2];

  //--------------------------------------------------------------------------
  covergroup cg_mst;
    option.per_instance = 1;
    option.name = "cg_mst";

    cp_kind   : coverpoint kind;
    cp_target : coverpoint target {
      bins s0 = {0}; bins s1 = {1}; bins s2 = {2}; bins s3 = {3};
      bins unmapped = {4};
    }
    cp_resp   : coverpoint resp {
      bins okay = {2'b00}; bins slverr = {2'b10}; bins decerr = {2'b11};
      illegal_bins exokay = {2'b01};
    }
    cp_pos    : coverpoint pos iff (target != 4) {
      bins first = {0}; bins middle = {1}; bins last = {2};
    }
    cp_strb   : coverpoint strb iff (kind == AXIL_WRITE) {
      bins none      = {4'b0000};
      bins full      = {4'b1111};
      bins one_byte[]= {4'b0001, 4'b0010, 4'b0100, 4'b1000};
      bins half[]    = {4'b0011, 4'b1100};
      bins others    = default;
    }
    cp_prot   : coverpoint prot;
    cp_order  : coverpoint vld_order iff (kind == AXIL_WRITE);
    cp_aw_wait: coverpoint aw_wait iff (kind == AXIL_WRITE) {
      bins zero = {0}; bins short_ = {[1:3]}; bins long_ = {[4:$]};
    }
    cp_ar_wait: coverpoint ar_wait iff (kind == AXIL_READ) {
      bins zero = {0}; bins short_ = {[1:3]}; bins long_ = {[4:$]};
    }
    cp_b_bp   : coverpoint b_wait iff (kind == AXIL_WRITE) {
      bins no_bp = {0}; bins bp = {[1:$]};
    }
    cp_r_bp   : coverpoint r_wait iff (kind == AXIL_READ) {
      bins no_bp = {0}; bins bp = {[1:$]};
    }
    cp_lat    : coverpoint latency {
      bins fast = {[0:3]}; bins mid = {[4:10]}; bins slow = {[11:$]};
    }
    cp_b2b    : coverpoint back2back { bins b2b = {1}; bins gap = {0}; }

    x_kind_target      : cross cp_kind, cp_target;
    x_kind_target_resp : cross cp_kind, cp_target, cp_resp {
      // unmapped -> only DECERR, mapped -> never DECERR,
      // SLVERR windows are configured only on S1 and S3
      ignore_bins unm_not_dec = binsof(cp_target.unmapped) &&
                                (binsof(cp_resp.okay) || binsof(cp_resp.slverr));
      ignore_bins map_dec     = !binsof(cp_target.unmapped) && binsof(cp_resp.decerr);
      ignore_bins no_err_win  = (binsof(cp_target.s0) || binsof(cp_target.s2)) &&
                                binsof(cp_resp.slverr);
    }
    x_kind_target_pos  : cross cp_kind, cp_target, cp_pos {
      ignore_bins unm = binsof(cp_target.unmapped);
    }
    x_target_strb      : cross cp_target, cp_strb {
      ignore_bins unm = binsof(cp_target.unmapped);
    }
  endgroup

  //--------------------------------------------------------------------------
  covergroup cg_slv;
    option.per_instance = 1;
    option.name = "cg_slv";

    cp_slv   : coverpoint slv_id { bins s[] = {[0:3]}; }
    cp_kind  : coverpoint kind;
    cp_order : coverpoint hs_order iff (kind == AXIL_WRITE);
    cp_resp  : coverpoint resp { bins okay = {2'b00}; bins slverr = {2'b10}; }
    cp_aw_w  : coverpoint w_wait iff (kind == AXIL_WRITE) {
      bins zero = {0}; bins waited = {[1:$]};
    }

    x_slv_order : cross cp_slv, cp_order;
    x_slv_kind  : cross cp_slv, cp_kind;
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_mst = new();
    cg_slv = new();
    mst_export = new("mst_export", this);
    slv_export = new("slv_export", this);
  endfunction

  function axil_order_e order_of(longint unsigned aw_c, longint unsigned w_c);
    if (aw_c < w_c) return ORD_AW_FIRST;
    if (w_c < aw_c) return ORD_W_FIRST;
    return ORD_SAME;
  endfunction

  function void write_mst(axil_item t);
    int k = (t.kind == AXIL_WRITE);
    kind     = t.kind;
    target   = decode(t.addr);
    resp     = t.resp;
    strb     = t.strb;
    prot     = t.prot;
    pos      = region_pos(t.addr);
    vld_order= order_of(t.aw_vld_cycle, t.w_vld_cycle);
    aw_wait  = t.aw_wait;
    w_wait   = t.w_wait;
    b_wait   = t.b_wait;
    ar_wait  = t.ar_wait;
    r_wait   = t.r_wait;
    latency  = t.end_cycle - t.start_cycle;
    back2back = (last_end[k] != 0) && (t.start_cycle <= last_end[k] + 1);
    last_end[k] = t.end_cycle;
    cg_mst.sample();
  endfunction

  function void write_slv(axil_item t);
    slv_id   = t.src_id;
    kind     = t.kind;
    resp     = t.resp;
    w_wait   = t.w_wait;
    hs_order = order_of(t.aw_hs_cycle, t.w_hs_cycle);
    cg_slv.sample();
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("COV", $sformatf("Functional coverage: cg_mst = %0.2f%%, cg_slv = %0.2f%%",
                               cg_mst.get_inst_coverage(), cg_slv.get_inst_coverage()),
              UVM_NONE)
  endfunction

endclass : axil_coverage
